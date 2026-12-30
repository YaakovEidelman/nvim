-- Language plugins that are not LSP servers. LSP servers live in lua/lsp/servers.lua, their
-- Mason packages in plugins/mason.lua, debugging in plugins/dap.lua, tests in plugins/neotest.lua.
return {
  { "theHamsta/nvim-dap-virtual-text", lazy = true },
  { "mfussenegger/nvim-dap-python", lazy = true },
  {
    -- Rust: runs rust-analyzer itself (so rust_analyzer is not in lsp/servers.lua), fills the
    -- debug menu with the crate's binaries and tests ("debuggables", via codelldb), and is the
    -- neotest adapter for Rust. Lazy-loads on its own; it must not be lazy-loaded by lazy.nvim.
    "mrcjkb/rustaceanvim",
    version = "*",
    lazy = false,
    init = function()
      vim.g.rustaceanvim = {
        server = {
          default_settings = {
            ["rust-analyzer"] = {
              check = { command = "clippy" }, -- clippy lints on save, like VS Code's rust-analyzer default
              cargo = { allFeatures = true },
            },
          },
        },
        dap = { autoload_configurations = true },
      }
    end,
  },
  { "nvim-neotest/neotest-python", lazy = true },
  { "nvim-neotest/neotest-jest", lazy = true },
  { "marilari88/neotest-vitest", lazy = true },
  { "orjangj/neotest-ctest", lazy = true },
}
