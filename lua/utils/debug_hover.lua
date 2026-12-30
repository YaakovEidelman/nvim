-- See values while debugging without opening the side panel, like VS Code:
--   * K on a variable (or a visual selection) shows its value in a popup you can expand;
--     outside a debug session K is the usual LSP hover.
--   * Resting the mouse on a variable shows its value next to the pointer.
-- Inline values at the end of each line come from nvim-dap-virtual-text (plugins/dap.lua).
local M = {}

local mouse = { timer = nil, win = nil, expr = nil }

local function close_mouse_float()
  if mouse.win and vim.api.nvim_win_is_valid(mouse.win) then
    vim.api.nvim_win_close(mouse.win, true)
  end
  mouse.win, mouse.expr = nil, nil
end

--- The expression under a buffer position: identifier with its member path (a.b.c, a->b).
local function expression_at(bufnr, row, col)
  local line = vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1]
  if not line or col < 1 or col > #line then
    return nil
  end
  local is_word = function(c)
    return c:match("[%w_]") ~= nil
  end
  if not is_word(line:sub(col, col)) then
    return nil
  end
  local s, e = col, col
  while e < #line and is_word(line:sub(e + 1, e + 1)) do
    e = e + 1
  end
  while s > 1 do
    local c = line:sub(s - 1, s - 1)
    if is_word(c) then
      s = s - 1
    elseif c == "." and s > 2 and is_word(line:sub(s - 2, s - 2)) then
      s = s - 1
    elseif c == ">" and line:sub(s - 2, s - 2) == "-" and s > 3 then
      s = s - 2
    else
      break
    end
  end
  return line:sub(s, e)
end

local function show_mouse_value()
  local session = require("dap").session()
  if not session or not session.current_frame then
    return
  end
  local pos = vim.fn.getmousepos()
  if pos.winid == 0 or pos.line == 0 or not vim.api.nvim_win_is_valid(pos.winid) then
    return close_mouse_float()
  end
  local bufnr = vim.api.nvim_win_get_buf(pos.winid)
  local expr = expression_at(bufnr, pos.line, pos.column)
  if not expr then
    return close_mouse_float()
  end
  if expr == mouse.expr and mouse.win and vim.api.nvim_win_is_valid(mouse.win) then
    return
  end
  -- A plain name that is a local in the stopped frame: use its value directly. Evaluating can
  -- pick the wrong thing (LLDB reads Rust's `sum` as the std module of the same name).
  local local_var
  if expr:match("^[%w_]+$") then
    for _, scope in ipairs(session.current_frame.scopes or {}) do
      for _, var in ipairs(scope.variables or {}) do
        if var.name == expr then
          local_var = local_var or var
        end
      end
    end
  end
  local function respond(err, resp)
    vim.schedule(function()
      close_mouse_float()
      if err or not resp or resp.result == nil then
        return
      end
      local text = expr .. " = " .. resp.result
      if resp.type and resp.type ~= "" then
        text = text .. "  (" .. resp.type .. ")"
      end
      local lines = vim.split(text, "\n")
      local width = 0
      for _, l in ipairs(lines) do
        width = math.max(width, vim.fn.strdisplaywidth(l))
      end
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      mouse.win = vim.api.nvim_open_win(buf, false, {
        relative = "mouse",
        row = 1,
        col = 0,
        width = math.min(width, 100),
        height = math.min(#lines, 15),
        style = "minimal",
        border = "rounded",
        focusable = false,
        noautocmd = true,
      })
      mouse.expr = expr
    end)
  end
  if local_var then
    return respond(nil, { result = local_var.value, type = local_var.type })
  end
  session:evaluate(
    { expression = expr, context = "hover", frameId = session.current_frame.id },
    respond
  )
end

local function on_mouse_move()
  if mouse.timer then
    mouse.timer:stop()
  else
    mouse.timer = vim.uv.new_timer()
  end
  mouse.timer:start(350, 0, vim.schedule_wrap(show_mouse_value))
  return "<MouseMove>"
end

local saved_mousemoveevent

local function session_started()
  if saved_mousemoveevent == nil then
    saved_mousemoveevent = vim.o.mousemoveevent
  end
  vim.o.mousemoveevent = true
  vim.keymap.set(
    { "n", "v" },
    "<MouseMove>",
    on_mouse_move,
    { expr = true, desc = "Debug: value under mouse" }
  )
end

local function session_ended()
  if next(require("dap").sessions()) ~= nil then
    return -- another session is still running
  end
  close_mouse_float()
  pcall(vim.keymap.del, { "n", "v" }, "<MouseMove>")
  if saved_mousemoveevent ~= nil then
    vim.o.mousemoveevent = saved_mousemoveevent
    saved_mousemoveevent = nil
  end
end

--- K: value popup while debugging, LSP hover otherwise.
function M.hover()
  if require("dap").session() then
    require("dapui").eval(nil, { enter = false })
  else
    vim.lsp.buf.hover()
  end
end

function M.setup()
  local dap = require("dap")
  dap.listeners.after.event_initialized["user.debug_hover"] = session_started
  dap.listeners.after.event_continued["user.debug_hover"] = close_mouse_float
  dap.listeners.after.event_terminated["user.debug_hover"] = function()
    vim.schedule(session_ended)
  end
  dap.listeners.after.event_exited["user.debug_hover"] = function()
    vim.schedule(session_ended)
  end
end

return M
