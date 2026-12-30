-- Test explorer for Go, C#, Rust, Python, JS/TS (jest, vitest) and C/C++ (CTest): run/debug the test under the cursor, a file, or everything,
-- with pass/fail signs in the gutter and failures as diagnostics. Like VS Code's Testing view.
local function nt()
  return require("neotest")
end

-- Runs go through utils/test.lua, which rebuilds C/C++ CMake projects first.
local function run(args)
  return function()
    require("utils.test").run(type(args) == "function" and args() or args)
  end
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
      "nvim-neotest/neotest-python",
      "nvim-neotest/neotest-jest",
      "marilari88/neotest-vitest",
      "orjangj/neotest-ctest",
      "mrcjkb/rustaceanvim",
    },
    keys = {
      { "<leader>rt", run(nil), desc = "Test: run nearest" },
      { "<leader>rd", run({ strategy = "dap" }), desc = "Test: debug nearest" },
      { "<leader>dT", run({ strategy = "dap" }), desc = "Debug: nearest test" },
      { "<leader>rf", run(function()
        return vim.fn.expand("%:p")
      end), desc = "Test: run file" },
      { "<leader>ra", run(function()
        return vim.uv.cwd()
      end), desc = "Test: run all" },
      {
        "<leader>rl",
        function()
          nt().run.run_last()
        end,
        desc = "Test: run last",
      },
      {
        "<leader>rx",
        function()
          nt().run.stop()
        end,
        desc = "Test: stop",
      },
      {
        "<leader>rs",
        function()
          nt().summary.toggle()
        end,
        desc = "Test: toggle explorer",
      },
      {
        "<leader>ro",
        function()
          nt().output.open({ enter = true, auto_close = true })
        end,
        desc = "Test: show output",
      },
      {
        "<leader>rO",
        function()
          nt().output_panel.toggle()
        end,
        desc = "Test: toggle output panel",
      },
      {
        "[t",
        function()
          nt().jump.prev({ status = "failed" })
        end,
        desc = "Test: previous failure",
      },
      {
        "]t",
        function()
          nt().jump.next({ status = "failed" })
        end,
        desc = "Test: next failure",
      },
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
          (function()
            -- rustaceanvim's root() reads vim options, which errors when neotest calls it from
            -- a fast event ("E5560: getenv must not be called in a fast event context") and
            -- that error aborted test runs for every language. Hop to the main loop first.
            local rust = require("rustaceanvim.neotest")
            local root = rust.root
            rust.root = function(...)
              require("nio").scheduler()
              return root(...)
            end
            return rust
          end)(),
          require("neotest-python")({ runner = "pytest", dap = { justMyCode = false } }),
          require("neotest-jest")({}),
          require("neotest-vitest")({}),
          require("neotest-ctest").setup({ dap_adapter = "codelldb" }),
        },
      })
    end,
  },
}
