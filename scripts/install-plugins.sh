#!/usr/bin/env bash
# Install the zsh and tmux plugins at fixed commits: every shell runs this code, on
# servers as a user with passwordless sudo. Safe to run again.
#   --update   move the commits below to the newest ones; installs nothing (make update)
set -euo pipefail
export PATH="/run/current-system/sw/bin:$HOME/.nix-profile/bin:$PATH"
case "${1:-}" in ''|--update) ;; *) echo "usage: $0 [--update]" >&2; exit 2 ;; esac

while read -r repo commit dir; do
  url="https://github.com/$repo.git"
  if [[ "${1:-}" = --update ]]; then
    newest="$(git ls-remote "$url" HEAD | cut -f1)"
    [[ "$newest" =~ ^[0-9a-f]{40}$ ]] || { echo "$repo: no commit found" >&2; exit 1; }
    [[ "$newest" != "$commit" ]] || continue
    sed -i.bak "s/$commit/$newest/" "$0" && rm "$0.bak"
    echo "$repo: https://github.com/$repo/compare/${commit:0:12}...${newest:0:12}"
    continue
  fi
  target="$HOME/$dir"
  # Files that are not a clone belong to the user.
  if [[ ! -e "$target/.git" && -n "$(ls -A "$target" 2>/dev/null)" ]]; then continue; fi
  [[ -e "$target/.git" ]] || git init -q "$target"
  [[ "$(git -C "$target" rev-parse -q --verify HEAD || true)" != "$commit" ]] || continue
  git -C "$target" fetch -q --depth=1 "$url" "$commit"
  # Without --force: local edits stop the update instead of disappearing.
  git -C "$target" checkout -q --detach "$commit"
  echo "$repo: ${commit:0:12}"
done <<'PLUGINS'
ohmyzsh/ohmyzsh 632ed7fc4db05c69070e0aae261a16c0401ce89a .oh-my-zsh
djui/alias-tips 41cb143ccc3b8cc444bf20257276cb43275f65c4 .config/zsh/plugins/alias-tips
zsh-users/zsh-autosuggestions 85919cd1ffa7d2d5412f6d3fe437ebdbeeec4fc5 .config/zsh/plugins/zsh-autosuggestions
zdharma-continuum/fast-syntax-highlighting 4672ad5dd9ad68a7effc1476d65afb7c584ce2b3 .config/zsh/plugins/fast-syntax-highlighting
tmux-plugins/tpm e261deb1b47614eed3400089ce7197dc68acc4eb .config/tmux/plugins/tpm
tmux-plugins/tmux-yank acfd36e4fcba99f8310a7dfb432111c242fe7392 .config/tmux/plugins/tmux-yank
tmux-plugins/tmux-sensible 25cb91f42d020f675bb0a2ce3fbd3a5d96119efa .config/tmux/plugins/tmux-sensible
tmux-plugins/tmux-resurrect cff343cf9e81983d3da0c8562b01616f12e8d548 .config/tmux/plugins/tmux-resurrect
tmux-plugins/tmux-continuum 0698e8f4b17d6454c71bf5212895ec055c578da0 .config/tmux/plugins/tmux-continuum
christoomey/vim-tmux-navigator fb217852efb294a50a10507fc8d53709696b6e23 .config/tmux/plugins/vim-tmux-navigator
PLUGINS
