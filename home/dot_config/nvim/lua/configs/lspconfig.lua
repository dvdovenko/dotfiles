require("nvchad.configs.lspconfig").defaults()

local servers = {
  "html",
  "cssls",
  "ts_ls",
  "jsonls",
  "yamlls",
  "tailwindcss",
  "eslint",
  "graphql",
  "prismals",
  "bashls",
  "rust_analyzer",
  "gopls",
  "dockerls",
}
-- complete/hover classes inside cn(), cva(), clsx() etc., not just class/className
vim.lsp.config("tailwindcss", {
  settings = {
    tailwindCSS = { classFunctions = { "cn", "cva", "cx", "clsx", "tw", "twMerge" } },
  },
})

-- schemas for package.json, tsconfig, GitHub workflows, docker-compose, ...
vim.lsp.config("jsonls", {
  settings = { json = { schemas = require("schemastore").json.schemas(), validate = { enable = true } } },
})
vim.lsp.config("yamlls", {
  settings = { yaml = { schemaStore = { enable = false, url = "" }, schemas = require("schemastore").yaml.schemas() } },
})

vim.lsp.enable(servers)

-- read :h vim.lsp.config for changing options of lsp servers
