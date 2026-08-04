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
readonly CLAUDE_TERMUX_INSTALL_COMMIT="cf3040241a437356ad1a97b4bb7d1ba3ef3250b2"
readonly CLAUDE_TERMUX_INSTALL_SHA256="307ee7ef73055fc6a8c6b55cb8c9eadf16ec945ef9207e4f22f5e79f38d1ccaa"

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
        eza fd file findutils fzf gh git git-delta imagemagick jq less make
        mandoc manpages nano ncurses-utils neovim nodejs-lts openssh pkg-config
        poppler procps python qpdf rclone ripgrep rsync tealdeer termux-api
        termux-exec termux-tools tmux tree unzip vim wget which zip zoxide zsh
    )

    log "Updating the fresh Termux installation"
    export DEBIAN_FRONTEND=noninteractive
    pkg update -y
    pkg upgrade -y

    log "Installing shell, development, network, and productivity tools"
    pkg install -y "${packages[@]}"
}

install_python_tools() {
    log "Installing portable Python command-line tools"
    python -m pip install --user --upgrade yt-dlp
}

install_codex_cli() {
    local release_json release_tag release_version asset_url asset_digest
    local archive_file='' extract_dir='' codex_binary='' code_mode_host_binary=''
    local actual_digest candidate archive_entry archive_listing
    local found_codex=0 found_code_mode_host=0

    [ "$(uname -m)" = "aarch64" ] || die "The native Termux Codex build currently requires aarch64."

    log "Installing the current Codex CLI build for native Termux"
    release_json="$(curl --retry 3 -fsSL \
        -H 'Accept: application/vnd.github+json' \
        -H 'User-Agent: nice-terminal-termux' \
        https://api.github.com/repos/wallentx/codex-termux/releases/latest)"
    release_tag="$(printf '%s' "${release_json}" | jq -r '.tag_name')"
    release_version="${release_tag#rust-v}"
    release_version="${release_version%-termux}"
    asset_url="$(printf '%s' "${release_json}" | jq -r '.assets[] | select(.name == "codex-aarch64-linux-android.tar.gz") | .browser_download_url')"
    asset_digest="$(printf '%s' "${release_json}" | jq -r '.assets[] | select(.name == "codex-aarch64-linux-android.tar.gz") | .digest')"

    [[ "${release_tag}" =~ ^rust-v[0-9]+\.[0-9]+\.[0-9]+-termux$ ]] \
        || die "The Codex Termux release has an unexpected tag: ${release_tag}"
    [[ "${asset_url}" == https://github.com/wallentx/codex-termux/releases/download/* ]] \
        || die "The Codex Termux release has an unexpected download URL."
    [[ "${asset_digest}" =~ ^sha256:[0-9a-f]{64}$ ]] \
        || die "The Codex Termux release does not provide a SHA-256 digest."

    if command -v codex >/dev/null 2>&1 \
        && [ -x "${PREFIX}/bin/codex-code-mode-host" ] \
        && codex --version 2>/dev/null | grep -Fq "${release_version}"; then
        printf 'Codex %s is already installed.\n' "${release_version}"
        return
    fi

    # A failed prior run may already have extracted the large, verified release.
    while IFS= read -r candidate; do
        if [ -f "${candidate}/codex" ] \
            && [ -f "${candidate}/codex-code-mode-host" ] \
            && readelf -h "${candidate}/codex" 2>/dev/null | grep -Eq 'Machine:.*AArch64' \
            && readelf -h "${candidate}/codex-code-mode-host" 2>/dev/null | grep -Eq 'Machine:.*AArch64'; then
            extract_dir="${candidate}"
            printf 'Reusing the Codex files extracted by the previous run.\n'
            break
        fi
    done < <(find "${PREFIX}/tmp" -mindepth 1 -maxdepth 1 -type d -name 'codex-termux.*' -print)

    if [ -z "${extract_dir}" ]; then
        # Reuse a prior download only when it still matches GitHub's checksum metadata.
        while IFS= read -r candidate; do
            actual_digest="$(sha256sum "${candidate}" | cut -d' ' -f1)"
            if [ "sha256:${actual_digest}" = "${asset_digest}" ]; then
                archive_file="${candidate}"
                printf 'Reusing the verified Codex archive downloaded by the previous run.\n'
                break
            fi
        done < <(find "${PREFIX}/tmp" -mindepth 1 -maxdepth 1 -type f -name 'codex-termux.*.tar.gz' -print)

        if [ -z "${archive_file}" ]; then
            archive_file="$(mktemp "${PREFIX}/tmp/codex-termux.XXXXXX.tar.gz")"
            printf 'Downloading Codex %s (the Android binary is large)...\n' "${release_version}"
            if ! curl --retry 3 -fL "${asset_url}" -o "${archive_file}"; then
                rm -f "${archive_file}"
                die "Could not download Codex for Termux."
            fi

            actual_digest="$(sha256sum "${archive_file}" | cut -d' ' -f1)"
            if [ "sha256:${actual_digest}" != "${asset_digest}" ]; then
                rm -f "${archive_file}"
                die "The Codex Termux archive failed its GitHub SHA-256 verification."
            fi
        fi

        # Accept only the two executables published in this release. This also
        # rejects absolute paths and path traversal before tar writes anything.
        archive_listing="$(tar -tzf "${archive_file}")"
        while IFS= read -r archive_entry; do
            case "${archive_entry}" in
                codex) found_codex=1 ;;
                codex-code-mode-host) found_code_mode_host=1 ;;
                *) die "The Codex Termux archive contains an unexpected path: ${archive_entry}" ;;
            esac
        done <<< "${archive_listing}"
        [ "${found_codex}" -eq 1 ] || die "The Codex Termux archive does not contain codex."
        [ "${found_code_mode_host}" -eq 1 ] \
            || die "The Codex Termux archive does not contain codex-code-mode-host."

        extract_dir="$(mktemp -d "${PREFIX}/tmp/codex-termux.XXXXXX")"
        tar -xzf "${archive_file}" -C "${extract_dir}"
    fi

    codex_binary="${extract_dir}/codex"
    code_mode_host_binary="${extract_dir}/codex-code-mode-host"
    readelf -h "${codex_binary}" 2>/dev/null | grep -Eq 'Machine:.*AArch64' \
        || die "The Codex executable is not an AArch64 ELF binary."
    readelf -h "${code_mode_host_binary}" 2>/dev/null | grep -Eq 'Machine:.*AArch64' \
        || die "The Codex code-mode host is not an AArch64 ELF binary."

    if [ -L "${PREFIX}/bin/codex" ]; then
        mv "${PREFIX}/bin/codex" "${STATE_DIR}/codex.previous-link"
    fi
    if [ -L "${PREFIX}/bin/codex-code-mode-host" ]; then
        mv "${PREFIX}/bin/codex-code-mode-host" "${STATE_DIR}/codex-code-mode-host.previous-link"
    fi
    # These binaries are very large. Rename them within Termux's filesystem so
    # recovery from the earlier failed run does not temporarily need ~1.6 GB more.
    chmod 755 "${codex_binary}" "${code_mode_host_binary}"
    mv -f "${codex_binary}" "${PREFIX}/bin/codex"
    mv -f "${code_mode_host_binary}" "${PREFIX}/bin/codex-code-mode-host"
    printf '%s\n' "${release_tag}" > "${STATE_DIR}/codex-termux-version"
    find "${PREFIX}/tmp" -mindepth 1 -maxdepth 1 -name 'codex-termux.*' -exec rm -rf -- {} +
    codex --version
}

install_claude_cli() {
    local installer_url installer_file

    [ "$(uname -m)" = "aarch64" ] || die "The native Termux Claude build currently requires aarch64."

    if command -v claude >/dev/null 2>&1 && claude --version >/dev/null 2>&1; then
        log "Updating the existing Claude CLI Termux wrapper"
    else
        log "Installing the current Claude CLI for native Termux"
    fi

    if ! apt-cache show glibc-repo >/dev/null 2>&1; then
        warn "This Termux package channel does not provide glibc-runner."
        warn "Installing Claude Code 2.1.112, the last JavaScript release that runs directly on Android."
        npm install -g --omit=optional @anthropic-ai/claude-code@2.1.112
        touch "${STATE_DIR}/claude-js-pinned"
        claude --version
        return
    fi

    installer_url="https://raw.githubusercontent.com/ferrumclaudepilgrim/claude-code-android/${CLAUDE_TERMUX_INSTALL_COMMIT}/install.sh"
    installer_file="$(mktemp "${PREFIX}/tmp/claude-termux.XXXXXX.sh")"
    curl --retry 3 -fsSL "${installer_url}" -o "${installer_file}"

    if ! printf '%s  %s\n' "${CLAUDE_TERMUX_INSTALL_SHA256}" "${installer_file}" \
        | sha256sum -c - >/dev/null; then
        rm -f "${installer_file}"
        die "The pinned Claude Termux installer failed its checksum verification."
    fi

    # The base setup is already current and already has the recommended tools.
    printf 'n\nn\ny\n' | bash "${installer_file}"
    rm -f "${installer_file}"
    claude --version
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
export BROWSER='termux-open-url'
export PATH="$HOME/.local/bin:$PATH"
export PYTHONIOENCODING='utf-8'
export CLAUDE_CODE_MAX_OUTPUT_TOKENS=64000
if [[ -f "$HOME/.config/nice_terminal/claude-js-pinned" ]]; then
  export DISABLE_AUTOUPDATER=1
fi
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

# Portable workflow adapted from Sagan's workstation ~/.zshrc.
alias clonar='git clone'
alias recarregar='source ~/.zshrc'
alias ver='vim ~/.zshrc'
alias cnvim='nvim ~/.config/nvim/init.lua'
alias python='python3'
alias listarPastas='print -rl -- *(N/)'
alias listarRepos='gh repo list --limit 1000'
alias gp='git pull'
alias untar='tar -xzvf'
alias baixarYt='yt-dlp -f "bv*+ba/b" -o "%(title)s.%(ext)s"'

clonrepo() {
  emulate -L zsh
  local target="$1"
  shift 2>/dev/null || true

  if [[ -z "$target" ]]; then
    echo 'Uso: clonrepo <repositorio|owner/repositorio> [argumentos do gh repo clone]' >&2
    return 1
  fi

  if [[ "$target" != */* ]]; then
    local owner
    owner="$(gh api user --jq .login 2>/dev/null)" || owner='SaganGromov'
    target="${owner}/${target}"
  fi

  gh repo clone "$target" "$@"
}

clonrepo_widget() {
  if [[ $BUFFER == clonrepo* ]]; then
    local repo_selected
    repo_selected="$(gh repo list --limit 1000 --json nameWithOwner --jq '.[].nameWithOwner' \
      | fzf --prompt='Select repo> ')"
    if [[ -n $repo_selected ]]; then
      BUFFER="clonrepo $repo_selected"
      CURSOR=${#BUFFER}
    fi
    zle redisplay
  else
    zle fzf-file-widget
  fi
}
zle -N clonrepo_widget
bindkey '^T' clonrepo_widget

encontrar() {
  case "$1" in
    -a) shift; find . -iname "$*" ;;
    -p) shift; find . -type d -iname "$*" ;;
    *) echo 'Uso: encontrar -a|-p <padrao>' >&2; return 1 ;;
  esac
}

encontrar_fuzzy() {
  case "$1" in
    -a) shift; fd --hidden --exclude .git . | fzf --query="$*" ;;
    -p) shift; fd --type d --hidden --exclude .git . | fzf --query="$*" ;;
    *) echo 'Uso: encontrar_fuzzy -a|-p <consulta>' >&2; return 1 ;;
  esac
}

xtar() {
  if (( $# < 1 || $# > 2 )); then
    echo 'Uso: xtar <arquivo.tar.gz> [diretorio_destino]' >&2
    return 1
  fi
  local archive="$1"
  local target_dir="${2:-${archive:t:r:r}}"
  [[ -f "$archive" ]] || { echo "Arquivo nao encontrado: $archive" >&2; return 1; }
  mkdir -p "$target_dir" && tar -xzf "$archive" -C "$target_dir"
}

senha() {
  local value
  value="$(LC_ALL=C tr -dc 'A-Za-z0-9!@#%+=_-' </dev/urandom | head -c 24)"
  if command -v termux-clipboard-set >/dev/null 2>&1; then
    printf '%s' "$value" | termux-clipboard-set
    echo 'Senha copiada para a area de transferencia.'
  else
    printf '%s\n' "$value"
  fi
}

hora() {
  [[ -n "$1" ]] || { echo 'Uso: hora <unix_timestamp>' >&2; return 1; }
  TZ=America/Sao_Paulo date -d "@$1" '+%A, %d de %B de %Y, %H:%M:%S %Z'
}

cc() {
  printf '%.2f\n' $(( $* ))
}

_aiGen() {
  emulate -L zsh
  local backend="$1" prompt="$2" content="$3" msg
  case "$backend" in
    codex)
      msg="$(printf '%s\n' "$content" | codex exec --ephemeral --sandbox read-only \
        --skip-git-repo-check "$prompt")" || return 1
      ;;
    claude)
      msg="$(printf '%s\n' "$content" | claude --bare -p \
        --append-system-prompt "$prompt")" || return 1
      ;;
    *) echo "Backend desconhecido: $backend" >&2; return 2 ;;
  esac
  msg="${msg#\`\`\`*$'\n'}"
  msg="${msg%\`\`\`}"
  printf '%s\n' "$msg"
}

vai() {
  emulate -L zsh
  local backend='codex'
  local -a words=()
  local arg
  for arg in "$@"; do
    case "$arg" in
      --codex) backend='codex' ;;
      --claude) backend='claude' ;;
      *) words+=("$arg") ;;
    esac
  done

  git add . || return 1
  if git diff --cached --quiet; then
    echo 'vai: nada para commitar.' >&2
    return 1
  fi

  if (( ${#words[@]} )); then
    git commit -m "${words[*]}" && git push
    return $?
  fi

  local prompt='Generate one terse git commit message from the supplied staged diff. Output only the message. Use an appropriate Conventional Commits prefix, imperative mood, lowercase subject, at most 72 characters, and Brazilian Portuguese unless the diff is overwhelmingly English.'
  local message
  message="$(_aiGen "$backend" "$prompt" "$(git diff --cached)")" || return 1
  [[ -n "$message" ]] || { echo 'vai: o backend retornou vazio.' >&2; return 1; }
  echo "Commit: $message"
  git commit -m "$message" && git push
}

criarRepo() {
  emulate -L zsh
  local visibility="$1" name="${2:-${PWD:t}}" path="${3:-.}"
  local flag
  case "$visibility" in
    publico|public|--public) flag='--public' ;;
    privado|private|--private) flag='--private' ;;
    *) echo 'Uso: criarRepo publico|privado [nome] [diretorio]' >&2; return 1 ;;
  esac
  cd "$path" || return 1
  git init
  gh repo create "$name" "$flag" --source=. --remote=origin || return 1
  if [[ ! -e README.md && ! -e readme.md ]]; then
    printf '# %s\n' "$name" > README.md
  fi
  git add .
  git commit -m 'chore: commit inicial' || return 1
  git branch -M main
  git push -u origin main
}

criarRepoAqui() {
  criarRepo "$1" "${PWD:t}" .
}

repos() {
  emulate -L zsh
  local selected
  selected="$(gh repo list --limit 1000 --json nameWithOwner,description \
    --template '{{range .}}{{.nameWithOwner}}\t{{.description}}{{"\n"}}{{end}}' \
    | fzf --with-nth=1,2 | cut -f1)"
  [[ -n "$selected" ]] && clonrepo "$selected"
}

mudarVisibilidade() {
  local visibility="$1" repo
  repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)" || return 1
  case "$visibility" in
    publico|public) gh repo edit "$repo" --visibility public --accept-visibility-change-consequences ;;
    privado|private) gh repo edit "$repo" --visibility private --accept-visibility-change-consequences ;;
    *) echo 'Uso: mudarVisibilidade publico|privado' >&2; return 1 ;;
  esac
}

deletarRepoAtual() {
  local repo confirmation
  repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)" || return 1
  printf 'Digite exatamente "%s" para apagar permanentemente o repositorio: ' "$repo"
  read -r confirmation
  [[ "$confirmation" == "$repo" ]] || { echo 'Abortado.'; return 1; }
  gh repo delete "$repo" --yes
}

tirarPaginas() {
  [[ $# -eq 3 ]] || { echo 'Uso: tirarPaginas entrada.pdf primeira-pagina ultima-pagina' >&2; return 1; }
  qpdf "$1" --pages . "$2-$3" -- "${1:r}_paginas_${2}-${3}.pdf"
}

extractPages() {
  tirarPaginas "$@"
}

listarDrive() {
  rclone lsd meuDrive:
}

copiarDrive() {
  [[ -n "$1" ]] || { echo 'Uso: copiarDrive <caminho>' >&2; return 1; }
  local source="${1%/}"
  local name="${source:t}"
  if [[ -d "$source" ]]; then
    rclone sync "$source" "meuDrive:$name" --progress --create-empty-src-dirs
  elif [[ -f "$source" ]]; then
    rclone copyto "$source" "meuDrive:$name" --progress
  else
    echo "Caminho nao encontrado: $source" >&2
    return 1
  fi
}

abrirDrive() {
  termux-open-url 'https://drive.google.com/drive/my-drive'
}

clonarDrive() {
  [[ -n "$1" ]] || { echo 'Uso: clonarDrive <folder-id> [destino]' >&2; return 1; }
  local id="${1:t}" destination="${2:-GoogleDrive_${1[1,12]}}"
  mkdir -p "$destination" || return 1
  rclone copy --drive-root-folder-id "$id" --create-empty-src-dirs --progress meuDrive: "$destination"
}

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

authenticate_accounts() {
    local github_login github_id

    if [ ! -r /dev/tty ]; then
        warn "No interactive terminal is available. Run 'gh auth login', 'codex login --device-auth', and 'claude auth login' later."
        return
    fi

    export BROWSER=termux-open-url

    log "Authenticating GitHub CLI"
    if ! gh auth status --hostname github.com >/dev/null 2>&1; then
        gh auth login --hostname github.com --git-protocol https --web \
            --scopes 'repo,read:org,gist,workflow,delete_repo' < /dev/tty
    fi
    gh auth setup-git

    github_login="$(gh api user --jq .login)"
    github_id="$(gh api user --jq .id)"
    if ! git config --global user.name >/dev/null 2>&1; then
        git config --global user.name "${github_login}"
    fi
    if ! git config --global user.email >/dev/null 2>&1; then
        git config --global user.email "${github_id}+${github_login}@users.noreply.github.com"
    fi
    git config --global init.defaultBranch main

    log "Authenticating Codex with ChatGPT"
    if ! codex login status >/dev/null 2>&1; then
        codex login --device-auth < /dev/tty || warn "Codex login was not completed; rerun 'codex login --device-auth' later."
    fi

    log "Authenticating Claude CLI"
    if ! claude auth status >/dev/null 2>&1; then
        claude auth login < /dev/tty || warn "Claude login was not completed; rerun 'claude auth login' later."
    fi

    if ! rclone listremotes 2>/dev/null | grep -Fxq 'meuDrive:'; then
        log "Configuring the meuDrive rclone remote used by the imported Zsh helpers"
        printf 'In rclone, choose a new remote, name it meuDrive, and select Google Drive.\n'
        rclone config < /dev/tty || warn "Rclone was not configured; run 'rclone config' later to enable the Drive helpers."
    fi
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
    install_python_tools
    install_shell_framework
    configure_zsh
    configure_git
    configure_termux_ui
    configure_default_shell
    configure_storage
    install_codex_cli
    install_claude_cli
    authenticate_accounts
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
