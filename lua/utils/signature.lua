-- Parameter hints while typing a call, with every overload, like VS Code.
--
-- Opens on the server's trigger characters (usually "(" and ","), follows the cursor through
-- the argument list, and closes when you leave the call or insert mode. When a method has
-- overloads the title shows "2/3"; <M-n> / <M-p> step through them (in insert mode).
-- blink.cmp's own signature window only ever shows the active overload, so it stays off.
local M = {}

local state = { win = nil, help = nil, idx = 1, client = nil, user_picked = false }

local function close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win, state.help, state.user_picked = nil, nil, false
end

local function is_open()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

local function render()
  local help, client = state.help, state.client
  if not help or not client then
    return
  end
  local total = #help.signatures
  state.idx = ((state.idx - 1) % total) + 1
  local triggers =
    vim.tbl_get(client.server_capabilities, "signatureHelpProvider", "triggerCharacters")
  local view = vim.tbl_extend("force", help, { activeSignature = state.idx - 1 })
  local lines, hl =
    vim.lsp.util.convert_signature_help_to_markdown_lines(view, vim.bo.filetype, triggers)
  if not lines or #lines == 0 then
    return close()
  end
  local title = total > 1 and (" %d/%d  M-n/M-p: overloads "):format(state.idx, total) or nil
  local buf, win = vim.lsp.util.open_floating_preview(lines, "markdown", {
    focus_id = "user.signature",
    focusable = false,
    focus = false,
    border = "rounded",
    title = title,
    title_pos = title and "right" or nil,
    max_width = math.min(100, vim.o.columns - 4),
    max_height = 12,
    close_events = { "InsertLeave", "BufLeave" },
    anchor_bias = "above",
  })
  state.win = win
  if hl then
    local ns = vim.api.nvim_create_namespace("user.signature")
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.hl.range(buf, ns, "LspSignatureActiveParameter", { hl[1], hl[2] }, { hl[3], hl[4] })
  end
end

---@param bufnr integer
---@param trigger_kind integer 1 invoked, 2 trigger character, 3 content change
---@param char? string
local function request(bufnr, trigger_kind, char)
  local client = vim.lsp.get_clients({ bufnr = bufnr, method = "textDocument/signatureHelp" })[1]
  if not client then
    return
  end
  local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
  params.context = {
    triggerKind = trigger_kind,
    triggerCharacter = char,
    isRetrigger = is_open(),
    activeSignatureHelp = is_open()
        and state.help
        and vim.tbl_extend("force", state.help, { activeSignature = state.idx - 1 })
      or nil,
  }
  client:request("textDocument/signatureHelp", params, function(err, result)
    if err or vim.api.nvim_get_current_buf() ~= bufnr or vim.fn.mode():sub(1, 1) ~= "i" then
      return
    end
    if not result or not result.signatures or #result.signatures == 0 then
      return close()
    end
    -- Keep the overload the user stepped to while they type its arguments.
    local keep = state.user_picked and state.help and #state.help.signatures == #result.signatures
    state.help, state.client = result, client
    if not keep then
      state.idx = (result.activeSignature or 0) + 1
      state.user_picked = false
    end
    render()
  end, bufnr)
end

local function cycle(step)
  if not is_open() or not state.help then
    return false
  end
  state.idx = state.idx + step
  state.user_picked = true
  render()
  return true
end

local function attach(bufnr, client)
  local caps = client.server_capabilities.signatureHelpProvider or {}
  local triggers = {}
  for _, c in
    ipairs(
      vim.list_extend(vim.deepcopy(caps.triggerCharacters or {}), caps.retriggerCharacters or {})
    )
  do
    triggers[c] = true
  end
  if not next(triggers) then
    triggers = { ["("] = true, [","] = true }
  end
  local group = vim.api.nvim_create_augroup("user.signature." .. bufnr, { clear = true })
  vim.api.nvim_create_autocmd("TextChangedI", {
    group = group,
    buffer = bufnr,
    callback = function()
      local col = vim.api.nvim_win_get_cursor(0)[2]
      local char = vim.api.nvim_get_current_line():sub(col, col)
      if triggers[char] then
        request(bufnr, 2, char)
      elseif is_open() then
        request(bufnr, 3)
      end
    end,
  })
  vim.api.nvim_create_autocmd("InsertLeave", { group = group, buffer = bufnr, callback = close })
  for key, step in pairs({ ["<M-n>"] = 1, ["<M-p>"] = -1 }) do
    vim.keymap.set(
      "i",
      key,
      function()
        if not cycle(step) then
          request(bufnr, 1) -- not open yet: show it
        end
      end,
      { buffer = bufnr, desc = "Signature: " .. (step > 0 and "next" or "previous") .. " overload" }
    )
  end
end

function M.setup()
  vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("user.signature", { clear = true }),
    callback = function(args)
      local client = vim.lsp.get_client_by_id(args.data.client_id)
      if client and client:supports_method("textDocument/signatureHelp") then
        attach(args.buf, client)
      end
    end,
  })
end

return M
