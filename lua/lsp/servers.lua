-- TypeScript: TypeScript 7 (the native compiler) brings its own language server (`tsc --lsp`)
-- and no tsserver.js, so ts_ls can't use it. Each project gets the server that matches the
-- TypeScript it installs: tsc for 7+ (or no TypeScript at all; Mason's tsc is 7), ts_ls for
-- projects still on 6 or older.
local function ts_major(bufnr)
  local pkg = vim.fs.find("node_modules/typescript/package.json", {
    upward = true,
    path = vim.fs.dirname(vim.api.nvim_buf_get_name(bufnr)),
  })[1]
  if not pkg then
    return nil
  end
  local ok, data = pcall(vim.json.decode, table.concat(vim.fn.readfile(pkg), "\n"))
  return ok and tonumber(tostring(data.version or ""):match("^(%d+)")) or nil
end

local base_root_dirs = {}
local function lspconfig_root_dir(name)
  if base_root_dirs[name] == nil then
    local file = vim.api.nvim_get_runtime_file("lsp/" .. name .. ".lua", false)[1]
    base_root_dirs[name] = file and dofile(file).root_dir or false
  end
  return base_root_dirs[name] or nil
end

local function ts_root_dir(name, wants)
  return function(bufnr, on_dir)
    if not wants(ts_major(bufnr)) then
      return
    end
    local base = lspconfig_root_dir(name)
    if base then
      return base(bufnr, on_dir)
    end
    on_dir(vim.fn.getcwd())
  end
end

return {
  -- vtsls = {
  --   filetypes = {
  --     "javascript",
  --     "javascriptreact",
  --     "typescript",
  --     "typescriptreact",
  --   },
  --   settings = {
  --     typescript = {
  --       updateImportsOnFileMove = { enabled = "always" },
  --       suggest = { completeFunctionCalls = true },
  --     },
  --     javascript = {
  --       updateImportsOnFileMove = { enabled = "always" },
  --     },
  --   },
  -- },
  ts_ls = {
    root_dir = ts_root_dir("ts_ls", function(major)
      return major ~= nil and major < 7
    end),
  },
  tsc = {
    root_dir = ts_root_dir("tsc", function(major)
      return major == nil or major >= 7
    end),
    -- the project's own TypeScript 7 when it has one, else Mason's
    cmd = function(dispatchers, config)
      local bin = "tsc"
      local root = (config or {}).root_dir
      local project = root and vim.fs.joinpath(root, "node_modules", ".bin", "tsc")
      if project and vim.fn.executable(project) == 1 then
        bin = project
      end
      return vim.lsp.rpc.start({ bin, "--lsp", "--stdio" }, dispatchers)
    end,
  },
  pyright = {
    settings = {
      python = {
        venvPath = ".",
        venv = ".venv",
        analysis = {
          autoImportCompletions = true,
          autoSearchPaths = true,
          useLibraryCodeForTypes = true,
        },
      },
    },
  },
  lua_ls = {},
  clangd = {},
  -- rust_analyzer: started by rustaceanvim (plugins/lang-extras.lua), not here.
  html = {
    init_options = {
      provideFormatter = false, -- defer to prettier
    },
  },
  cssls = {
    settings = {
      css = {
        lint = {
          emptyRules = "ignore",
        },
      },
    },
  },
  postgres_lsp = {},
  gopls = {
    settings = {
      gopls = {
        gofumpt = true, -- same style conform applies on <M-F>
        staticcheck = true, -- VS Code Go's default linter, built into gopls
        completeUnimported = true,
        usePlaceholders = false,
        analyses = {
          nilness = true,
          unusedparams = true,
          unusedwrite = true,
          useany = true,
        },
        hints = {
          assignVariableTypes = true,
          compositeLiteralFields = true,
          constantValues = true,
          functionTypeParameters = true,
          parameterNames = true,
          rangeVariableTypes = true,
        },
      },
    },
  },
}
