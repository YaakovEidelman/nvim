local servers = require("lsp.servers")
local ok, blink = pcall(require, "blink.cmp")
vim.lsp.config("*", {
  capabilities = ok and blink.get_lsp_capabilities() or vim.lsp.protocol.make_client_capabilities(),
  on_attach = function(client, bufnr)
    if client:supports_method("textDocument/inlayHint") then
      vim.lsp.inlay_hint.enable(true, { bufnr = bufnr })
    end

    if client:supports_method("textDocument/documentHighlight") then
      local group = vim.api.nvim_create_augroup("lsp_document_highlight", { clear = false })
      vim.api.nvim_clear_autocmds({ group = group, buffer = bufnr })
      vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
        buffer = bufnr,
        group = group,
        callback = vim.lsp.buf.document_highlight,
      })
      vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
        buffer = bufnr,
        group = group,
        callback = vim.lsp.buf.clear_references,
      })
    end
  end,
})

for name, config in pairs(servers) do
  vim.lsp.config(name, config)
end

vim.lsp.enable(vim.tbl_keys(servers))

-- LSP to show error in code window
vim.diagnostic.config({
  underline = true,
  update_in_insert = true, -- show new errors while typing, like VS Code, not only on <Esc>
  severity_sort = true,
  virtual_lines = false,
  virtual_text = {
    prefix = "●",
  },
  float = {
    border = "rounded",
    max_width = 100,
    source = true,
  },
})

-- Squiggles. Many colorschemes define DiagnosticUnderline* as a plain underline with no color,
-- which draws it in the text's own color and makes errors easy to miss. Re-derive a colored
-- undercurl from each severity's color after every colorscheme change.
local function diagnostic_squiggles()
  for _, sev in ipairs({ "Error", "Warn", "Info", "Hint" }) do
    local base = vim.api.nvim_get_hl(0, { name = "Diagnostic" .. sev, link = false })
    vim.api.nvim_set_hl(0, "DiagnosticUnderline" .. sev, { undercurl = true, sp = base.fg })
  end
end
diagnostic_squiggles()
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("UserDiagnosticSquiggles", { clear = true }),
  callback = diagnostic_squiggles,
  desc = "Colored undercurl for diagnostics",
})

-- Rename (grn) saves what it changes. Neovim's default applies the edit to every affected file
-- and leaves each one open and unsaved. This writes every file the rename touched and closes
-- the buffers it had to open, so only the files you already had open stay open. A file that
-- already had unsaved edits of yours is left unsaved, so those edits aren't written by surprise.
vim.lsp.handlers["textDocument/rename"] = function(err, result, ctx)
  if err then
    vim.notify("Rename failed: " .. (err.message or tostring(err)), vim.log.levels.ERROR)
    return
  end
  if not result then
    vim.notify("Language server couldn't provide rename result", vim.log.levels.INFO)
    return
  end
  local client = assert(vim.lsp.get_client_by_id(ctx.client_id))
  local to_buf = (vim.uri and vim.uri.to_buf) or vim.uri_to_bufnr

  local uris = {}
  for uri in pairs(result.changes or {}) do
    uris[#uris + 1] = uri
  end
  for _, change in ipairs(result.documentChanges or {}) do
    if change.textDocument then
      uris[#uris + 1] = change.textDocument.uri
    elseif change.kind == "rename" then
      uris[#uris + 1] = change.newUri
    end
  end

  local before = {}
  for _, uri in ipairs(uris) do
    local b = to_buf(uri)
    before[uri] = { was_loaded = vim.api.nvim_buf_is_loaded(b), was_modified = vim.bo[b].modified }
  end

  vim.lsp.util.apply_workspace_edit(result, client.offset_encoding)

  local saved, skipped, seen = 0, {}, {}
  for _, uri in ipairs(uris) do
    local b = to_buf(uri)
    if not seen[b] and vim.api.nvim_buf_is_valid(b) then
      seen[b] = true
      local was = before[uri] or {}
      if was.was_modified then
        skipped[#skipped + 1] = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":~:.")
      elseif vim.bo[b].modified then
        local ok = pcall(vim.api.nvim_buf_call, b, function()
          vim.cmd("silent update")
        end)
        if ok then
          saved = saved + 1
          if not was.was_loaded and #vim.fn.win_findbuf(b) == 0 then
            pcall(vim.api.nvim_buf_delete, b, {})
          end
        else
          skipped[#skipped + 1] = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":~:.")
        end
      end
    end
  end

  local msg = ("Renamed: saved %d file%s"):format(saved, saved == 1 and "" or "s")
  if #skipped > 0 then
    msg = msg .. "; not saved (had unsaved edits): " .. table.concat(skipped, ", ")
  end
  vim.notify(msg, #skipped > 0 and vim.log.levels.WARN or vim.log.levels.INFO)
end

require("utils.signature").setup()

-- K: value popup while debugging, LSP hover otherwise (utils/debug_hover.lua). Set after
-- Neovim's own LspAttach default so the buffer-local K is ours.
vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("UserHoverKey", { clear = true }),
  callback = function(args)
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(args.buf) then
        vim.keymap.set({ "n", "x" }, "K", function()
          require("utils.debug_hover").hover()
        end, {
          buffer = args.buf,
          desc = "Hover: debug value while debugging, else LSP docs",
        })
      end
    end)
  end,
})
