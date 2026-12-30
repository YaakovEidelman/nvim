-- One "start debugging" menu for <leader>dc / F5, like VS Code's Run and Debug.
--
-- While a session is running it just continues. Otherwise it lists, in this order:
--   1. "Debug test at cursor" / "Debug tests in this file" when the buffer is a test file
--      (handed to neotest's dap strategy, so the test runs exactly as <leader>rt would run it),
--   2. every configuration nvim-dap knows: plugins (dap-go, dap-python, rustaceanvim...),
--      .vscode/launch.json, and the providers in utils/ (C#, C/C++, Node),
--   3. "Create .vscode/launch.json" while none exists.
-- With exactly one choice it starts that one without asking.
local M = {}

local function read_head(bufnr, n)
  return table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, n or 3000, false), "\n")
end

-- Cheap checks that match what the neotest adapters in plugins/neotest.lua will accept.
local TEST_FILE = {
  go = function(name)
    return name:match("_test%.go$")
  end,
  cs = function(_, text)
    return text:match("%[Fact")
      or text:match("%[Theory")
      or text:match("%[Test")
      or text:match("%[TestMethod")
      or text:match("%[TestCase")
  end,
  python = function(name, text)
    local base = vim.fs.basename(name)
    return base:match("^test_.*%.py$")
      or base:match("_test%.py$")
      or text:match("\ndef test_")
      or text:match("\n%s+def test_")
  end,
  rust = function(_, text)
    return text:match("#%[test%]") or text:match("#%[tokio::test") or text:match("#%[rstest")
  end,
  c = function(_, text)
    return text:match("\nTEST%(") or text:match("\nTEST_F%(") or text:match("\nTEST_CASE%(")
  end,
}
TEST_FILE.cpp = TEST_FILE.c
TEST_FILE.fsharp = TEST_FILE.cs
for _, ft in ipairs({ "typescript", "javascript", "typescriptreact", "javascriptreact" }) do
  TEST_FILE[ft] = function(name)
    return name:match("%.test%.[jt]sx?$")
      or name:match("%.spec%.[jt]sx?$")
      or name:match("/__tests__/")
  end
end

function M.is_test_file(bufnr)
  local check = TEST_FILE[vim.bo[bufnr].filetype]
  local name = vim.api.nvim_buf_get_name(bufnr)
  return check ~= nil and name ~= "" and check(name, "\n" .. read_head(bufnr)) ~= nil
end

-- rustaceanvim names its configurations after the cargo command ("Cargo: build --package x
-- --bin y ..."); turn those into what VS Code's CodeLLDB would show.
local function rust_label(name)
  local args = name:match("^Cargo: (.*)$")
  if not args then
    return name
  end
  local test_name = args:match("%-%- (%S+) %-%-exact")
  local module = args:match("%-%- (%S+) %-%-nocapture")
  local bin = args:match("%-%-bin (%S+)")
  local pkg = args:match("%-%-package (%S+)")
  if args:match("^test") then
    if test_name then
      return "Rust: Debug test " .. test_name
    elseif module then
      return "Rust: Debug tests in " .. module
    elseif args:match("%-%-all%-targets") then
      return "Rust: Debug all tests in " .. (pkg or "crate")
    end
    return "Rust: Debug tests (" .. (bin or pkg or "crate") .. ")"
  end
  if bin then
    return "Rust: Debug binary " .. bin
  end
  return "Rust: Debug " .. (pkg or "crate")
end

local function config_items(bufnr)
  local dap = require("dap")
  local items = {}
  -- launch.json first, as in VS Code; a later entry with the same name is a duplicate of it
  -- (e.g. dap-python's "Python: Current file" and the one :DapLaunchJson wrote).
  local keys = vim.tbl_keys(dap.providers.configs)
  table.sort(keys, function(a, b)
    if (a == "dap.launch.json") ~= (b == "dap.launch.json") then
      return a == "dap.launch.json"
    end
    return a < b
  end)
  local seen = {}
  for _, key in ipairs(keys) do
    local ok, configs = pcall(dap.providers.configs[key], bufnr)
    if not ok then
      vim.notify(("Debug configs from %s failed: %s"):format(key, configs), vim.log.levels.WARN)
    elseif type(configs) == "table" then
      for _, config in ipairs(configs) do
        local label = rust_label(config.name or "?")
        if seen[label] then
          goto continue
        end
        seen[label] = true
        table.insert(items, {
          label = label,
          run = function()
            dap.run(config)
          end,
        })
        ::continue::
      end
    end
  end
  return items
end

function M.items(bufnr)
  local items = {}
  if M.is_test_file(bufnr) then
    vim.list_extend(items, {
      {
        label = "🧪 Debug test at cursor",
        run = function()
          require("utils.test").run({ strategy = "dap" })
        end,
      },
      {
        label = "🧪 Debug tests in this file",
        run = function()
          require("utils.test").run({ vim.api.nvim_buf_get_name(bufnr), strategy = "dap" })
        end,
      },
    })
  end
  vim.list_extend(items, config_items(bufnr))
  if vim.bo[bufnr].filetype == "rust" and vim.fn.exists(":RustLsp") == 2 then
    -- Always available, also before rust-analyzer has indexed the crate (the entries above
    -- appear once it has): rustaceanvim's own picker of binaries, tests and examples.
    table.insert(items, {
      label = "Rust: Debuggables… (rust-analyzer)",
      run = function()
        vim.cmd.RustLsp("debuggables")
      end,
    })
  end
  local launch_json = require("utils.launch_json")
  if launch_json.can_create(bufnr) then
    table.insert(items, { label = "⚙ Create .vscode/launch.json", run = launch_json.create })
  end
  return items
end

function M.start()
  local dap = require("dap")
  if dap.session() then
    return dap.continue()
  end
  local items = M.items(vim.api.nvim_get_current_buf())
  if #items == 0 then
    vim.notify("Nothing to debug here: no configurations for this file type", vim.log.levels.INFO)
    return
  end
  if #items == 1 then
    return items[1].run()
  end
  vim.ui.select(items, {
    prompt = "Debug",
    format_item = function(item)
      return item.label
    end,
  }, function(choice)
    if choice then
      choice.run()
    end
  end)
end

return M
