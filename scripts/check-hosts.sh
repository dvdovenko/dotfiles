#!/usr/bin/env bash
# Mistakes in a host file must fail the evaluation: on a server they lock the owner out
# or silently drop an application. Evaluates small hosts; builds nothing.
set -Eeuo pipefail
trap 'echo "${0##*/}:$LINENO: check failed" >&2' ERR
repo="$(cd "$(dirname "$0")/.." && pwd)"
target="$(mktemp -d)"
trap 'rm -rf "$target"' EXIT
mkdir -p "$target/keys/hosts" "$target/keys/secrets" "$target/nokeys/hosts"
echo 'ssh-ed25519 AAAA test' > "$target/keys/authorized_keys"
echo ' ' > "$target/nokeys/authorized_keys"

# host DIRECTORY NAME SETTINGS: the template plus these settings.
host() {
  printf '{ lib, ... }: {\n  imports = [ %s/nix/hosts/example.nix ];\n%s\n}\n' "$repo" "$3" > "$target/$1/hosts/$2.nix"
}
tunnel='dotfiles.cloudflareTunnel = "00000000-0000-0000-0000-000000000000";'
app() { echo "dotfiles.apps.$1 = { command = \"/bin/true\"; port = $2; ${3:-} };"; }

host keys valid "$tunnel $(app a 1 'domain = "a.example.com";') $(app b 2 'domain = "b.example.com"; tailnet = true;')"
host keys same-port "$(app a 1) $(app b 1)"
host keys same-domain "$tunnel $(app a 1 'domain = "a.example.com";') $(app b 2 'domain = "a.example.com";')"
host keys no-tunnel "$(app a 1 'domain = "a.example.com";')"
host keys no-secret "$(app a 1 'secretEnv = true;')"
host keys no-tailnet "services.tailscale.enable = lib.mkForce false; $(app a 1 'tailnet = true;')"
host keys closed-ssh 'services.tailscale.enable = lib.mkForce false; services.openssh.openFirewall = false;'
host nokeys no-key ''
for name in valid same-domain; do echo 'cloudflare-tunnel: encrypted' > "$target/keys/secrets/$name.yaml"; done

# Prints "HOST: MESSAGE" for every failed assertion.
failures() {
  DOTFILES_PRIVATE="$target/$1" nix --extra-experimental-features 'nix-command flakes' eval --impure --raw \
    "$repo/nix#nixosConfigurations" --apply 'hosts: builtins.concatStringsSep "" (builtins.concatMap
      (name: map (a: "${name}: ${a.message}\n") (builtins.filter (a: !a.assertion) hosts.${name}.config.assertions))
      (builtins.attrNames hosts))'
}
failures keys > "$target/output"
failures nokeys >> "$target/output"

status=0
expect() {
  if ! grep -q "^$1: .*$2" "$target/output"; then echo "host '$1' was accepted; expected: $2" >&2; status=1; fi
}
expect same-port 'same port'
expect same-domain 'same domain'
expect no-tunnel 'requires dotfiles.cloudflareTunnel'
expect no-secret "Secret 'a-env' is missing"
expect no-tailnet 'requires services.tailscale.enable'
expect closed-ssh 'Closing public SSH'
expect no-key 'nobody could log in'
if grep '^valid:' "$target/output" >&2; then status=1; fi
# A new server records the release that it is installed with.
releases="$(DOTFILES_PRIVATE="$target/keys" nix --extra-experimental-features 'nix-command flakes' eval --impure --raw \
  "$repo/nix#nixosConfigurations.valid.config.system" --apply 's: "${s.stateVersion} ${s.nixos.release}"')"
if [[ "${releases% *}" != "${releases#* }" ]]; then
  echo "stateVersion in nix/hosts/example.nix is ${releases% *}, but servers run NixOS ${releases#* }" >&2
  status=1
fi
[[ $status != 0 ]] || echo 'hosts: lockouts, missing secrets and conflicting applications fail the evaluation'
exit "$status"
