#!/usr/bin/env bash
set -euo pipefail

# Low-rate checks for your own servers. Detects, never exploits; no load, fuzzing or password guessing.
# Scan only what you own. Run `ports` from outside (public IP) and over Tailscale: the answers differ.
usage() {
  cat >&2 <<'U'
usage: security-scan.sh ports IP        open TCP ports, service versions, TLS
       security-scan.sh web URL         headers, leaked files, misconfigurations
       security-scan.sh image IMAGE     known vulnerabilities in a container image
       security-scan.sh deps DIR        vulnerable dependencies and risky Dockerfiles
U
  exit 2
}
[[ $# == 2 && $2 != -* ]] || usage
repo=$(cd "$(dirname "$0")/.." && pwd)
tool() { nix --extra-experimental-features 'nix-command flakes' shell --inputs-from "$repo/nix" "nixpkgs#$1" -c "$@"; }
title() { printf '\n== %s\n' "$1"; }

case "$1" in
  ports)
    title "All TCP ports of $2"
    # Without root, nmap on macOS needs over ten minutes for this. 450 connections a second is no load.
    open=$(python3 -I -c '
import asyncio, errno, resource, sys
host, found = sys.argv[1], []
# About 1100 sockets wait at once when a firewall drops packets; macOS allows 256 by default.
hard = resource.getrlimit(resource.RLIMIT_NOFILE)[1]
limit = 2048 if hard == resource.RLIM_INFINITY else min(2048, hard)
resource.setrlimit(resource.RLIMIT_NOFILE, (limit, hard))
async def probe(port, slots):
    async with slots:
        try:
            # Long enough for the kernel to resend one lost packet.
            _, w = await asyncio.wait_for(asyncio.open_connection(host, port), 2.5)
            found.append(port)
            w.close()
        except (asyncio.TimeoutError, TimeoutError, ConnectionRefusedError, ConnectionResetError):
            pass
        except OSError as e:
            # A firewall that rejects with ICMP.
            if e.errno != errno.EHOSTUNREACH: raise
async def main():
    tasks, slots = [], asyncio.Semaphore(limit - 50)
    for first in range(1, 65536, 45):
        tasks += [asyncio.create_task(probe(p, slots)) for p in range(first, min(first + 45, 65536))]
        await asyncio.sleep(0.1)
    await asyncio.gather(*tasks)
asyncio.run(main())
print(",".join(map(str, sorted(found))))
' "$2") || { echo "scan of $2 failed" >&2; exit 1; }
    [[ -n $open ]] || { echo 'no open ports, or the host is unreachable'; exit 0; }
    tool nmap -Pn -n -sT -sV --version-light -p "$open" \
      --script ssl-cert,ssl-enum-ciphers,ssh2-enum-algos,ssh-auth-methods "$2"
    ;;
  web)
    [[ $2 =~ ^https?://[^/]+$ ]] || usage
    get() { curl -sk --max-time 10 "$@"; }
    title "Response headers of $2"
    headers=$(get -o /dev/null -D - "$2/") || { echo "$2 does not answer" >&2; exit 1; }
    sed -nE '1p;/^(server|x-powered-by|location|access-control-allow-)/Ip' <<<"$headers" | cut -c1-120
    for h in strict-transport-security content-security-policy x-content-type-options x-frame-options; do
      grep -qi "^$h:" <<<"$headers" || echo "missing: $h"
    done
    title 'Paths that should not be public (anything but 404, 403 or a login redirect needs a look)'
    for p in .env .git/config graphql metrics debug api/docs swagger.json actuator dashboard/ api/rawdata server-status backup.zip; do
      printf '%s /%s\n' "$(get -o /dev/null -w '%{http_code} %{size_download}B' "$2/$p" || true)" "$p"
      sleep 0.2
    done
    title 'nuclei: misconfigurations and exposed files'
    # In a container, so that exploit templates never land on this machine. -ni: nothing goes to third parties.
    docker run --rm --cap-drop ALL projectdiscovery/nuclei:v3.12.0 -u "$2" \
      -t http/misconfiguration/ -t http/exposures/ -severity low,medium,high,critical \
      -etags dos,fuzz,intrusive,brute-force,default-login -rl 15 -c 10 -ni -dr -nc -stats -si 30
    ;;
  image)
    title "Vulnerabilities in $2"
    tool trivy image --quiet --image-src remote --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed "$2"
    ;;
  deps)
    title "Dependencies and configuration in $2"
    tool trivy fs --quiet --scanners vuln,misconfig --severity HIGH,CRITICAL --ignore-unfixed \
      --skip-dirs '**/node_modules' --skip-dirs '**/worktrees' --skip-dirs '**/.cache' "$2"
    ;;
  *) usage ;;
esac
