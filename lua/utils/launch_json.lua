-- Write a VS Code-compatible .vscode/launch.json (and tasks.json for .NET builds) into the cwd,
-- which is where nvim-dap reads it from. Existing files are merged by name/label, never
-- overwritten; a file nvim cannot parse (e.g. it has comments) is left alone and opened instead.
--
-- Entry points: :DapLaunchJson [cs|go|python|node|c], <leader>dj, and the
-- "Create .vscode/launch.json" item the debug menu (utils/debug_menu.lua) shows while none exists.
local M = {}

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "launch.json" })
end

local function rel(path, root)
  local r = vim.fs.relpath(root, path)
  if r == "." then
    return "${workspaceFolder}"
  end
  return r and ("${workspaceFolder}/" .. r) or path
end

local function dotnet_content(root)
  local dotnet = require("utils.dotnet")
  local configs, tasks = {}, {}
  for _, path in ipairs(dotnet.find_projects(root)) do
    local project = dotnet.inspect(path)
    if project.runnable then
      local out = vim
        .system({
          "dotnet",
          "msbuild",
          path,
          "-p:Configuration=Debug",
          "-getProperty:TargetPath",
          "-getProperty:TargetFrameworks",
        }, { text = true, cwd = project.dir })
        :wait()
      local ok, decoded = pcall(vim.json.decode, out.stdout or "")
      local props = ok and type(decoded) == "table" and decoded.Properties or {}
      local target = props.TargetPath or ""
      if target == "" and (props.TargetFrameworks or "") ~= "" then
        -- Multi-targeted: point at the first framework, like VS Code's generator does.
        local tfm = vim.split(props.TargetFrameworks, ";", { trimempty = true })[1]
        target = vim.fs.joinpath(project.dir, "bin", "Debug", tfm, project.name .. ".dll")
      end
      local label = "build: " .. project.name
      table.insert(tasks, {
        label = label,
        type = "process",
        command = "dotnet",
        args = {
          "build",
          rel(path, root),
          "/property:GenerateFullPaths=true",
          "/consoleloggerparameters:NoSummary",
        },
        problemMatcher = "$msCompile",
      })
      local profiles = dotnet.launch_profiles(project)
      if #profiles == 0 then
        profiles = { { name = nil, profile = nil } }
      end
      for _, p in ipairs(profiles) do
        local env, args, cwd = dotnet.profile_settings(project, p.profile)
        table.insert(configs, {
          name = p.name and ("C#: %s (%s)"):format(project.name, p.name) or ("C#: " .. project.name),
          type = "coreclr",
          request = "launch",
          preLaunchTask = label,
          program = rel(target, root),
          args = args,
          cwd = rel(cwd, root),
          env = next(env) and env or vim.empty_dict(),
          stopAtEntry = false,
        })
      end
    end
  end
  table.insert(configs, {
    name = "C#: Attach to process",
    type = "coreclr",
    request = "attach",
    processId = "${command:pickProcess}",
  })
  return configs, tasks
end

local function go_content(root)
  local configs = {}
  -- One entry per main package, so `cmd/foo` style repos get a launcher each.
  for name, type in
    vim.fs.dir(root, {
      depth = 5,
      skip = function(dir)
        local base = vim.fs.basename(dir)
        return base ~= "vendor" and base ~= "node_modules" and not base:match("^%.")
      end,
    })
  do
    if type == "file" and name:match("%.go$") and not name:match("_test%.go$") then
      local path = vim.fs.joinpath(root, name)
      local f = io.open(path, "r")
      local head = f and f:read(4096) or ""
      if f then
        f:close()
      end
      if head:match("\npackage main%s") or head:match("^package main%s") then
        local dir = vim.fs.dirname(path)
        local label = dir == root and "Go: Launch" or ("Go: Launch " .. vim.fs.relpath(root, dir))
        if not vim.iter(configs):any(function(c)
          return c.name == label
        end) then
          table.insert(configs, {
            name = label,
            type = "go",
            request = "launch",
            mode = "debug",
            program = rel(dir, root),
          })
        end
      end
    end
  end
  table.sort(configs, function(a, b)
    return a.name < b.name
  end)
  vim.list_extend(configs, {
    {
      name = "Go: Launch current package",
      type = "go",
      request = "launch",
      mode = "debug",
      program = "${fileDirname}",
    },
    {
      name = "Go: Debug tests in current package",
      type = "go",
      request = "launch",
      mode = "test",
      program = "${fileDirname}",
    },
    {
      name = "Go: Attach to process",
      type = "go",
      request = "attach",
      mode = "local",
      processId = "${command:pickProcess}",
    },
  })
  return configs
end

-- vim.json.encode does not keep key order; write keys in the order VS Code's templates use.
local KEY_ORDER = {
  "version",
  "configurations",
  "tasks",
  "name",
  "label",
  "type",
  "request",
  "mode",
  "preLaunchTask",
  "command",
  "program",
  "module",
  "runtimeExecutable",
  "runtimeArgs",
  "args",
  "options",
  "cwd",
  "env",
  "console",
  "stopAtEntry",
  "processId",
  "pid",
  "connect",
  "skipFiles",
  "problemMatcher",
  "group",
}
local RANK = {}
for i, k in ipairs(KEY_ORDER) do
  RANK[k] = i
end

local function encode(v, indent)
  indent = indent or ""
  if type(v) ~= "table" or next(v) == nil then
    return vim.json.encode(v) -- scalars, and empties ([] vs {} is tracked by vim.json)
  end
  local inner = indent .. "  "
  local parts = {}
  if vim.islist(v) then
    for _, item in ipairs(v) do
      table.insert(parts, inner .. encode(item, inner))
    end
    return "[\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "]"
  end
  local keys = vim.tbl_keys(v)
  table.sort(keys, function(a, b)
    local ra, rb = RANK[a] or math.huge, RANK[b] or math.huge
    if ra ~= rb then
      return ra < rb
    end
    return tostring(a) < tostring(b)
  end)
  for _, k in ipairs(keys) do
    table.insert(parts, inner .. vim.json.encode(tostring(k)) .. ": " .. encode(v[k], inner))
  end
  return "{\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "}"
end

--- Merge `items` into the JSON file at `path` under `key`, matching on `id`.
---@return boolean ok
local function merge_file(path, key, items, id, header)
  local data = header
  if vim.uv.fs_stat(path) then
    local f = assert(io.open(path, "r"))
    local text = f:read("*a")
    f:close()
    local ok, decoded = pcall(vim.json.decode, text)
    if not ok or type(decoded) ~= "table" then
      notify(
        vim.fs.basename(path) .. " has comments or is not plain JSON, so it was not changed. Opening it.",
        vim.log.levels.WARN
      )
      vim.cmd.edit(vim.fn.fnameescape(path))
      return false
    end
    data = decoded
  end
  data[key] = data[key] or {}
  local have = {}
  for _, item in ipairs(data[key]) do
    have[item[id]] = true
  end
  local added = 0
  for _, item in ipairs(items) do
    if not have[item[id]] then
      table.insert(data[key], item)
      added = added + 1
    end
  end
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "w"))
  f:write(encode(data) .. "\n")
  f:close()
  return true, added
end

local function python_content()
  return {
    {
      name = "Python: Current file",
      type = "debugpy",
      request = "launch",
      program = "${file}",
      console = "integratedTerminal",
    },
    {
      name = "Python: Attach (localhost:5678)",
      type = "debugpy",
      request = "attach",
      connect = { host = "localhost", port = 5678 },
    },
  }
end

local function node_content(root)
  local configs = {
    {
      name = "Node: Current file",
      type = "node",
      request = "launch",
      program = "${file}",
      skipFiles = { "<node_internals>/**" },
    },
  }
  local f = io.open(vim.fs.joinpath(root, "package.json"), "r")
  local ok, pkg = pcall(vim.json.decode, f and f:read("*a") or "")
  if f then
    f:close()
  end
  local scripts = ok and type(pkg) == "table" and type(pkg.scripts) == "table" and vim.tbl_keys(pkg.scripts) or {}
  table.sort(scripts)
  for _, script in ipairs(scripts) do
    table.insert(configs, {
      name = "npm: " .. script,
      type = "node",
      request = "launch",
      runtimeExecutable = "npm",
      runtimeArgs = { "run", script },
      cwd = "${workspaceFolder}",
      skipFiles = { "<node_internals>/**" },
    })
  end
  table.insert(configs, {
    name = "Node: Attach to process",
    type = "node",
    request = "attach",
    processId = "${command:pickProcess}",
  })
  return configs
end

-- Mirrors VS Code's "C/C++: build and debug active file"; the cppbuild task type is handled by
-- lua/overseer/vscode/provider/cppbuild.lua. "lldb" is CodeLLDB's type name in VS Code and an
-- alias of the codelldb adapter here.
local function c_content()
  local is_windows = vim.fn.has("win32") == 1
  local exe = is_windows and ".exe" or ""
  local cc = "cc"
  for _, c in ipairs({ "cc", "gcc", "clang" }) do
    if vim.fn.executable(c) == 1 then
      cc = c
      break
    end
  end
  local configs = {
    {
      name = "C/C++: Build and debug active file",
      type = "lldb",
      request = "launch",
      preLaunchTask = "C/C++: build active file",
      program = "${fileDirname}/${fileBasenameNoExtension}" .. exe,
      args = {},
      cwd = "${fileDirname}",
    },
    {
      name = "C/C++: Attach to process",
      type = "lldb",
      request = "attach",
      pid = "${command:pickProcess}",
    },
  }
  local tasks = {
    {
      label = "C/C++: build active file",
      type = "cppbuild",
      command = cc,
      args = { "-g", "-O0", "-Wall", "${file}", "-o", "${fileDirname}/${fileBasenameNoExtension}" .. exe },
      options = { cwd = "${fileDirname}" },
      problemMatcher = { "$gcc" },
      group = { kind = "build", isDefault = true },
    },
  }
  return configs, tasks
end

local GENERATORS = {
  cs = function(root)
    notify("Reading .NET projects…")
    return dotnet_content(root)
  end,
  go = go_content,
  python = python_content,
  node = node_content,
  c = c_content,
}

local JS_FT = { javascript = true, typescript = true, javascriptreact = true, typescriptreact = true }

--- Languages this workspace has, for the current buffer first.
local function detect(bufnr, root)
  local ft = vim.bo[bufnr].filetype
  local has = function(name)
    return vim.uv.fs_stat(vim.fs.joinpath(root, name)) ~= nil
  end
  local langs, seen = {}, {}
  local function add(lang, yes)
    if yes and not seen[lang] then
      seen[lang] = true
      table.insert(langs, lang)
    end
  end
  add("go", ft == "go")
  add("cs", ft == "cs" or ft == "razor")
  add("python", ft == "python")
  add("node", JS_FT[ft])
  add("c", ft == "c" or ft == "cpp")
  add("go", has("go.mod"))
  add("cs", require("utils.dotnet").in_dotnet_workspace(bufnr))
  add("python", has("pyproject.toml") or has("requirements.txt") or has("setup.py"))
  add("node", has("package.json"))
  add("c", has("CMakeLists.txt") or has("Makefile"))
  return langs
end

---@param lang? "cs"|"go"|"python"|"node"|"c" default: from the current buffer / workspace
function M.create(lang)
  local bufnr = vim.api.nvim_get_current_buf()
  local root = vim.fn.getcwd()
  if not lang then
    local langs = detect(bufnr, root)
    if #langs == 0 then
      notify("No Go, .NET, Python, Node or C/C++ project found in " .. root, vim.log.levels.WARN)
      return
    end
    if #langs > 1 then
      vim.ui.select(langs, { prompt = "launch.json for which language?" }, function(choice)
        if choice then
          M.create(choice)
        end
      end)
      return
    end
    lang = langs[1]
  end

  local launch_path = vim.fs.joinpath(root, ".vscode", "launch.json")
  local configs, tasks = GENERATORS[lang](root)

  local ok, added = merge_file(launch_path, "configurations", configs, "name", { version = "0.2.0" })
  if not ok then
    return
  end
  if tasks and #tasks > 0 then
    merge_file(vim.fs.joinpath(root, ".vscode", "tasks.json"), "tasks", tasks, "label", { version = "2.0.0" })
  end
  notify(("Wrote %s (%d new configurations)"):format(vim.fs.relpath(root, launch_path), added))
  vim.cmd.edit(vim.fn.fnameescape(launch_path))
end

--- For the debug menu: offer "Create .vscode/launch.json" while there is none.
function M.can_create(bufnr)
  if vim.uv.fs_stat(vim.fs.joinpath(vim.fn.getcwd(), ".vscode", "launch.json")) then
    return false
  end
  return #detect(bufnr, vim.fn.getcwd()) > 0
end

function M.setup()
  vim.api.nvim_create_user_command("DapLaunchJson", function(o)
    M.create(o.args ~= "" and o.args or nil)
  end, {
    nargs = "?",
    complete = function()
      return vim.tbl_keys(GENERATORS)
    end,
    desc = "Create or extend .vscode/launch.json for this workspace",
  })
end

return M
