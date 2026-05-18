#!/usr/bin/env bash

set -euo pipefail

ZSHRC="${HOME}/.zshrc"
BASHRC="${HOME}/.bashrc"
BREW_PREFIX="${HOMEBREW_PREFIX:-/home/linuxbrew/.linuxbrew}"
STATE_DIR="${HOME}/.config/nice_terminal"
BREW_MARKER="${STATE_DIR}/opensuse_homebrew_installed"
FZF_GIT_MARKER="${STATE_DIR}/opensuse_fzf_git_installed"
ZSH_BLOCK_START="# >>> nice_terminal opensuse setup >>>"
ZSH_BLOCK_END="# <<< nice_terminal opensuse setup <<<"
BASH_BLOCK_START="# >>> nice_terminal opensuse bash handoff >>>"
BASH_BLOCK_END="# <<< nice_terminal opensuse bash handoff <<<"

ensure_state_dir() {
    mkdir -p "${STATE_DIR}"
}

append_managed_block() {
    local file="$1"
    local start_marker="$2"
    local end_marker="$3"
    local block_content="$4"

    touch "${file}"

    if grep -Fq "${start_marker}" "${file}"; then
        return
    fi

    printf "\n%s\n%s\n%s\n" "${start_marker}" "${block_content}" "${end_marker}" >> "${file}"
}

remove_managed_block() {
    local file="$1"
    local start_marker="$2"
    local end_marker="$3"
    local tmp_file

    if [ ! -f "${file}" ]; then
        return
    fi

    tmp_file="$(mktemp)"

    awk -v start="${start_marker}" -v end="${end_marker}" '
        $0 == start { skip = 1; next }
        $0 == end { skip = 0; next }
        !skip { print }
    ' "${file}" > "${tmp_file}"

    mv "${tmp_file}" "${file}"
}

install_prerequisites() {
    echo "Refreshing zypper repositories..."
    sudo zypper --non-interactive refresh

    echo "Installing openSUSE prerequisites..."
    sudo zypper --non-interactive install \
        zsh \
        curl \
        git \
        file \
        gcc \
        gcc-c++ \
        make \
        procps \
        tar \
        gzip
}

install_zsh_oh_my_zsh() {
    install_prerequisites

    echo "Installing Oh My Zsh..."
    if [ ! -d "${HOME}/.oh-my-zsh" ]; then
        RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c \
            "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
    fi

    if command -v zsh >/dev/null 2>&1; then
        local zsh_path
        zsh_path="$(command -v zsh)"

        if [ "${SHELL:-}" != "${zsh_path}" ]; then
            echo "Setting Zsh as the default shell..."
            chsh -s "${zsh_path}" "${USER}" 2>/dev/null || true
        fi
    fi
}

ensure_homebrew() {
    ensure_state_dir

    if [ -x "${BREW_PREFIX}/bin/brew" ]; then
        BREW_PREFIX="$("${BREW_PREFIX}/bin/brew" --prefix)"
        eval "$("${BREW_PREFIX}/bin/brew" shellenv)"
        return
    fi

    if command -v brew >/dev/null 2>&1; then
        BREW_PREFIX="$(brew --prefix)"
        eval "$(brew shellenv)"
        return
    fi

    echo "Installing Homebrew..."
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    touch "${BREW_MARKER}"
    BREW_PREFIX="/home/linuxbrew/.linuxbrew"
    eval "$("${BREW_PREFIX}/bin/brew" shellenv)"
}

install_tools() {
    install_zsh_oh_my_zsh
    ensure_homebrew

    echo "Installing command-line tools with Homebrew..."
    brew install \
        fzf \
        fd \
        bat \
        git-delta \
        eza \
        tlrc \
        thefuck \
        zoxide \
        zsh-autosuggestions \
        zsh-syntax-highlighting

    echo "Cloning fzf-git.sh..."
    if [ ! -d "${HOME}/fzf-git.sh" ]; then
        git clone https://github.com/junegunn/fzf-git.sh.git "${HOME}/fzf-git.sh"
        touch "${FZF_GIT_MARKER}"
    fi

    echo "Configuring shells..."
    append_managed_block "${ZSHRC}" "${ZSH_BLOCK_START}" "${ZSH_BLOCK_END}" "$(cat <<EOF
export SHELL="$(command -v zsh)"

if [ -x "${BREW_PREFIX}/bin/brew" ]; then
  eval "\$(${BREW_PREFIX}/bin/brew shellenv)"
fi

if command -v fzf >/dev/null 2>&1; then
  source <(fzf --zsh)
fi

if command -v eza >/dev/null 2>&1; then
  alias ls="eza --color=always --long --git --no-filesize --icons=always --no-time --no-user --no-permissions"
fi

if command -v zoxide >/dev/null 2>&1; then
  eval "\$(zoxide init zsh)"
  alias cd="z"
fi

if [ -r "${BREW_PREFIX}/opt/zsh-autosuggestions/share/zsh-autosuggestions/zsh-autosuggestions.zsh" ]; then
  source "${BREW_PREFIX}/opt/zsh-autosuggestions/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
fi

if [ -r "${BREW_PREFIX}/opt/zsh-syntax-highlighting/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]; then
  source "${BREW_PREFIX}/opt/zsh-syntax-highlighting/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
fi

# -- Use fd instead of fzf --
export FZF_DEFAULT_COMMAND="fd --hidden --strip-cwd-prefix --exclude .git"
export FZF_CTRL_T_COMMAND="\$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND="fd --type=d --hidden --strip-cwd-prefix --exclude .git"

_fzf_compgen_path() {
  fd --hidden --exclude .git . "\$1"
}

_fzf_compgen_dir() {
  fd --type=d --hidden --exclude .git . "\$1"
}

show_file_or_dir_preview="if [ -d {} ]; then eza --tree --color=always {} | head -200; else bat -n --color=always --line-range :500 {}; fi"

export FZF_CTRL_T_OPTS="--preview '\$show_file_or_dir_preview'"
export FZF_ALT_C_OPTS="--preview 'eza --tree --color=always {} | head -200'"

_fzf_comprun() {
  local command=\$1
  shift

  case "\$command" in
    cd)           fzf --preview 'eza --tree --color=always {} | head -200' "\$@" ;;
    export|unset) fzf --preview "eval 'echo \${}'" "\$@" ;;
    ssh)          fzf --preview 'dig {}' "\$@" ;;
    *)            fzf --preview "\$show_file_or_dir_preview" "\$@" ;;
  esac
}

# history setup
HISTFILE="\$HOME/.zsh_history"
SAVEHIST=1000
HISTSIZE=999
setopt share_history
setopt hist_expire_dups_first
setopt hist_ignore_dups
setopt hist_verify

bindkey '^[[A' history-search-backward
bindkey '^[[B' history-search-forward

if command -v thefuck >/dev/null 2>&1; then
  eval "\$(thefuck --alias)"
fi

if [ -f "\$HOME/fzf-git.sh/fzf-git.sh" ]; then
  source "\$HOME/fzf-git.sh/fzf-git.sh"
fi

KEYTIMEOUT=50
EOF
)"

    append_managed_block "${BASHRC}" "${BASH_BLOCK_START}" "${BASH_BLOCK_END}" "$(cat <<'EOF'
if [ -t 1 ] && [ -n "${BASH_VERSION:-}" ] && command -v zsh >/dev/null 2>&1; then
  exec "$(command -v zsh)" -l
fi
EOF
)"

    echo "openSUSE setup complete."
}

revert_changes() {
    echo "Reverting openSUSE setup..."

    remove_managed_block "${ZSHRC}" "${ZSH_BLOCK_START}" "${ZSH_BLOCK_END}"
    remove_managed_block "${BASHRC}" "${BASH_BLOCK_START}" "${BASH_BLOCK_END}"

    if [ -f "${FZF_GIT_MARKER}" ] && [ -d "${HOME}/fzf-git.sh" ]; then
        echo "Removing fzf-git.sh..."
        rm -rf "${HOME}/fzf-git.sh"
        rm -f "${FZF_GIT_MARKER}"
    fi

    if [ -f "${BREW_MARKER}" ] && [ -x "${BREW_PREFIX}/bin/brew" ]; then
        echo "Removing Homebrew..."
        NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/uninstall.sh)" || true
        rm -f "${BREW_MARKER}"
    fi

    echo "Revert complete."
}

if [[ "${1:-}" == "revert" ]]; then
    revert_changes
else
    install_tools
fi
