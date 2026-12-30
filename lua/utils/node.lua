-- Node / TypeScript debugging through js-debug (the adapter VS Code itself uses), from Mason.
--
-- Debug menu entries in a JS/TS buffer or a folder with package.json:
--   "Node: Launch current file"  runs ${file} with node (Node 23.6+ runs .ts files directly)
--   "npm: <script>"              one per package.json script, e.g. npm run dev, under the debugger
--   "Node: Attach to process"    pick a running node process
-- launch.json entries with "type": "node" or "pwa-node" work too.
local M = {}

local JS_FT = { "javascript", "typescript", "javascriptreact", "typescriptreact" }

function M.setup_adapters(dap, mason)
  -- Resolved when a session starts, so a missing js-debug only warns when it is needed.
  local function adapter(cb, config, full_type)
    local server = mason.resolve_bin(
      "js-debug-adapter",
      "js-debug/src/dapDebugServer.js",
      "js-debug/src/dapDebugServer.js"
    )
    if not server then
      return
    end
    if full_type then
      -- VS Code launch.json says "node" / "chrome"; js-debug only answers to the pwa-* names.
      config.type = full_type
    end
    cb({
      type = "server",
      host = "localhost",
      port = "${port}",
      executable = { command = "node", args = { server, "${port}" } },
    })
  end
  for _, name in ipairs({ "pwa-node", "pwa-chrome", "pwa-msedge" }) do
    dap.adapters[name] = function(cb, config)
      adapter(cb, config)
    end
  end
  for short, full in pairs({ node = "pwa-node", chrome = "pwa-chrome", msedge = "pwa-msedge" }) do
    dap.adapters[short] = function(cb, config)
      adapter(cb, config, full)
    end
  end
  local vscode = require("dap.ext.vscode")
  vscode.type_to_filetypes["node"] = JS_FT
  vscode.type_to_filetypes["pwa-node"] = JS_FT
end

local BASE = {
  sourceMaps = true,
  skipFiles = { "<node_internals>/**", "**/node_modules/**" },
  resolveSourceMapLocations = { "${workspaceFolder}/**", "!**/node_modules/**" },
}

function M.dap_configs(bufnr)
  local is_js = vim.tbl_contains(JS_FT, vim.bo[bufnr].filetype)
  local pkg_dir = vim.fs.root(bufnr, "package.json")
  if not is_js and not pkg_dir then
    return {}
  end
  local configs = {}
  if is_js then
    table.insert(
      configs,
      vim.tbl_extend("force", BASE, {
        type = "pwa-node",
        request = "launch",
        name = "Node: Launch current file",
        program = "${file}",
        cwd = pkg_dir or "${workspaceFolder}",
      })
    )
  end
  if pkg_dir then
    local f = io.open(vim.fs.joinpath(pkg_dir, "package.json"), "r")
    local ok, pkg = pcall(vim.json.decode, f and f:read("*a") or "")
    if f then
      f:close()
    end
    local scripts = ok and type(pkg) == "table" and type(pkg.scripts) == "table" and pkg.scripts
      or {}
    local names = vim.tbl_keys(scripts)
    table.sort(names)
    for _, script in ipairs(names) do
      table.insert(
        configs,
        vim.tbl_extend("force", BASE, {
          type = "pwa-node",
          request = "launch",
          name = "npm: " .. script,
          runtimeExecutable = "npm",
          runtimeArgs = { "run", script },
          cwd = pkg_dir,
          console = "integratedTerminal",
        })
      )
    end
  end
  table.insert(
    configs,
    vim.tbl_extend("force", BASE, {
      type = "pwa-node",
      request = "attach",
      name = "Node: Attach to process",
      processId = require("dap.utils").pick_process,
      cwd = pkg_dir or "${workspaceFolder}",
    })
  )
  return configs
end

function M.setup()
  require("dap").providers.configs["node"] = M.dap_configs
end

return M
