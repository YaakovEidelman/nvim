return {
  {
    "mason-org/mason.nvim",
    opts = {
      registries = {
        "github:mason-org/mason-registry",
        "github:Crashdummyy/mason-registry",
      },
    },
  },
  {
    "mason-org/mason-lspconfig.nvim",
    opts = {
      automatic_enable = false,
    },
    dependencies = {
      "mason-org/mason.nvim",
      "neovim/nvim-lspconfig",
    },
  },
  {
    -- Installs every Mason package this config depends on (LSPs, debuggers, formatters).
    -- When you add a tool to dap.lua / conform.lua / roslyn.lua, add it here too.
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    dependencies = { "mason-org/mason.nvim", "mason-org/mason-lspconfig.nvim" },
    opts = {
      ensure_installed = vim.list_extend(vim.tbl_keys(require("lsp.servers")), {
        -- debuggers (dap.lua)
        "debugpy",
        "netcoredbg",
        "codelldb",
        "delve", -- Go (nvim-dap-go)
        -- C# LSP (roslyn.lua)
        "roslyn",
        -- formatters (conform.lua)
        "stylua",
        "black",
        "ruff",
        "prettier",
        "shfmt",
        "clang-format",
        "csharpier",
        "goimports",
        "gofumpt",
        -- test runner output for neotest-golang
        "gotestsum",
      }),
      run_on_start = true,
    },
  },
}
