-- Re-pull diagnostics for every buffer roslyn is attached to. Roslyn computes
-- diagnostics while projects are still loading (e.g. "type not found" for a
-- type in a referenced project that hasn't loaded yet) and doesn't tell the
-- client when they go stale, so ask again whenever a (re)load finishes.
local refresh_timer
local function refresh_diagnostics(client_id)
  if refresh_timer then
    refresh_timer:stop()
  end
  refresh_timer = vim.defer_fn(function()
    refresh_timer = nil
    local client = vim.lsp.get_client_by_id(client_id)
    if not client then
      return
    end
    if vim.lsp.diagnostic._refresh then -- 0.12
      for bufnr in pairs(client.attached_buffers) do
        if vim.api.nvim_buf_is_loaded(bufnr) then
          pcall(vim.lsp.diagnostic._refresh, bufnr, client_id)
        end
      end
    else -- 0.13+: the refresh handler re-pulls every open buffer
      pcall(vim.lsp.diagnostic.on_refresh, nil, nil, { client_id = client_id })
    end
  end, 750)
end

return {
  "seblyng/roslyn.nvim",
  ---@module 'roslyn.config'
  ---@type RoslynNvimConfig
  lazy = false,
  opts = {
    filewatching = "roslyn",
  },
  config = function(_, opts)
    require("roslyn").setup(opts)

    local base = vim.lsp.config.roslyn or {}
    local base_root_dir = base.root_dir
    local base_log = vim.lsp.handlers["window/logMessage"]

    vim.lsp.config("roslyn", {
      -- Only real files. Diff/git plugins (codediff://, fugitive://, diffview://)
      -- open C# buffers under their own URI schemes, and roslyn crashes on
      -- those ("didOpen received ... which is already open", exit 134).
      root_dir = function(bufnr, on_dir)
        local name = vim.api.nvim_buf_get_name(bufnr)
        if vim.bo[bufnr].buftype ~= "" or name:match("^%a[%w+.-]*://") then
          return
        end
        if type(base_root_dir) == "function" then
          return base_root_dir(bufnr, on_dir)
        end
        on_dir(base_root_dir)
      end,
      handlers = {
        ["window/logMessage"] = function(err, result, ctx)
          if
            result
            and type(result.message) == "string"
            and result.message:find("Completed (re)load", 1, true)
          then
            refresh_diagnostics(ctx.client_id)
          end
          return base_log(err, result, ctx)
        end,
      },
      settings = {
        ["csharp|inlay_hints"] = {
          csharp_enable_inlay_hints_for_implicit_object_creation = true,
          csharp_enable_inlay_hints_for_implicit_variable_types = true,
        },
        ["csharp|code_lens"] = {
          dotnet_enable_references_code_lens = true,
        },
      },
    })
  end,
}
