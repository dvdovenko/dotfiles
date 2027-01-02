# scripts/install-plugins.sh installs and updates the plugins, never the shell startup.
ZPLUGINDIR="${ZDOTDIR:-$HOME/.config/zsh}/plugins"
for plugin in alias-tips zsh-autosuggestions fast-syntax-highlighting; do
  [[ ! -f "$ZPLUGINDIR/$plugin/$plugin.plugin.zsh" ]] || source "$ZPLUGINDIR/$plugin/$plugin.plugin.zsh"
done
