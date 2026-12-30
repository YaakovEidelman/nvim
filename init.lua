if vim.fn.has("nvim-0.12") == 0 then
  local how = vim.fn.has("win32") == 1 and "winget install Neovim.Neovim"
    or vim.fn.has("mac") == 1 and "brew install neovim"
    or "download the release from https://github.com/neovim/neovim/releases/latest\n"
      .. "  (Ubuntu's apt neovim is too old: use the nvim-linux-x86_64.tar.gz or .appimage there)"
  vim.api.nvim_echo({
    {
      ("This config needs Neovim 0.12 or newer; this is %s.\n"):format(tostring(vim.version())),
      "ErrorMsg",
    },
    { "Install: " .. how .. "\n" },
  }, true, {})
  return
end

require("config.lazy")
require("options")
require("lsp_config")
require("keymaps")
require("autocmd")
require("utils.doctor").setup()
