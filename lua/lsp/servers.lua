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
  ts_ls = {},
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
