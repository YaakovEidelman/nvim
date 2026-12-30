-- Overseer tasks for Python: run the current file / pytest without the debugger (Ctrl+F5).
-- Uses the project's .venv when there is one, like the debugger does.
-- Overseer finds it by path: every lua/overseer/template/**/*.lua on the runtimepath is loaded.
local function python_for(dir)
  local root = vim.fs.root(
    dir,
    { "pyproject.toml", "setup.py", "requirements.txt", ".venv", ".git" }
  ) or dir
  for _, rel in ipairs({ ".venv/bin/python", "venv/bin/python", ".venv/Scripts/python.exe" }) do
    local p = vim.fs.joinpath(root, rel)
    if vim.fn.executable(p) == 1 then
      return p, root
    end
  end
  return vim.fn.executable("python3") == 1 and "python3" or "python", root
end

---@type overseer.TemplateDefinition
return {
  name = "python: run current file",
  condition = { filetype = { "python" } },
  builder = function()
    local file = vim.fn.expand("%:p")
    local python, root = python_for(vim.fs.dirname(file))
    return { cmd = { python, file }, cwd = root, components = { "open_output", "default" } }
  end,
}
