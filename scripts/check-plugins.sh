#!/usr/bin/env bash
# install-plugins.sh against a local repository: fixed commits, repeats, local edits, --update.
set -Eeuo pipefail
trap 'echo "${0##*/}:$LINENO: check failed" >&2' ERR
repo="$(cd "$(dirname "$0")/.." && pwd)"
target="$(mktemp -d)"
trap 'rm -rf "$target"' EXIT
script="$target/install-plugins.sh"
cp "$repo/scripts/install-plugins.sh" "$script"
list="$(sed -n "/<<'PLUGINS'/,/^PLUGINS/p" "$script" | grep /)"

# Everything that the config files load is in the list.
while read -r plugin; do
  grep -q "^$plugin [0-9a-f]\{40\} .config/tmux/plugins/${plugin#*/}$" <<< "$list" || { echo "not pinned: $plugin" >&2; exit 1; }
done < <(sed -nE "s/^set -g @plugin '([^']*)'.*/\1/p" "$repo/home/dot_config/tmux/tmux.conf")
while read -r plugin; do
  grep -q " .config/zsh/plugins/$plugin$" <<< "$list" || { echo "not pinned: $plugin" >&2; exit 1; }
done < <(sed -nE 's/^for plugin in (.*); do/\1/p' "$repo/home/dot_config/zsh/plugins.zsh" | tr ' ' '\n')
# By default oh-my-zsh looks for updates when a shell starts.
grep -q "^zstyle ':omz:update' mode disabled" "$repo/home/dot_config/zsh/dot_zshrc"

# Every GitHub URL leads to one local repository with two commits.
export HOME="$target/home" GIT_CONFIG_GLOBAL="$target/gitconfig" GIT_CONFIG_NOSYSTEM=1
mkdir "$HOME"
git config --global user.name check
git config --global user.email check@example.com
git config --global uploadpack.allowAnySHA1InWant true
git init -q "$target/remote"
commit() { echo "$1" > "$target/remote/file"; git -C "$target/remote" add file; git -C "$target/remote" commit -qm "$1"; git -C "$target/remote" rev-parse HEAD; }
old="$(commit old)"
new="$(commit new)"
while read -r name _; do git config --global --add "url.file://$target/remote.insteadOf" "https://github.com/$name.git"; done <<< "$list"
sed -i.bak -E "s/ [0-9a-f]{40} / $old /" "$script"

count="$(wc -l <<< "$list")"
at() { # at COMMIT: every plugin is there
  local dir found=0
  while read -r _ _ dir; do [[ "$(git -C "$HOME/$dir" rev-parse HEAD)" = "$1" ]] && found=$((found + 1)); done <<< "$list"
  [[ "$found" -eq "$count" ]]
}
bash "$script" > /dev/null
at "$old"
[[ -z "$(bash "$script")" ]] # Nothing left to do.

bash "$script" --update > /dev/null
[[ "$(grep -c " $new " "$script")" -eq "$count" ]]
at "$old" # --update installs nothing.
bash "$script" > /dev/null
at "$new"

# Local edits and directories that are not clones survive.
sed -i.bak "s/ $new / $old /" "$script"
echo mine > "$HOME/.oh-my-zsh/file"
if bash "$script" > "$target/output" 2>&1; then echo 'a local edit was overwritten' >&2; exit 1; fi
[[ "$(cat "$HOME/.oh-my-zsh/file")" = mine ]]
rm -rf "$HOME/.oh-my-zsh/.git"
bash "$script" > /dev/null
[[ "$(cat "$HOME/.oh-my-zsh/file")" = mine ]]
echo 'plugins: all pinned, installed at fixed commits, updated only on request, local edits kept'
