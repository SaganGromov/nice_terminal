#!/data/data/com.termux/files/usr/bin/bash
# Galaxy A54 pre-onboarding mesh diagnostic. READ ONLY.
# No installs, no edits, no service changes, no secret file contents.
set +e
umask 077
[ -n "$PREFIX" ] || PREFIX=/data/data/com.termux/files/usr

S(){ printf '\n\n========== %s ==========\n' "$1"; }
H(){ command -v "$1" >/dev/null 2>&1; }
R(){ sed -E -e 's#(https?://)[^/@[:space:]]+@#\\1<redacted>@#g' -e 's/(github_pat_|gh[pousr]_|glpat-)[A-Za-z0-9_-]{10,}/<redacted-token>/g' -e 's/sk-[A-Za-z0-9_-]{12,}/<redacted-token>/g' -e 's/[0-9]{8,12}:AA[A-Za-z0-9_-]{20,}/<redacted-bot-token>/g'; }
M(){ if [ -e "$1" ]; then printf '%s | ' "$1"; stat -c '%a %U:%G %sB' "$1" 2>/dev/null; [ -f "$1" ] && sha256sum "$1" 2>/dev/null | awk '{print "sha12="substr($1,1,12)}'; else echo "$1 | absent"; fi; }
X(){ if [ -e "$1" ]; then printf '%s | PRESENT | ' "$1"; stat -c '%a %U:%G %sB' "$1" 2>/dev/null; echo 'CONTENT NOT READ'; else echo "$1 | absent"; fi; }

S IDENTITY
echo "diag_version=2026-09-18.3"
echo "timestamp=$(date '+%Y-%m-%d %H:%M:%S %z')"
echo "user=$(whoami)"; id
echo "HOME=$HOME"; echo "PREFIX=$PREFIX"; echo "SHELL=$SHELL"; echo "PATH=$PATH"
uname -a
if H getprop; then
 for p in ro.product.manufacturer ro.product.brand ro.product.model ro.product.device ro.product.cpu.abi ro.product.cpu.abilist ro.build.version.release ro.build.version.sdk ro.build.version.security_patch; do printf '%-30s %s\n' "$p" "$(getprop "$p")"; done
fi
H termux-info && termux-info 2>&1 | R

S ANDROID_APPS
if H cmd; then
 for p in com.termux com.termux.boot com.termux.api com.tailscale.ipn; do cmd package list packages "$p" 2>/dev/null | grep -q "package:$p" && echo "PRESENT $p" || echo "ABSENT_OR_NOT_VISIBLE $p"; done
fi
for c in termux-wake-lock termux-battery-status termux-job-scheduler termux-notification; do H "$c" && echo "PRESENT $c" || echo "ABSENT $c"; done

S RESOURCES
H free && free -h
df -h "$HOME" "$PREFIX" 2>/dev/null | awk '!seen[$1]++'
for p in "$HOME/.ssh" "$HOME/.codex" "$HOME/.codex-deepseek" "$HOME/.local" "$HOME/tailscale-android-ssh" "$PREFIX/share/texlive" "$PREFIX/lib/node_modules"; do [ -e "$p" ] && du -sh "$p" 2>/dev/null; done

S NETWORK
H ip && { ip -brief addr 2>&1 | R; ip route 2>&1 | R; }
H ss && ss -ltn 2>&1 | R
if H getent; then for h in mesh-lenovo mesh-wsl mesh-windows mesh-phone mesh-tablet mesh-a54; do printf '%-15s ' "$h"; getent hosts "$h" 2>/dev/null | head -1 || echo unresolved; done; fi

S INSTALLED_PACKAGES
H pkg && pkg list-installed 2>/dev/null | R
H npm && { echo "--- npm global ---"; timeout 20 npm ls -g --depth=0 2>&1 | R; }
H pipx && { echo "--- pipx ---"; timeout 20 pipx list 2>&1 | R; }
H uv && { echo "--- uv tools ---"; timeout 20 uv tool list 2>&1 | R; }
H cargo && { echo "--- cargo installs ---"; timeout 20 cargo install --list 2>&1 | R; }

S COMMAND_CAPABILITIES
for c in git gh git-lfs curl wget rsync rclone restic scp sftp ssh sshd ssh-keygen mosh nc socat rg fd fdfind fzf bat batcat eza lsd jq yq less tree htop btop ncdu gdu vim nvim nano tmux zellij shellcheck shfmt make cmake ninja python python3 pip pip3 pipx uv node npm pnpm yarn deno bun go gcc clang clangd rustc cargo rustup ruby perl php java javac sqlite3 pdflatex xelatex lualatex latexmk bibtex biber tlmgr kpsewhich pandoc quarto ffmpeg ffprobe magick convert gs zip unzip 7z codex deepseek deepseek-codex deepseek-balance saldoDeep claude gemini aider opencode goose tg-notify docker podman proot tailscale sv runsv service-daemon; do
 if H "$c"; then printf 'YES %-18s | %s\n' "$c" "$(command -v "$c")"; else printf 'NO  %-18s\n' "$c"; fi
done

S CUSTOM_BIN_AND_SHELL
for d in "$HOME/.local/bin" "$HOME/bin"; do echo "--- $d ---"; [ -d "$d" ] && find "$d" -maxdepth 1 -mindepth 1 -printf '%f\t%y\t%l\n' 2>/dev/null | sort || echo absent; done
for f in "$HOME/.bashrc" "$HOME/.profile" "$HOME/.zshrc" "$HOME/.zprofile" "$HOME/.config/mesh/shell.sh" "$HOME/.config/mesh/path.sh"; do M "$f"; done
grep -Hn 'mesh-managed\|tailscale-android-ssh' "$HOME/.bashrc" "$HOME/.profile" "$HOME/.zshrc" 2>/dev/null | R || true
if H zsh; then zsh -lc 'for c in codex deepseek claude tg-notify gh pdflatex rg fd fzf bat eza nvim; do printf "%s=" "$c"; command -v "$c" 2>/dev/null || echo absent; done' 2>/dev/null; fi

S SSH
M "$HOME/.ssh"
[ -d "$HOME/.ssh" ] && find "$HOME/.ssh" -maxdepth 1 -mindepth 1 -printf '%f\t%y\t%m\t%sB\n' 2>/dev/null | sort
for f in "$HOME"/.ssh/*.pub; do [ -f "$f" ] && { printf '%s | ' "$(basename "$f")"; ssh-keygen -lf "$f" 2>/dev/null; }; done
[ -f "$HOME/.ssh/authorized_keys" ] && echo "authorized_keys_lines=$(grep -cv '^[[:space:]]*$' "$HOME/.ssh/authorized_keys")"
for f in "$HOME/.ssh/config" "$HOME/.ssh/config.mesh"; do M "$f"; [ -r "$f" ] && grep -Ei '^[[:space:]]*(Host|HostName|User|Port|IdentityFile|Include|ProxyJump)[[:space:]]+' "$f" | R; done
M "$PREFIX/etc/ssh/sshd_config"
[ -r "$PREFIX/etc/ssh/sshd_config" ] && grep -Ei '^[[:space:]]*(Port|PasswordAuthentication|PubkeyAuthentication|PermitRootLogin|AuthorizedKeysFile)[[:space:]]+' "$PREFIX/etc/ssh/sshd_config" | R
pgrep -x sshd >/dev/null 2>&1 && echo sshd_running=yes || echo sshd_running=no
for h in mesh-lenovo mesh-wsl mesh-windows mesh-phone mesh-tablet; do echo "--- $h ---"; ssh -G "$h" 2>/dev/null | grep -E '^(hostname|user|port|identityfile) ' | head -8 | R; if H timeout; then o="$(timeout 7 ssh -n -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=yes "$h" true 2>&1)"; q=$?; echo "ssh_exit=$q"; printf '%s\n' "$o" | sed -n '1,3p' | R; fi; done

S PERSISTENCE
dpkg-query -W termux-services termux-api 2>/dev/null || true
for p in "$HOME/.termux/boot" "$PREFIX/var/service/sshd" "$HOME/.local/bin/ensure-termux-sshd"; do M "$p"; done
[ -d "$HOME/.termux/boot" ] && for f in "$HOME/.termux/boot"/*; do [ -f "$f" ] && echo "$(basename "$f") sha12=$(sha256sum "$f" | cut -c1-12)"; done
H sv && [ -d "$PREFIX/var/service/sshd" ] && sv status "$PREFIX/var/service/sshd" 2>&1 | R

S GIT_GITHUB_MESH
H git && git --version
H gh && gh auth status 2>&1 | R
repo="$HOME/tailscale-android-ssh"
if [ -d "$repo/.git" ]; then git -C "$repo" status --short --branch | R; echo "HEAD=$(git -C "$repo" rev-parse --short HEAD)"; git -C "$repo" config --get remote.origin.url | R; else echo "mesh_repo_checkout=absent"; fi

S AI_AND_LATEX
for f in "$HOME/.codex/AGENTS.md" "$HOME/.codex/config.toml" "$HOME/.codex-deepseek/config.toml"; do M "$f"; done
X "$HOME/.codex/auth.json"; X "$HOME/.config/tg-agent/env"; X "$HOME/tailscale-android-ssh/API_KEY"
M "$PREFIX/etc/profile.d/texlive.sh"
[ -d "$PREFIX/share/texlive" ] && du -sh "$PREFIX/share/texlive" 2>/dev/null

S SUMMARY
for c in git ssh sshd codex deepseek saldoDeep tg-notify gh python3 node npm rg fd fzf bat eza jq rclone rsync tmux nvim sqlite3 tree htop ncdu gpg age wget pdflatex; do H "$c" && printf 'yes %-14s %s\n' "$c" "$(command -v "$c")" || printf 'no  %-14s\n' "$c"; done
[ -d "$repo/.git" ] && echo mesh_checkout=yes || echo mesh_checkout=no
[ -f "$HOME/.ssh/config.mesh" ] && echo ssh_config_mesh=yes || echo ssh_config_mesh=no
[ -d "$HOME/.termux/boot" ] && echo boot_dir=yes || echo boot_dir=no
echo "free_home=$(df -h "$HOME" 2>/dev/null | awk 'NR==2{print $4" free of "$2}')"

S END
echo "DIAG_DONE version=2026-09-18.3"
echo "No package installation or configuration change was performed."
