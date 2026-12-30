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
    -- Installs every Mason package this config uses, on startup, for each language whose
    -- toolchain is on this machine. Packages that need a toolchain to build (Go tools are
    -- `go install`ed, csharpier is a dotnet tool, Python ones are pip packages) are skipped
    -- until that toolchain exists, so a new machine never errors; install Go later and the next
    -- nvim start fetches the Go tools. When you add a tool to dap.lua / conform.lua, add it here.
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    dependencies = { "mason-org/mason.nvim", "mason-org/mason-lspconfig.nvim" },
    opts = function()
      local has = function(bin)
        return vim.fn.executable(bin) == 1
      end
      local servers = vim.tbl_keys(require("lsp.servers"))
      local tools = {
        "stylua",
        "shfmt",
      }
      local by_toolchain = {
        -- node: ts_ls, pyright, html, cssls are npm packages, as are prettier and js-debug
        { has("npm"), { "prettier", "js-debug-adapter" } },
        { has("python3") or has("python"), { "debugpy", "black", "ruff", "clang-format" } },
        { has("go"), { "delve", "goimports", "gofumpt", "gotestsum" } },
        { has("dotnet"), { "roslyn", "netcoredbg", "csharpier" } },
        { has("cargo"), { "rust-analyzer" } },
        { has("cc") or has("gcc") or has("clang"), { "codelldb" } },
      }
      for _, group in ipairs(by_toolchain) do
        if group[1] then
          vim.list_extend(tools, group[2])
        end
      end
      local need = {
        ts_ls = "npm",
        pyright = "npm",
        html = "npm",
        cssls = "npm",
        gopls = "go",
      }
      for _, server in ipairs(servers) do
        if not need[server] or has(need[server]) then
          table.insert(tools, server)
        end
      end
      return { ensure_installed = tools, run_on_start = true }
    end,
  },
}
