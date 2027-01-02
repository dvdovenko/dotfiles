#!/usr/bin/env bash
# Create or edit a NixOS host's encrypted secrets: secrets.sh HOST [SSH_TARGET]
# Readable by your local age key and by the server's own SSH host key.
set -euo pipefail
cd "$(dirname "$0")/.."
host="${1:?usage: secrets.sh HOST [SSH_TARGET]}"
target="${2:-$host}"
[[ -f "nix/hosts/$host.nix" ]] || { echo "nix/hosts/$host.nix not found" >&2; exit 1; }

if [[ -z "${DOTFILES_SECRETS_SHELL:-}" ]]; then
  DOTFILES_SECRETS_SHELL=1 exec nix --extra-experimental-features 'nix-command flakes' shell \
    --inputs-from "path:$PWD/nix" nixpkgs#{sops,age,ssh-to-age} --command bash "scripts/secrets.sh" "$@"
fi

umask 077
export SOPS_AGE_KEY_FILE="${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}"
if [[ ! -e "$SOPS_AGE_KEY_FILE" ]]; then
  mkdir -p "$(dirname "$SOPS_AGE_KEY_FILE")"
  age-keygen -o "$SOPS_AGE_KEY_FILE"
  echo "Back up $SOPS_AGE_KEY_FILE: it is needed to edit the secrets later." >&2
fi

file="nix/secrets/$host.yaml"
if [[ ! -e "$file" ]]; then
  mkdir -p nix/secrets
  server_key="$(ssh "$target" cat /etc/ssh/ssh_host_ed25519_key.pub | ssh-to-age)"
  encrypted="$(echo 'help: "Names: tailscale-auth-key, cloudflare-tunnel (credentials JSON), <app>-env (NAME=value lines)"' \
    | sops --encrypt --age "$(age-keygen -y "$SOPS_AGE_KEY_FILE"),$server_key" \
      --input-type yaml --output-type yaml /dev/stdin)"
  printf '%s\n' "$encrypted" > "$file"
fi
status=0
sops "$file" || status=$?
# 200: the editor closed without changes.
[[ "$status" = 0 || "$status" = 200 ]] || exit "$status"
git add -N "$file"
echo "Saved $file (encrypted, safe to commit). Apply it with: make deploy HOST=$host"
