# macOS packages remain in nix/darwin/homebrew.nix.
# Linux development machines (core profile). Nix owns core CLI tools.
if OS.linux?
  brew "ansible"
  brew "ansible-lint"
  brew "ffmpeg"
  brew "rclone"

  # Development runtimes and TUIs; node also runs Neovim's language servers.
  brew "node"
  brew "uv"
  brew "btop"
  brew "lazydocker"

  # Coding agents, same casks as on macOS.
  cask "claude-code@latest"
  cask "codex"
end
