return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      local ts = require("nvim-treesitter")

      local function install(lang, buf)
        ts.install(lang):await(function(err)
          if err then
            vim.schedule(function()
              vim.notify(
                ("treesitter: failed to install parser for %q: %s"):format(lang, err),
                vim.log.levels.ERROR
              )
            end)
            return
          end
          vim.schedule(function()
            if vim.api.nvim_buf_is_valid(buf) and vim.tbl_contains(ts.get_installed(), lang) then
              vim.treesitter.start(buf, lang)
            end
          end)
        end)
      end

      -- Parsers are built with the tree-sitter CLI, which Mason installs on first start
      -- (lua/plugins/mason.lua). If a file is opened before that finishes, wait for it.
      local waiting = {}
      local function when_cli_ready(fn)
        if vim.fn.executable("tree-sitter") == 1 then
          return fn()
        end
        table.insert(waiting, fn)
        if #waiting > 1 then
          return
        end
        local tries = 0
        local timer = assert(vim.uv.new_timer())
        timer:start(
          1000,
          1000,
          vim.schedule_wrap(function()
            tries = tries + 1
            if vim.fn.executable("tree-sitter") == 1 or tries >= 300 then
              timer:stop()
              timer:close()
              local fns = waiting
              waiting = {}
              for _, f in ipairs(fns) do
                f()
              end
            end
          end)
        )
      end

      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("treesitter-start", { clear = true }),
        callback = function(args)
          local buf = args.buf
          local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
          if not lang then
            return
          end

          if vim.tbl_contains(ts.get_installed(), lang) then
            vim.treesitter.start(buf, lang)
          elseif vim.tbl_contains(ts.get_available(), lang) then
            when_cli_ready(function()
              install(lang, buf)
            end)
          end
        end,
      })
    end,
  },
}
