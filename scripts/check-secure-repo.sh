#!/usr/bin/env bash
set -Eeuo pipefail
trap 'echo "${0##*/}:$LINENO: check failed" >&2' ERR

# Apply the dotfiles to a temporary home, then test the sandbox commands without a real daemon.
repo="$(cd "$(dirname "$0")/.." && pwd)"
target=$(mktemp -d)
trap 'rm -rf "$target"' EXIT
export HOME="$target" PATH="$target/bin:$PATH" SSH_AUTH_SOCK=/host/ssh-agent
mkdir "$target/bin" "$target/applied"
# chezmoi's own config and state stay out of the real home directory.
chezmoi --source "$repo" --destination "$target/applied" --config "$target/chezmoi.toml" --config-format toml \
  --persistent-state "$target/chezmoi.boltdb" apply
for file in .zshenv .config/zsh/.zshrc .config/zsh/.zprofile .config/tmux/tmux.conf .config/starship.toml; do
  [[ -f "$target/applied/$file" ]]
done
cp -P "$target/applied/.local/bin"/{git-secure-clone,secure-shell,secure-audit,secure-codex,secure-stop} "$target/bin/"
cat > "$target/bin/sbx" <<'STUB'
#!/bin/bash
set -eu
[[ $1 == --no-input && -z ${SSH_AUTH_SOCK:-} ]] || exit 10
shift
echo "$*" >> "$HOME/log"
case $1 in
  settings)
    printf '[{"key":"ssh.agentSocketPath","value":"%s"},{"key":"kit.shortcuts.codex","value":""},{"key":"proxy.integratedAuth","value":false}]\n' "$(cat "$HOME/socket")" ;;
  secret)
    services='[]'
    if [[ $4 == --global && $* != *--service* && -e $HOME/secret ]]; then services='[{"service":"github"}]'; fi
    printf '{"secrets":%s,"custom_secrets":[],"env_only_count":0}\n' "$services" ;;
  create) [[ $* == 'create --name secure-app --skills off --static-mcp none --cpus 2 --memory 4g codex' ]] ;;
  inspect)
    printf '{"name":"secure-app","agent":"codex","effective_working_dir":"/home/agent/workspace","host_mounts":%s,"runtime_mounts":[],"mcp_mode":"static","mcp_servers":[],"kits":["docker.io/sbx/codex@sha256:test"]}\n' "$(cat "$HOME/mounts")" ;;
  exec)
    if [[ $2 == -i ]]; then shift; fi
    [[ $2 == -w && $4 == secure-app ]]
    shift 4
    if [[ -e $HOME/forwarded ]]; then export SSH_AUTH_SOCK=/guest/agent; fi
    case "$*" in
      *'git -c credential.helper= -c http.followRedirects=false clone --no-recurse-submodules -- https://github.com/example/app.git repo') ;;
      *'codex --sandbox workspace-write --ask-for-approval on-request') ;;
      *'sh printf '*|*'sh true'|*'sh cat') exec "$@" ;;
      *'tar -xf - '*) tar -tf - > "$HOME/copied" ;;
      *'install.sh --profile slim'*) ;;
      *'; audit') cd "$HOME/bait" && exec "$@" ;;
      *) exit 12 ;;
    esac ;;
  stop) [[ $2 == secure-app ]] ;;
  policy) [[ $* == *'--sandbox secure-app' ]] ;;
  *) exit 11 ;;
esac
STUB
chmod +x "$target/bin/sbx"
reject() {
  if "$@" >/dev/null 2>&1; then echo "Unexpected success: $*" >&2; exit 1; fi
}
: > "$target/socket"
echo '[]' > "$target/mounts"
reject git secure-clone https://user@example.com/repo
reject git secure-clone file:///repo
reject secure-shell --cloud
[[ ! -e "$target/log" ]]
git secure-clone https://github.com/example/app.git
[[ $(secure-shell app printf '<%s>' 'a b' '$(false)') == '<a b><$(false)>' ]]
[[ $(echo piped | secure-shell app cat) == piped ]]
secure-codex app
secure-stop app

# secure-nix must keep the host's SSH agent out too: the stub rejects it.
secure_nix="$repo/scripts/secure-nix.sh"
bash "$secure_nix" app
grep -qx install.sh "$target/copied"
touch "$target/forwarded"
reject bash "$secure_nix" app
rm "$target/forwarded"

# The audit must report every bait, and must not pass escape sequences on.
mkdir -p "$target/bait/.vscode"
printf '#!/bin/sh\nfor a; do case $a in */osv-scanner-*) printf "#!/bin/sh\\necho SCANNED\\n" > "$a" ;; esac; done\n' > "$target/bin/curl"
printf '#!/bin/sh\nexit 0\n' > "$target/bin/sha256sum"
chmod +x "$target/bin/curl" "$target/bin/sha256sum"
(
  cd "$target/bait"
  echo '{"scripts":{"postinstall":"echo BAIT1"}}' > package.json
  echo '{"packages":{"node_modules/BAIT2":{"resolved":"https://example.com/BAIT3.tgz","hasInstallScript":true}}}' > package-lock.json
  echo '{"runOn":"folderOpen"}' > .vscode/tasks.json
  printf 'const a = 1;%200sBAIT4()\neval(atob("BAIT5"))\n' '' > a.js
  printf '\177ELF' > "$(printf 'BAIT6\033[2J')"
  printf '/* \0 */\neval(atob("BAIT7"))\n' > nul.js
  # Whatever order find uses, malformed files surround the real ones.
  mkdir -p a/bad m/hook z/bad gyp
  echo '{' | tee a/bad/package.json > z/bad/package.json
  echo '{"scripts":{"postinstall":"echo BAIT8"},"dependencies":{"x":"https://example.com/BAIT9.tgz","y":"^1.0.0","z":"npm:GOOD@1"}}' > m/hook/package.json
  echo '{"packages":{"node_modules/BAIT10":{"resolved":"https://example.com/BAIT11.tgz","hasInstallScript":true}}}' > m/hook/npm-shrinkwrap.json
  : > gyp/binding.gyp
)
# A socket as stdin makes bash read .bashrc, which must not replace the PATH of the audit.
on_socket='import socket, subprocess, sys
stdin, peer = socket.socketpair()
sys.exit(subprocess.call(sys.argv[1:], stdin=stdin))'
report=$(python3 -I -c "$on_socket" secure-audit app) || { echo "$report" >&2; exit 1; }
for bait in BAIT1 BAIT2 BAIT3 .vscode/tasks.json BAIT4 BAIT5 BAIT6 BAIT7 BAIT8 BAIT9 BAIT10 BAIT11 gyp/binding.gyp SCANNED; do
  [[ $report == *"$bait"* ]] || { echo "secure-audit missed $bait" >&2; exit 1; }
done
[[ $report != *$'\033'* && $report != *GOOD* && $report != *'NOT SHOWN'* ]]
for i in {1..60}; do echo "eval($i)"; done > "$target/bait/many.js"
[[ $(secure-audit app) == *'MORE LINES NOT SHOWN'* ]]
touch "$target/forwarded"
reject secure-shell app true
rm "$target/forwarded"
: > "$target/log"
echo '[{}]' > "$target/mounts"
reject secure-shell app true
echo '[]' > "$target/mounts"
touch "$target/secret"
reject git secure-clone https://github.com/example/app.git
rm "$target/secret"
echo /fixed/socket > "$target/socket"
reject git secure-clone https://github.com/example/app.git
if grep -Eq '^(create|exec) ' "$target/log"; then exit 1; fi
echo 'secure repo: Git dispatch, argument handling, audit, Codex flags, mount, credential and SSH checks passed'
