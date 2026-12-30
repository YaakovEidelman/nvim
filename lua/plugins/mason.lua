local function tool_list()
  local doctor = require("utils.doctor")
  local servers = vim.tbl_keys(require("lsp.servers"))
  -- Mason unpacks some packages with unzip (Linux/macOS); skip those until it exists,
  -- rather than failing (:Tools says how to install it)
  local unzip = vim.fn.has("win32") == 1 or vim.fn.executable("unzip") == 1
  local zipped = { stylua = true, clangd = true, codelldb = true, roslyn = true }
  local tools = {
    "shfmt",
    -- nvim-treesitter builds parsers with it; Mason's is always new enough, distro ones
    -- (Ubuntu) often aren't, and Windows has no package for it
    "tree-sitter-cli",
  }
  local by_toolchain = {
    -- node: ts_ls, pyright, html, cssls are npm packages, as are prettier and js-debug
    { doctor.node(), { "prettier", "js-debug-adapter" } },
    -- pip packages: Mason builds a venv for each, so a Python that can make one
    { doctor.python(), { "debugpy", "black", "ruff", "clang-format" } },
    { doctor.go(), { "delve", "goimports", "gofumpt", "gotestsum" } },
    { doctor.dotnet(), { "roslyn", "netcoredbg", "csharpier" } },
    { doctor.cargo(), { "rust-analyzer" } },
    { doctor.cc(), { "codelldb" } },
  }
  for _, group in ipairs(by_toolchain) do
    if group[1] then
      vim.list_extend(tools, group[2])
    end
  end
  local need = {
    ts_ls = doctor.node,
    tsc = doctor.node,
    pyright = doctor.node,
    html = doctor.node,
    cssls = doctor.node,
    gopls = doctor.go,
  }
  for _, server in ipairs(servers) do
    if not need[server] or need[server]() then
      table.insert(tools, server)
    end
  end
  table.insert(tools, "stylua")
  tools = vim.tbl_filter(function(t)
    return unzip or not zipped[t]
  end, tools)
  return tools
end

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
    -- The list depends on which toolchains exist, and checking Python and Node means running
    -- them (~100ms), so that happens after startup (utils.doctor.probe), then installs.
    opts = { ensure_installed = {}, run_on_start = false },
    config = function(_, opts)
      local mti = require("mason-tool-installer")
      mti.setup(opts)
      vim.api.nvim_create_autocmd("VimEnter", {
        once = true,
        callback = function()
          require("utils.doctor").probe(function()
            mti.setup({ ensure_installed = tool_list() })
            mti.check_install(false)
          end)
        end,
      })
    end,
  },
}
