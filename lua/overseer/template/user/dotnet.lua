-- Overseer tasks for .NET: run without debugging (VS Code's Ctrl+F5), watch, build, test.
-- Overseer finds it by path: every lua/overseer/template/**/*.lua on the runtimepath is loaded
-- (its `template_dirs` option is not usable: get_providers only matches overseer/template/).
local MSBUILD_EFM = "%f(%l\\,%c): %trror %m,%f(%l\\,%c): %tarning %m,%-G%.%#"

local function build_components()
  return {
    { "on_output_quickfix", errorformat = MSBUILD_EFM, open_on_exit = "failure", items_only = true },
    "default",
  }
end

---@type overseer.TemplateFileProvider
return {
  cache_key = function(opts)
    return require("utils.dotnet").root(0) .. "|" .. opts.dir
  end,
  generator = function(_, cb)
    if vim.fn.executable("dotnet") == 0 then
      return 'Command "dotnet" not found'
    end
    local dotnet = require("utils.dotnet")
    if not dotnet.in_dotnet_workspace(0) then
      return "Not a .NET workspace"
    end
    local root = dotnet.root(0)
    local ret = {}
    local function add(name, cmd, cwd, components)
      table.insert(ret, {
        name = name,
        builder = function()
          return { cmd = cmd, cwd = cwd, components = components or { "open_output", "default" } }
        end,
      })
    end
    local sln = vim.fs.find(function(n)
      return n:match("%.slnx?$") ~= nil
    end, { path = root, limit = 1 })[1]
    local target = sln or root
    add("dotnet build", { "dotnet", "build", target, "-p:GenerateFullPaths=true", "-clp:NoSummary" }, root, build_components())
    add("dotnet test", { "dotnet", "test", target }, root)
    add("dotnet clean", { "dotnet", "clean", target }, root)
    for _, path in ipairs(dotnet.find_projects(root)) do
      local p = dotnet.inspect(path)
      if p.runnable then
        add("dotnet run " .. p.name, { "dotnet", "run", "--project", path }, p.dir)
        add("dotnet watch " .. p.name, { "dotnet", "watch", "--project", path }, p.dir)
      end
    end
    cb(ret)
  end,
}
