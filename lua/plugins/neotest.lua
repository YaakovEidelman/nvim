-- Test explorer for Go and C#: run/debug the test under the cursor, a file, or everything,
-- with pass/fail signs in the gutter and failures as diagnostics. Like VS Code's Testing view.
local function nt()
  return require("neotest")
end

return {
  {
    "nvim-neotest/neotest",
    dependencies = {
      "nvim-neotest/nvim-nio",
      "nvim-lua/plenary.nvim",
      "nvim-treesitter/nvim-treesitter",
      { "fredrikaverpil/neotest-golang", version = "*" },
      "nsidorenco/neotest-vstest",
      "leoluz/nvim-dap-go",
    },
    keys = {
      { "<leader>rt", function() nt().run.run() end, desc = "Test: run nearest" },
      { "<leader>rd", function() nt().run.run({ strategy = "dap" }) end, desc = "Test: debug nearest" },
      { "<leader>dT", function() nt().run.run({ strategy = "dap" }) end, desc = "Debug: nearest test" },
      { "<leader>rf", function() nt().run.run(vim.fn.expand("%")) end, desc = "Test: run file" },
      { "<leader>ra", function() nt().run.run(vim.uv.cwd()) end, desc = "Test: run all" },
      { "<leader>rl", function() nt().run.run_last() end, desc = "Test: run last" },
      { "<leader>rx", function() nt().run.stop() end, desc = "Test: stop" },
      { "<leader>rs", function() nt().summary.toggle() end, desc = "Test: toggle explorer" },
      { "<leader>ro", function() nt().output.open({ enter = true, auto_close = true }) end, desc = "Test: show output" },
      { "<leader>rO", function() nt().output_panel.toggle() end, desc = "Test: toggle output panel" },
      { "[t", function() nt().jump.prev({ status = "failed" }) end, desc = "Test: previous failure" },
      { "]t", function() nt().jump.next({ status = "failed" }) end, desc = "Test: next failure" },
    },
    config = function()
      -- Read by neotest-vstest when it is required, so set it first.
      vim.g.neotest_vstest = {
        dap_settings = { type = "netcoredbg" }, -- adapter defined in plugins/dap.lua
      }
      require("neotest").setup({
        adapters = {
          require("neotest-golang")({ runner = "gotestsum" }), -- gotestsum comes from Mason
          require("neotest-vstest"),
        },
      })
    end,
  },
}
