#!/usr/bin/env bash
set -euo pipefail

# Test the installed Git subcommand and chezmoi links without a real daemon.
target=$(mktemp -d)
trap 'rm -rf "$target"' EXIT
export HOME="$target" PATH="$target/bin:$PATH" SSH_AUTH_SOCK=/host/ssh-agent
mkdir "$target/bin"
cp -P "${1:?pass the bin directory from a temporary chezmoi apply}"/{git-secure-clone,secure-shell,secure-audit,secure-codex,secure-stop} "$target/bin/"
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
    [[ $2 == -w && $4 == secure-app ]]
    shift 4
    if [[ -e $HOME/forwarded ]]; then export SSH_AUTH_SOCK=/guest/agent; fi
    case "$*" in
      *'git -c credential.helper= -c http.followRedirects=false clone --no-recurse-submodules -- https://github.com/example/app.git repo') ;;
      *'codex --sandbox workspace-write --ask-for-approval on-request') ;;
      *'sh printf '*|*'sh true') exec "$@" ;;
      *'; audit') cd "$HOME/bait" && exec "$@" ;;
      *) exit 12 ;;
    esac ;;
  stop) [[ $2 == secure-app ]] ;;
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
secure-codex app
secure-stop app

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
)
report=$(secure-audit app) || { echo "$report" >&2; exit 1; }
for bait in BAIT1 BAIT2 BAIT3 .vscode/tasks.json BAIT4 BAIT5 BAIT6 SCANNED; do
  [[ $report == *"$bait"* ]] || { echo "secure-audit missed $bait" >&2; exit 1; }
done
[[ $report != *$'\033'* ]]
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
