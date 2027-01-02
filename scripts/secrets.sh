#!/usr/bin/env bash
# Create or edit a NixOS host's encrypted secrets: secrets.sh HOST [SSH_TARGET]
# The file stays in $DOTFILES_PRIVATE, outside this public repository.
# Readable by your local age key and by the server's own SSH host key.
set -euo pipefail
cd "$(dirname "$0")/.."
host="${1:?usage: secrets.sh HOST [SSH_TARGET]}"
target="${2:-$host}"
private="${DOTFILES_PRIVATE:-$HOME/.config/dotfiles-private}"
[[ -f "$private/hosts/$host.nix" ]] || { echo "$private/hosts/$host.nix not found" >&2; exit 1; }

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

file="$private/secrets/$host.yaml"
if [[ ! -e "$file" ]]; then
  mkdir -p "$private/secrets"
  server_key="$(ssh "$target" cat /etc/ssh/ssh_host_ed25519_key.pub | ssh-to-age)"
  # One line per key in the file; sops wants commas.
  own_keys="$(age-keygen -y "$SOPS_AGE_KEY_FILE" | paste -sd, -)"
  encrypted="$(echo 'help: "Names: tailscale-auth-key, cloudflare-tunnel (credentials JSON), <app>-env (NAME=value lines)"' \
    | sops --encrypt --age "$own_keys,$server_key" \
      --input-type yaml --output-type yaml /dev/stdin)"
  printf '%s\n' "$encrypted" > "$file"
fi
status=0
sops "$file" || status=$?
# 200: the editor closed without changes.
[[ "$status" = 0 || "$status" = 200 ]] || exit "$status"
echo "Saved $file (encrypted). Apply it with: make deploy HOST=$host"
