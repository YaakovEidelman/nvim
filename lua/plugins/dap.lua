return {
  {
    "stevearc/overseer.nvim",
    lazy = false, -- nvim-dap's config calls enable_dap(); keys below would otherwise make it lazy
    keys = {
      -- Ctrl+F5 = run without debugging, as in VS Code (terminals send it as F29).
      { "<C-F5>", "<cmd>OverseerRun<cr>", desc = "Task: run (no debugger)" },
      { "<F29>", "<cmd>OverseerRun<cr>", desc = "Task: run (no debugger)" },
      { "<leader>or", "<cmd>OverseerRun<cr>", desc = "Task: run" },
      { "<leader>ot", "<cmd>OverseerToggle<cr>", desc = "Task: toggle list" },
    },
    config = function()
      require("overseer").setup({
        -- log_level = "INFO",
        dap = false, -- registered manually after dap loads to avoid load-order issues
      })
    end,
  },
  {
    "mfussenegger/nvim-dap",
    dependencies = { "theHamsta/nvim-dap-virtual-text", "mfussenegger/nvim-dap-python" },
    cmd = { "DapNew", "DapEval", "DapShowLog", "DapClearBreakpoints", "DapLaunchJson" },
    keys = {
      -- VS Code keys. Terminals send Shift+F5 / Shift+F11 as F17 / F23, so map both.
      {
        "<F5>",
        function()
          require("utils.debug_menu").start()
        end,
        desc = "Debug: start/continue",
      },
      { "<S-F5>", "<cmd>DapTerminate<cr>", desc = "Debug: stop" },
      { "<F17>", "<cmd>DapTerminate<cr>", desc = "Debug: stop" },
      {
        "<F9>",
        function()
          require("persistent-breakpoints.api").toggle_breakpoint()
        end,
        desc = "Debug: toggle breakpoint",
      },
      { "<F10>", "<cmd>DapStepOver<cr>", desc = "Debug: step over" },
      { "<F11>", "<cmd>DapStepInto<cr>", desc = "Debug: step into" },
      { "<S-F11>", "<cmd>DapStepOut<cr>", desc = "Debug: step out" },
      { "<F23>", "<cmd>DapStepOut<cr>", desc = "Debug: step out" },
      { "<leader>dj", "<cmd>DapLaunchJson<cr>", desc = "Debug: create/extend .vscode/launch.json" },
      {
        "<leader>dc",
        function()
          require("utils.debug_menu").start()
        end,
        desc = "Debug: start (programs and tests) / continue",
      },
      {
        "<leader>da",
        function()
          require("dap").run({
            type = "coreclr",
            request = "attach",
            name = "Attach debugger",
            processId = require("dap.utils").pick_process,
          })
        end,
        desc = "Debug: attach to process",
      },
      {
        "<leader>dR",
        function()
          require("dap").restart()
        end,
        desc = "Debug: restart",
      },
      { "<leader>dq", "<cmd>DapTerminate<cr>", desc = "Debug: stop" },
      { "<leader>dn", "<cmd>DapStepOver<cr>", desc = "Debug: step over" },
      { "<leader>di", "<cmd>DapStepInto<cr>", desc = "Debug: step into" },
      { "<leader>do", "<cmd>DapStepOut<cr>", desc = "Debug: step out" },
      { "<leader>dr", "<cmd>DapToggleRepl<cr>", desc = "Debug: toggle repl" },
      {
        "<leader>dh",
        function()
          require("dap.ui.widgets").hover()
        end,
        mode = { "n", "v" },
        desc = "Debug: hover",
      },
      {
        "<leader>dp",
        function()
          require("dap.ui.widgets").preview()
        end,
        mode = { "n", "v" },
        desc = "Debug: preview",
      },
      {
        "<leader>df",
        function()
          local widgets = require("dap.ui.widgets")
          widgets.centered_float(widgets.frames)
        end,
        desc = "Debug: frames",
      },
      {
        "<leader>ds",
        function()
          local widgets = require("dap.ui.widgets")
          widgets.centered_float(widgets.scopes)
        end,
        desc = "Debug: scopes",
      },
    },
    config = function()
      local dap = require("dap")
      local os_utils = require("utils.os")
      local mason = require("utils.mason")

      -- Adapters resolve their Mason binary when a session starts, so a missing debugger only
      -- warns when you try to use it (Mason installs them on startup; see plugins/mason.lua).
      local function lazy_adapter(pkg, win_rel, unix_rel, build)
        return function(cb, config)
          local bin = mason.resolve_bin(pkg, win_rel, unix_rel)
          if bin then
            cb(build(bin, config))
          end
        end
      end

      -- Python: nvim-dap-python registers the adapter and its configurations (current file,
      -- with arguments, attach, test method/class) and picks the project's .venv / $VIRTUAL_ENV.
      local debugpy_python = mason.find_bin("debugpy", "venv/Scripts/python.exe", "venv/bin/python")
      require("dap-python").setup(debugpy_python or (os_utils.is_windows and "python" or "python3"))
      require("dap-python").test_runner = "pytest"
      local python_names = {
        ["file"] = "Python: Current file",
        ["file:args"] = "Python: Current file with arguments",
        ["attach"] = "Python: Attach (host:port)",
        ["file:doctest"] = "Python: Doctests in current file",
      }
      for _, config in ipairs(dap.configurations.python or {}) do
        config.name = python_names[config.name] or config.name
      end

      local netcoredbg = lazy_adapter(
        "netcoredbg",
        "netcoredbg/netcoredbg.exe",
        "netcoredbg",
        function(bin)
          return {
            type = "executable",
            command = bin,
            args = { "--interpreter=vscode" },
            options = { detached = false },
          }
        end
      )
      dap.adapters.coreclr = netcoredbg
      dap.adapters.netcoredbg = netcoredbg

      -- C, C++ and Rust (rustaceanvim finds this one through Mason by itself).
      local codelldb = lazy_adapter(
        "codelldb",
        "extension/adapter/codelldb.exe",
        "extension/adapter/codelldb",
        function(bin)
          return {
            type = "server",
            port = "${port}",
            executable = { command = bin, args = { "--port", "${port}" } },
          }
        end
      )
      dap.adapters.codelldb = codelldb
      dap.adapters.lldb = codelldb -- CodeLLDB's type name in VS Code launch.json files
      require("dap.ext.vscode").type_to_filetypes["lldb"] = { "c", "cpp", "rust" }
      -- VS Code's CodeLLDB defaults to "simple" expressions (variable names and member paths in
      -- any language; prefix /nat for native C/C++). The bare adapter defaults to native
      -- C++ evaluation, which fails on Rust: hovering `sum` in Rust errored.
      dap.listeners.on_config["user.codelldb_expressions"] = function(config)
        if (config.type == "codelldb" or config.type == "lldb") and config.expressions == nil then
          config = vim.deepcopy(config)
          config.expressions = "simple"
        end
        return config
      end

      require("utils.node").setup_adapters(dap, mason)

      -- Debug menu entries that need no launch.json (see each module's header).
      require("utils.dotnet").setup()
      require("utils.cfamily").setup()
      require("utils.node").setup()
      require("utils.launch_json").setup()

      -- Variable values at the end of each line while stopped, like VS Code's inline values.
      require("nvim-dap-virtual-text").setup({
        virt_text_pos = "eol",
        highlight_changed_variables = true,
        all_frames = false,
      })
      -- K and mouse hover show values while debugging.
      require("utils.debug_hover").setup()

      require("utils.highlights").persist("dap", {
        DapBreakpointColor = { fg = "#FF0000" },
        DapLogPointColor = { fg = "#61AFEF" },
        DapStopped = { fg = "#ffe032" },
        DapStoppedLine = { bg = "#3c3800" },
      })

      vim.fn.sign_define("DapBreakpoint", {
        text = "●",
        texthl = "DapBreakpointColor",
      })

      vim.fn.sign_define("DapBreakpointCondition", { text = "◆", texthl = "DapBreakpointColor" })
      vim.fn.sign_define("DapLogPoint", { text = "◉", texthl = "DapLogPointColor" })
      -- The adapter could not place it (no code on that line, or the file is not part of the
      -- program being debugged). Shown hollow so it does not look like a working breakpoint.
      vim.fn.sign_define("DapBreakpointRejected", { text = "○", texthl = "DapBreakpointColor" })

      vim.fn.sign_define("DapStopped", {
        text = "▶",
        texthl = "DapStopped",
        linehl = "DapStoppedLine",
      })

      -- Open the debug UI when a session starts, like VS Code's Run and Debug view.
      -- It stays open afterwards so a crash's output is still readable; <leader>dt closes it.
      dap.listeners.after.event_initialized["dapui_autoopen"] = function()
        require("dapui").open()
      end

      require("overseer").enable_dap()
    end,
  },
}
