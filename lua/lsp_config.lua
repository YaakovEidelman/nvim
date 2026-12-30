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
