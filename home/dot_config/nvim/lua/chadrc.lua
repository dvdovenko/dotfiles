-- This file needs to have same structure as nvconfig.lua
-- https://github.com/NvChad/ui/blob/v3.0/lua/nvconfig.lua
-- Please read that file to know all available options :(

---@type ChadrcConfig
local M = {}

M.base46 = {
  theme = "catppuccin",

  hl_override = {
    Comment = { italic = true },
    ["@comment"] = { italic = true },
  },
}

M.nvdash = { load_on_startup = true }
M.ui = {
  tabufline = {
    lazyload = false,
  },
}

-- :MasonInstallAll installs these on a fresh machine
M.mason = {
  pkgs = {
    "lua-language-server",
    "stylua",
    "prettier",
    "html-lsp",
    "css-lsp",
    "typescript-language-server",
    "json-lsp",
    "yaml-language-server",
    "tailwindcss-language-server",
    "eslint-lsp",
    "graphql-language-service-cli",
    "prisma-language-server",
    "bash-language-server",
    "rust-analyzer",
    "gopls",
    "dockerfile-language-server",
  },
}

return M
