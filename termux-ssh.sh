#!/data/data/com.termux/files/usr/bin/bash

set -Eeuo pipefail

readonly SSH_PORT=8022
readonly STATE_DIR="${HOME}/.config/nice_terminal"
readonly SSH_DIR="${HOME}/.ssh"
readonly SSHD_DIR="${PREFIX:-/data/data/com.termux/files/usr}/etc/ssh"
readonly SSHD_CONFIG="${SSHD_DIR}/sshd_config"
readonly SSHD_CONFIG_DIR="${SSHD_DIR}/sshd_config.d"
readonly SSHD_SNIPPET="${SSHD_CONFIG_DIR}/00-nice-terminal.conf"
readonly SERVICE_DIR="${PREFIX:-/data/data/com.termux/files/usr}/var/service"
readonly SERVICE_PID_FILE="${PREFIX:-/data/data/com.termux/files/usr}/var/run/service-daemon.pid"
readonly SERVICE_LOG="${PREFIX:-/data/data/com.termux/files/usr}/var/log/sv/sshd/current"
readonly BOOT_DIR="${HOME}/.termux/boot"
readonly BOOT_SCRIPT="${BOOT_DIR}/start-nice-terminal-sshd"

log() {
    printf '\n\033[1;34m==>\033[0m %s\n' "$*"
}

warn() {
    printf '\033[1;33mWarning:\033[0m %s\n' "$*" >&2
}

die() {
    printf '\033[1;31mError:\033[0m %s\n' "$*" >&2
    exit 1
}

on_error() {
    local exit_code=$?
    printf '\n\033[1;31mSSH setup failed near line %s (exit %s).\033[0m\n' \
        "${BASH_LINENO[0]:-unknown}" "${exit_code}" >&2
    printf 'Run the same command again after correcting the reported error.\n' >&2
    exit "${exit_code}"
}

trap on_error ERR

ensure_termux() {
    command -v pkg >/dev/null 2>&1 \
        || die "Run this script inside the Termux app on the Android device."

    case "${PREFIX:-}" in
        */com.termux/files/usr) ;;
        *) die "This script supports a standard Termux installation only." ;;
    esac

    [ "$(id -u)" -ne 0 ] || die "Do not run this script as root."
    mkdir -p "${STATE_DIR}" "${SSH_DIR}"
    chmod 700 "${STATE_DIR}" "${SSH_DIR}"
    touch "${SSH_DIR}/authorized_keys"
    chmod 600 "${SSH_DIR}/authorized_keys"
}

install_ssh_packages() {
    log "Installing OpenSSH and persistent Termux service support"
    export DEBIAN_FRONTEND=noninteractive
    pkg update -y
    pkg install -y openssh termux-services iproute2 procps
    ssh-keygen -A
}

configure_sshd() {
    local termux_user="$1"
    local config_tmp effective_config

    log "Configuring OpenSSH on port ${SSH_PORT}"
    mkdir -p "${SSHD_CONFIG_DIR}"

    cat > "${SSHD_SNIPPET}" <<EOF
# Managed by nice_terminal/termux-ssh.sh.
Port ${SSH_PORT}
PasswordAuthentication yes
PubkeyAuthentication yes
KbdInteractiveAuthentication no
PermitEmptyPasswords no
AllowUsers ${termux_user}
EOF
    chmod 600 "${SSHD_SNIPPET}"

    # Current Termux packages include this directory by default. Restore the
    # include at the beginning for older or locally modified configurations.
    if ! grep -Eq '^[[:space:]]*Include[[:space:]]+.*/sshd_config\.d/\*\.conf' "${SSHD_CONFIG}"; then
        if [ ! -e "${STATE_DIR}/sshd_config.before_nice_terminal" ]; then
            cp "${SSHD_CONFIG}" "${STATE_DIR}/sshd_config.before_nice_terminal"
        fi
        config_tmp="$(mktemp "${SSHD_DIR}/sshd_config.XXXXXX")"
        {
            printf 'Include %s/*.conf\n\n' "${SSHD_CONFIG_DIR}"
            command cat "${SSHD_CONFIG}"
        } > "${config_tmp}"
        chmod --reference="${SSHD_CONFIG}" "${config_tmp}"
        mv "${config_tmp}" "${SSHD_CONFIG}"
    fi

    sshd -t || die "OpenSSH rejected ${SSHD_CONFIG}; review its reported error."
    effective_config="$(sshd -T)"
    awk -v expected="${SSH_PORT}" '
        $1 == "port" && $2 == expected { found = 1 }
        END { exit !found }
    ' <<< "${effective_config}" || die "OpenSSH did not resolve to port ${SSH_PORT}."
    awk '
        $1 == "passwordauthentication" && $2 == "yes" { found = 1 }
        END { exit !found }
    ' <<< "${effective_config}" || die "OpenSSH password authentication is still disabled by another configuration file."
}

configure_password() {
    if [ -s "${HOME}/.termux_authinfo" ]; then
        printf 'Keeping the existing Termux login password.\n'
        chmod 600 "${HOME}/.termux_authinfo"
        return
    fi

    [ -r /dev/tty ] \
        || die "Password setup needs an interactive Termux terminal. Rerun this command directly in Termux."
    log "Creating the password used by SSH"
    printf 'Enter a new Termux password twice. It will not be displayed.\n'
    passwd < /dev/tty
}

service_daemon_is_running() {
    local service_pid

    [ -s "${SERVICE_PID_FILE}" ] || return 1
    service_pid="$(command cat "${SERVICE_PID_FILE}")"
    [[ "${service_pid}" =~ ^[0-9]+$ ]] || return 1
    kill -0 "${service_pid}" 2>/dev/null
}

port_is_listening() {
    ss -ltn 2>/dev/null | awk -v port=":${SSH_PORT}" '
        NR > 1 && substr($4, length($4) - length(port) + 1) == port { found = 1 }
        END { exit !found }
    '
}

start_ssh_service() {
    local attempt

    log "Enabling and starting the persistent SSH service"
    export SVDIR="${SERVICE_DIR}"
    export LOGDIR="${PREFIX}/var/log"

    if ! service_daemon_is_running; then
        rm -f "${SERVICE_PID_FILE}"
        service-daemon start
    fi

    # Apply the new configuration immediately when this is run locally. Never
    # terminate sshd from inside an active remote SSH session.
    if [ -z "${SSH_CONNECTION:-}" ]; then
        pkill -x sshd 2>/dev/null || true
    fi
    sv-enable sshd

    for ((attempt = 0; attempt < 20; attempt++)); do
        port_is_listening && break
        sleep 0.25
    done

    if ! port_is_listening; then
        sv status sshd >&2 || true
        if [ -r "${SERVICE_LOG}" ]; then
            printf '\nLast SSH service log entries:\n' >&2
            tail -n 40 "${SERVICE_LOG}" >&2
        fi
        die "sshd is not listening on port ${SSH_PORT}. Run 'sshd -D -e' in Termux for foreground diagnostics."
    fi

    sv status sshd || true
    ss -ltn | awk -v port=":${SSH_PORT}" '
        NR == 1 || substr($4, length($4) - length(port) + 1) == port
    '
}

install_boot_hook() {
    log "Installing the optional Termux:Boot startup hook"
    mkdir -p "${BOOT_DIR}"
    cat > "${BOOT_SCRIPT}" <<'BOOT_HOOK'
#!/data/data/com.termux/files/usr/bin/sh
export PREFIX=/data/data/com.termux/files/usr
export SVDIR="$PREFIX/var/service"
export LOGDIR="$PREFIX/var/log"
pid_file="$PREFIX/var/run/service-daemon.pid"

if ! test -s "$pid_file" || ! kill -0 "$(cat "$pid_file" 2>/dev/null)" 2>/dev/null; then
    rm -f "$pid_file"
    service-daemon start
fi
sv-enable sshd
BOOT_HOOK
    chmod 700 "${BOOT_SCRIPT}"
}

detect_tailscale_ip() {
    local supplied_ip="${1:-}"

    if [ -n "${supplied_ip}" ]; then
        printf '%s\n' "${supplied_ip}"
        return
    fi

    ip -o -4 addr show 2>/dev/null | awk '
        {
            split($4, address, "/")
            split(address[1], octet, ".")
            if (octet[1] == 100 && octet[2] >= 64 && octet[2] <= 127) {
                print address[1]
                exit
            }
        }
    '
}

print_result() {
    local termux_user="$1"
    local tailscale_ip="$2"
    local target

    if [ -n "${tailscale_ip}" ]; then
        target="${termux_user}@${tailscale_ip}"
    else
        target="${termux_user}@<TAILSCALE_IP>"
    fi

    printf '\n\033[1;32mSSH is listening and ready.\033[0m\n'
    printf 'Termux user: %s\n' "${termux_user}"
    printf 'SSH port:   %s\n\n' "${SSH_PORT}"
    printf 'From WSL, run:\n'
    printf '  tailscale ping %s\n' "${tailscale_ip:-<TAILSCALE_IP>}"
    printf '  nc -vz %s %s\n' "${tailscale_ip:-<TAILSCALE_IP>}" "${SSH_PORT}"
    printf '  ssh -p %s %s\n\n' "${SSH_PORT}" "${target}"
    printf 'For file copies, use: scp -P %s FILE %s:~/\n' "${SSH_PORT}" "${target}"
    printf '\nThe service will start whenever Termux starts. For startup immediately after\n'
    printf 'an Android reboot, install Termux:Boot from the same source as Termux, open\n'
    printf 'Termux:Boot once, and disable battery optimization for both apps.\n'
}

main() {
    local termux_user tailscale_ip

    ensure_termux
    termux_user="$(id -un)"
    install_ssh_packages
    configure_sshd "${termux_user}"
    configure_password
    start_ssh_service
    install_boot_hook
    tailscale_ip="$(detect_tailscale_ip "${1:-}")"
    print_result "${termux_user}" "${tailscale_ip}"
}

main "$@"
