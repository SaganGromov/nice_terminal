#!/data/data/com.termux/files/usr/bin/bash

set -Eeuo pipefail

readonly STATE_DIR="${HOME}/.config/nice_terminal"
readonly ZSHRC="${HOME}/.zshrc"
readonly TERMUX_DIR="${HOME}/.termux"
readonly ZSH_BLOCK_START="# >>> nice_terminal termux setup >>>"
readonly ZSH_BLOCK_END="# <<< nice_terminal termux setup <<<"
readonly PROPERTIES_BLOCK_START="# >>> nice_terminal termux properties >>>"
readonly PROPERTIES_BLOCK_END="# <<< nice_terminal termux properties <<<"
readonly COLORS_BLOCK_START="# >>> nice_terminal termux colors >>>"
readonly COLORS_BLOCK_END="# <<< nice_terminal termux colors <<<"
readonly NERD_FONT_URL="https://raw.githubusercontent.com/ryanoasis/nerd-fonts/v3.5.0/patched-fonts/Meslo/L/Regular/MesloLGLNerdFontMono-Regular.ttf"
readonly NERD_FONT_SHA256="c9a5e789d54edd78e957621c20b4af1da11586651c1203c93614c714342f8451"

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
    printf '\n\033[1;31mSetup failed near line %s (exit %s).\033[0m\n' "${BASH_LINENO[0]:-unknown}" "${exit_code}" >&2
    printf 'Fix the reported error and run the same command again; this script is safe to rerun.\n' >&2
    exit "${exit_code}"
}

trap on_error ERR

ensure_termux() {
    command -v pkg >/dev/null 2>&1 || die "This script must be run inside the Termux app."

    case "${PREFIX:-}" in
        */com.termux/files/usr) ;;
        *) die "Unsupported environment. Run this inside a standard Termux installation." ;;
    esac

    if [ "$(id -u)" -eq 0 ]; then
        die "Do not run this script as root. Termux packages are installed as the app user."
    fi

    mkdir -p "${STATE_DIR}" "${TERMUX_DIR}"
    chmod 700 "${STATE_DIR}" "${TERMUX_DIR}"
}

remove_managed_block() {
    local file="$1"
    local start_marker="$2"
    local end_marker="$3"
    local tmp_file

    [ -f "${file}" ] || return 0
    tmp_file="$(mktemp)"
    awk -v start="${start_marker}" -v end="${end_marker}" '
        $0 == start { skip = 1; next }
        $0 == end { skip = 0; next }
        !skip { print }
    ' "${file}" > "${tmp_file}"
    cat "${tmp_file}" > "${file}"
    rm -f "${tmp_file}"
}

replace_managed_block() {
    local file="$1"
    local start_marker="$2"
    local end_marker="$3"
    local block_content="$4"

    touch "${file}"
    remove_managed_block "${file}" "${start_marker}" "${end_marker}"
    printf '\n%s\n%s\n%s\n' "${start_marker}" "${block_content}" "${end_marker}" >> "${file}"
}

install_packages() {
    local packages=(
        bash bat binutils clang cmake command-not-found coreutils curl dnsutils
        eza fd file findutils fzf git git-delta jq less make mandoc manpages
        nano ncurses-utils nodejs-lts openssh pkg-config procps python ripgrep
        rsync tealdeer termux-exec termux-tools tmux tree unzip vim wget which
        zip zoxide zsh
    )

    log "Updating the fresh Termux installation"
    export DEBIAN_FRONTEND=noninteractive
    pkg update -y
    pkg upgrade -y

    log "Installing shell, development, network, and productivity tools"
    pkg install -y "${packages[@]}"
}

install_or_update_repo() {
    local repository="$1"
    local destination="$2"

    if [ -d "${destination}/.git" ]; then
        if [ "$(git -C "${destination}" remote get-url origin 2>/dev/null || true)" = "${repository}" ]; then
            git -C "${destination}" pull --ff-only || warn "Could not update ${destination}; keeping its current checkout."
        else
            warn "Leaving ${destination} unchanged because it is not a checkout of ${repository}."
        fi
        return
    fi

    if [ -e "${destination}" ]; then
        warn "Leaving existing path ${destination} unchanged."
        return
    fi

    git clone --depth=1 "${repository}" "${destination}"
}

install_shell_framework() {
    local custom_plugins

    log "Installing Oh My Zsh"
    if [ ! -d "${HOME}/.oh-my-zsh" ]; then
        RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c \
            "$(curl --retry 3 -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
    fi

    if [ ! -f "${ZSHRC}" ]; then
        cp "${HOME}/.oh-my-zsh/templates/zshrc.zsh-template" "${ZSHRC}"
    fi

    custom_plugins="${HOME}/.oh-my-zsh/custom/plugins"

    log "Installing Zsh plugins and fzf-git.sh"
    install_or_update_repo "https://github.com/zsh-users/zsh-autosuggestions.git" \
        "${custom_plugins}/zsh-autosuggestions"
    install_or_update_repo "https://github.com/zsh-users/zsh-syntax-highlighting.git" \
        "${custom_plugins}/zsh-syntax-highlighting"
    install_or_update_repo "https://github.com/junegunn/fzf-git.sh.git" \
        "${HOME}/fzf-git.sh"
}

configure_zsh() {
    log "Configuring Zsh, FZF, history, aliases, and completions"
    replace_managed_block "${ZSHRC}" "${ZSH_BLOCK_START}" "${ZSH_BLOCK_END}" "$(cat <<'ZSH_CONFIG'
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="robbyrussell"

if [[ -r "$ZSH/oh-my-zsh.sh" ]] && ! typeset -f omz >/dev/null 2>&1; then
  plugins=(git)
  source "$ZSH/oh-my-zsh.sh"
fi

if [[ -r "$ZSH/custom/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh" ]]; then
  source "$ZSH/custom/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
fi

if command -v fzf >/dev/null 2>&1; then
  source <(fzf --zsh)
fi

if command -v eza >/dev/null 2>&1; then
  alias ls='eza --color=always --long --git --group-directories-first --icons=always'
  alias la='eza --color=always --long --all --git --group-directories-first --icons=always'
  alias tree='eza --tree --color=always --icons=always'
fi

if command -v bat >/dev/null 2>&1; then
  alias cat='bat --paging=never --style=plain'
fi

if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init zsh)"
  alias cd='z'
fi

export EDITOR='vim'
export VISUAL='vim'
export PAGER='less'
export LESS='-R --mouse'
export FZF_DEFAULT_COMMAND='fd --hidden --strip-cwd-prefix --exclude .git'
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND='fd --type=d --hidden --strip-cwd-prefix --exclude .git'

_fzf_compgen_path() {
  fd --hidden --exclude .git . "$1"
}

_fzf_compgen_dir() {
  fd --type=d --hidden --exclude .git . "$1"
}

show_file_or_dir_preview='if [ -d {} ]; then eza --tree --color=always --icons=always {} | head -200; else bat --number --color=always --line-range :500 {}; fi'
export FZF_CTRL_T_OPTS="--preview '$show_file_or_dir_preview'"
export FZF_ALT_C_OPTS="--preview 'eza --tree --color=always --icons=always {} | head -200'"

_fzf_comprun() {
  local command=$1
  shift
  case "$command" in
    cd)           fzf --preview 'eza --tree --color=always --icons=always {} | head -200' "$@" ;;
    export|unset) fzf --preview "eval 'echo \${}'" "$@" ;;
    ssh)          fzf --preview 'dig {}' "$@" ;;
    *)            fzf --preview "$show_file_or_dir_preview" "$@" ;;
  esac
}

HISTFILE="$HOME/.zsh_history"
SAVEHIST=10000
HISTSIZE=50000
setopt append_history share_history hist_expire_dups_first hist_ignore_all_dups
setopt hist_ignore_space hist_reduce_blanks hist_verify correct

bindkey '^[[A' history-search-backward
bindkey '^[[B' history-search-forward
KEYTIMEOUT=50

if [[ -r "$HOME/fzf-git.sh/fzf-git.sh" ]]; then
  source "$HOME/fzf-git.sh/fzf-git.sh"
fi

# Syntax highlighting must be sourced after all other Zsh plugins.
if [[ -r "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]]; then
  source "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
fi
ZSH_CONFIG
)"
}

configure_git() {
    local git_include="${STATE_DIR}/termux.gitconfig"

    log "Configuring Git to use delta"
    cat > "${git_include}" <<'GIT_CONFIG'
[core]
    pager = delta
[interactive]
    diffFilter = delta --color-only
[delta]
    navigate = true
    line-numbers = true
[merge]
    conflictStyle = zdiff3
[diff]
    colorMoved = default
GIT_CONFIG

    if ! git config --global --get-all include.path 2>/dev/null | grep -Fxq "${git_include}"; then
        git config --global --add include.path "${git_include}"
    fi
}

configure_termux_ui() {
    local properties_file="${TERMUX_DIR}/termux.properties"
    local colors_file="${TERMUX_DIR}/colors.properties"
    local font_file="${TERMUX_DIR}/font.ttf"
    local font_tmp

    log "Configuring Termux keys, scrollback, colors, and Nerd Font"
    replace_managed_block "${properties_file}" "${PROPERTIES_BLOCK_START}" "${PROPERTIES_BLOCK_END}" "$(cat <<'TERMUX_PROPERTIES'
extra-keys = [['ESC','CTRL','ALT','TAB','LEFT','DOWN','UP','RIGHT'],['~','/','-','HOME','END','PGUP','PGDN','BKSP']]
terminal-transcript-rows = 50000
bell-character = ignore
TERMUX_PROPERTIES
)"

    replace_managed_block "${colors_file}" "${COLORS_BLOCK_START}" "${COLORS_BLOCK_END}" "$(cat <<'TERMUX_COLORS'
background=#0d1117
foreground=#c9d1d9
cursor=#58a6ff
color0=#484f58
color1=#ff7b72
color2=#3fb950
color3=#d29922
color4=#58a6ff
color5=#bc8cff
color6=#39c5cf
color7=#b1bac4
color8=#6e7681
color9=#ffa198
color10=#56d364
color11=#e3b341
color12=#79c0ff
color13=#d2a8ff
color14=#56d4dd
color15=#f0f6fc
TERMUX_COLORS
    )"

    if [ ! -e "${font_file}" ]; then
        font_tmp="$(mktemp "${TERMUX_DIR}/font.ttf.XXXXXX")"
        if ! curl --retry 3 -fsSL "${NERD_FONT_URL}" -o "${font_tmp}"; then
            rm -f "${font_tmp}"
            die "Could not download the Nerd Font."
        fi
        if ! printf '%s  %s\n' "${NERD_FONT_SHA256}" "${font_tmp}" | sha256sum -c - >/dev/null; then
            rm -f "${font_tmp}"
            die "The downloaded Nerd Font failed its checksum verification."
        fi
        mv "${font_tmp}" "${font_file}"
        touch "${STATE_DIR}/termux_font_installed"
    else
        warn "Keeping the existing ${font_file}."
    fi

    termux-reload-settings || warn "Close and reopen Termux to apply its visual settings."
}

configure_default_shell() {
    local shell_file="${TERMUX_DIR}/shell"
    local zsh_path

    zsh_path="$(command -v zsh)"
    if [ ! -f "${STATE_DIR}/previous_termux_shell" ] && [ ! -f "${STATE_DIR}/termux_shell_was_missing" ]; then
        if [ -L "${shell_file}" ]; then
            readlink "${shell_file}" > "${STATE_DIR}/previous_termux_shell"
        elif [ ! -e "${shell_file}" ]; then
            touch "${STATE_DIR}/termux_shell_was_missing"
        else
            die "${shell_file} exists but is not a symbolic link; move it and rerun the script."
        fi
    fi
    ln -sfn "${zsh_path}" "${shell_file}"
}

configure_storage() {
    if [ -d "${HOME}/storage/shared" ]; then
        return
    fi

    log "Requesting Android shared-storage access"
    printf 'Accept the Android permission prompt to create ~/storage links.\n'
    termux-setup-storage || warn "Storage access was not granted; run termux-setup-storage later if needed."
}

warm_caches() {
    log "Updating command-line help caches"
    tldr --update || warn "The tldr cache could not be updated; it will download on first use."
}

revert_changes() {
    local git_include="${STATE_DIR}/termux.gitconfig"

    ensure_termux
    log "Removing nice_terminal-managed Termux configuration"
    remove_managed_block "${ZSHRC}" "${ZSH_BLOCK_START}" "${ZSH_BLOCK_END}"
    remove_managed_block "${TERMUX_DIR}/termux.properties" "${PROPERTIES_BLOCK_START}" "${PROPERTIES_BLOCK_END}"
    remove_managed_block "${TERMUX_DIR}/colors.properties" "${COLORS_BLOCK_START}" "${COLORS_BLOCK_END}"

    git config --global --fixed-value --unset-all include.path "${git_include}" 2>/dev/null || true
    rm -f "${git_include}"

    if [ -f "${STATE_DIR}/termux_font_installed" ]; then
        rm -f "${TERMUX_DIR}/font.ttf" "${STATE_DIR}/termux_font_installed"
    fi

    if [ -f "${STATE_DIR}/previous_termux_shell" ]; then
        ln -sfn "$(cat "${STATE_DIR}/previous_termux_shell")" "${TERMUX_DIR}/shell"
        rm -f "${STATE_DIR}/previous_termux_shell"
    elif [ -f "${STATE_DIR}/termux_shell_was_missing" ]; then
        rm -f "${TERMUX_DIR}/shell" "${STATE_DIR}/termux_shell_was_missing"
    fi

    termux-reload-settings || true
    printf '\nConfiguration reverted. Installed packages and downloaded repositories were kept.\n'
}

install_everything() {
    ensure_termux
    install_packages
    install_shell_framework
    configure_zsh
    configure_git
    configure_termux_ui
    configure_default_shell
    configure_storage
    warm_caches

    printf '\n\033[1;32mTermux is fully configured.\033[0m\n'
    printf 'Close and reopen Termux, or run: exec zsh -l\n'
    printf "Keep Git repositories under \$HOME, not ~/storage, so permissions and symlinks work correctly.\n"
}

if [ "${1:-}" = "revert" ]; then
    revert_changes
else
    install_everything
fi
