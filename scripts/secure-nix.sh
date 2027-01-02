#!/usr/bin/env bash
set -euo pipefail

# Activate the slim Nix profile and these dotfiles in a git secure-clone sandbox.
cd "$(dirname "$0")/.."
[[ ${1:-} =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo 'usage: make secure-nix NAME=demo' >&2; exit 2; }
name=secure-$1

# Applies to this sandbox only and stays until the sandbox is removed.
sbx policy allow network cache.nixos.org:443,install.determinate.systems:443 --sandbox "$name" >/dev/null

# Tracked files only, without secrets: untrusted code will be able to read them.
git ls-files -z -- . ':!nix/secrets' ':!nix/hosts' ':!nix/authorized_keys' |
  COPYFILE_DISABLE=1 tar --no-xattrs --null -T - -cf - |
  sbx exec -i "$name" sh -c 'mkdir -p ~/dotfiles && tar -xf - -C ~/dotfiles'

sbx exec "$name" bash -euo pipefail -c '
  export USER=agent NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
  cd ~/dotfiles && git init -q . && git add -A
  if [ ! -e /nix/var/nix/profiles/default/bin/nix-daemon ]; then
    curl -sSfL https://install.determinate.systems/nix |
      sudo -E sh -s -- install linux --init none --no-confirm
  fi
  # install.sh would start the daemon without the sandbox proxy settings.
  sudo -E sh -c "exec /nix/var/nix/profiles/default/bin/nix-daemon" >/tmp/nix-daemon.log 2>&1 &
  sleep 2
  bash install.sh --profile slim --yes
  sudo pkill nix-daemon
  # The sandbox PATH has ~/.local/bin but not the Nix profile.
  mkdir -p ~/.local/bin && ln -sf ~/.nix-profile/bin/zsh ~/.local/bin/zsh
'
echo "Ready: secure-shell $1 zsh"
