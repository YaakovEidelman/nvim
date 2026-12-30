-- Overseer tasks for Go: run without debugging (VS Code's Ctrl+F5), build, test, vet, tidy.
-- Overseer finds it by path: every lua/overseer/template/**/*.lua on the runtimepath is loaded
-- (its `template_dirs` option is not usable: get_providers only matches overseer/template/).
local function go_mod(dir)
  return vim.fs.find("go.mod", { upward = true, type = "file", path = dir })[1]
end

---@type overseer.TemplateFileProvider
return {
  cache_key = function(opts)
    return go_mod(opts.dir)
  end,
  generator = function(opts, cb)
    if vim.fn.executable("go") == 0 then
      return 'Command "go" not found'
    end
    local mod = go_mod(opts.dir)
    if not mod then
      return "No go.mod found"
    end
    local root = vim.fs.dirname(mod)
    local efm = { { "on_output_quickfix", open_on_exit = "failure", items_only = true }, "default" }
    local ret = {}
    local function add(name, cmd, cwd, components)
      table.insert(ret, {
        name = name,
        builder = function()
          return { cmd = cmd, cwd = cwd, components = components or { "open_output", "default" } }
        end,
      })
    end
    add("go run .", { "go", "run", "." }, root)
    add("go run (current package)", { "go", "run", "." }, vim.fn.expand("%:p:h"))
    add("go build ./...", { "go", "build", "./..." }, root, efm)
    add("go test ./...", { "go", "test", "./..." }, root)
    add("go vet ./...", { "go", "vet", "./..." }, root, efm)
    add("go mod tidy", { "go", "mod", "tidy" }, root)
    cb(ret)
  end,
}
