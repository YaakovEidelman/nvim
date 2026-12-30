return {
  {
    -- Registers the "go" debug adapter (delve, installed by Mason) and the debug picker entries:
    -- Debug, Debug (Arguments), Debug Package, Attach, Debug test, Debug test (go.mod).
    -- Also what neotest-golang uses to debug a test, and what launch.json `"type": "go"` uses.
    "leoluz/nvim-dap-go",
    ft = { "go", "gomod" },
    dependencies = { "mfussenegger/nvim-dap" },
    opts = {},
  },
}
