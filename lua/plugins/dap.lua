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
    cmd = { "DapNew", "DapEval", "DapShowLog", "DapClearBreakpoints", "DapLaunchJson" },
    keys = {
      -- VS Code keys. Terminals send Shift+F5 / Shift+F11 as F17 / F23, so map both.
      { "<F5>", "<cmd>DapContinue<cr>", desc = "Debug: start/continue" },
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
      { "<leader>dc", "<cmd>DapContinue<cr>", desc = "Debug: start/continue" },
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

      local debugpy_python =
        mason.resolve_bin("debugpy", "venv/Scripts/python.exe", "venv/bin/python")
      local netcoredbg_bin =
        mason.resolve_bin("netcoredbg", "netcoredbg/netcoredbg.exe", "netcoredbg")
      local codelldb_bin = mason.resolve_bin(
        "codelldb",
        "extension/adapter/codelldb.exe",
        "extension/adapter/codelldb"
      )

      dap.adapters.python = {
        type = "executable",
        command = debugpy_python,
        args = { "-m", "debugpy.adapter" },
        enrich_config = function(config, on_config)
          if not config.pythonPath then
            local venv_python
            if os_utils.is_windows then
              venv_python = vim.fn.getcwd() .. "/.venv/Scripts/python.exe"
            else
              venv_python = vim.fn.getcwd() .. "/.venv/bin/python"
            end
            if vim.fn.executable(venv_python) == 1 then
              config = vim.tbl_extend("force", config, { pythonPath = venv_python })
            end
          end
          on_config(config)
        end,
      }
      dap.adapters.debugpy = dap.adapters.python

      local csharp_common = {
        type = "executable",
        command = netcoredbg_bin,
        args = { "--interpreter=vscode" },
        options = {
          detached = false,
        },
      }
      dap.adapters.coreclr = csharp_common
      dap.adapters.netcoredbg = csharp_common

      dap.adapters.codelldb = {
        type = "server",
        port = "${port}",
        executable = {
          command = codelldb_bin,
          args = { "--port", "${port}" },
        },
      }

      -- This is just for reference when creating launch.json files
      -- dap.configurations.c = {
      -- 	{
      -- 		name = "Launch",
      -- 		type = "codelldb",
      -- 		request = "launch",
      -- 		program = function()
      -- 			local path = vim.fn.input("Executable: ", vim.fn.getcwd() .. "/", "file")
      -- 			return path:gsub("\\", "/")
      -- 		end,
      -- 		cwd = vim.fn.getcwd,
      -- 		stopOnEntry = false,
      -- 	},
      -- }

      require("utils.highlights").persist("dap", {
        DapBreakpointColor = { fg = "#FF0000" },
        DapStopped = { fg = "#ffe032" },
        DapStoppedLine = { bg = "#3c3800" },
      })

      vim.fn.sign_define("DapBreakpoint", {
        text = "●",
        texthl = "DapBreakpointColor",
      })

      vim.fn.sign_define("DapStopped", {
        text = "▶",
        texthl = "DapStopped",
        linehl = "DapStoppedLine",
      })

      -- Debug picker entries that need no launch.json (C# projects + launch profiles), and a
      -- "Create .vscode/launch.json" entry while none exists. Go entries come from nvim-dap-go.
      require("utils.dotnet").setup()
      require("utils.launch_json").setup()

      -- Open the debug UI when a session starts, like VS Code's Run and Debug view.
      -- It stays open afterwards so a crash's output is still readable; <leader>dt closes it.
      dap.listeners.after.event_initialized["dapui_autoopen"] = function()
        require("dapui").open()
      end

      require("overseer").enable_dap()
    end,
  },
}
