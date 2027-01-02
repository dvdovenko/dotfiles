#!/usr/bin/env bash
# Moved to ../install.sh; kept for existing `curl | bash` commands.
set -euo pipefail
local_installer="$(dirname "${BASH_SOURCE[0]:-.}")/../install.sh"
if [[ -n "${BASH_SOURCE[0]:-}" && -f "$local_installer" ]]; then
  exec bash "$local_installer" --yes "$@"
fi
curl -fsSL https://raw.githubusercontent.com/dvdovenko/dotfiles/main/install.sh | bash -s -- --yes "$@"
