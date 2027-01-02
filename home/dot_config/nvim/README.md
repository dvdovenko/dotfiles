# Neovim

NvChad provides LSP completion, snippets, Telescope, Git signs, Neo-tree and Harpoon.
Mason tools load before LSP and are appended to `PATH`, preserving project tools.
Inside Neovim, `:MasonInstallAll` installs the language servers and formatters listed in
`lua/chadrc.lua`. Tree-sitter parsers listed in `lua/plugins/init.lua` install on first use.

Servers may need project configuration (for example ESLint, Tailwind or GraphQL). Node-based tools need
Node.js on `PATH`; launch Neovim from the project's Devbox environment if required.
On macOS, Tree-sitter uses Apple's compiler and the SDK selected by `xcrun`,
avoiding conflicts with an inherited `SDKROOT` or older Nix compiler.

[Copilot](https://github.com/zbirenbaum/copilot.lua) supplies automatic inline AI
suggestions. Run `:Copilot auth` once and complete GitHub sign-in. It requires
Copilot access and sends code context to GitHub. The native language server is
downloaded on first use. Use `:Copilot disable` to turn it off for the session.

| Key | Action |
| --- | --- |
| `Ctrl+Space` | Open completion |
| `Tab` / `Shift+Tab` | Navigate completion or jump through snippets |
| `Enter` | Confirm an explicitly selected completion |
| `Alt+l` | Accept Copilot suggestion |
| `Alt+]` / `Alt+[` | Next / previous AI suggestion |
| `Ctrl+]` | Dismiss AI suggestion |
| `gd` / `grr` / `K` | Definition / references / hover |
| `Space ra` / `gra` | Rename / code action |
| `Space fm` | Format with project-local Prettier when available, otherwise Mason |
| `Space ff` / `Space fw` | Find files / search project text |
| `Space ha` / `Ctrl+e` | Pin file / open Harpoon |

Files are formatted on save. Completion hides AI ghost text while its menu is open.
On macOS, configure the terminal's Option key as Alt/Esc+ if `Alt` shortcuts insert special characters.

`make check-nvim` tests the applied config with its installed plugins.

## Sessions and unsaved changes

Sessions are saved automatically on exit after opening a file, per working
directory and Git branch, under `stdpath("state")/sessions`.
Restore is explicit so opening a file does not replace your current workspace.
Sessions retain files and window layout, not unsaved buffer contents.

Normal quit and buffer-close commands ask before discarding unsaved changes.
Forced commands such as `:q!` and `:bd!` intentionally bypass confirmation.

## Windows, sessions and help

`Space` is the leader key. Press it and wait 300 ms to see available shortcuts.
Which-key also helps with prefixes such as `g` and `Ctrl-w`.

| Keys | Action |
| --- | --- |
| `Space ?` | Show keymaps for the current buffer |
| `Space qs` | Restore session for the current project |
| `Space ql` | Restore the last session |
| `Space qS` | Select a saved session |
| `Space x` | Close the current buffer, with confirmation for unsaved changes |
| `Ctrl-n` | Toggle the file sidebar |
| `Space ch` | Open NvChad's cheatsheet |

## Where to change things

| File | Content |
| --- | --- |
| `lua/plugins/init.lua` | Plugins and their options |
| `lua/mappings.lua` | Keys |
| `lua/configs/lspconfig.lua` | Language servers |
| `lua/configs/conform.lua` | Formatters by file type |
| `lua/chadrc.lua` | Theme, and the tools that Mason installs |

Based on the [NvChad](https://nvchad.com) starter, which is loaded as a plugin.
