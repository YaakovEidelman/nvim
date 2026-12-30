-- VS Code-style "press run and it just works" for .NET, without a .vscode/launch.json.
--
-- Registers an nvim-dap configuration provider that lists every runnable project under the
-- solution (or cwd), one entry per launchSettings.json profile. Picking one builds the project
-- (errors go to the quickfix list), asks msbuild where the .dll landed, and starts netcoredbg.
-- If a project targets several frameworks you are asked which one.
--
-- nvim-dap resolves a configuration with a __call metamethod inside a coroutine, right before it
-- launches, so the slow parts (msbuild, building) happen there and never block the picker.
local M = {}

local SKIP_DIRS = { bin = true, obj = true, [".git"] = true, node_modules = true, [".vs"] = true }

---@param bufnr integer
---@return string root directory to search for projects
function M.root(bufnr)
  return vim.fs.root(bufnr, function(name)
    return name:match("%.slnx?$") ~= nil
  end) or vim.fs.root(bufnr, function(name)
    return name:match("%.csproj$") ~= nil
  end) or vim.fn.getcwd()
end

---@param root string
---@return string[] absolute paths of every .csproj under root
function M.find_projects(root)
  local found = {}
  for name, type in
    vim.fs.dir(root, {
      depth = 6,
      skip = function(dir)
        return not SKIP_DIRS[vim.fs.basename(dir)]
      end,
    })
  do
    if type == "file" and name:match("%.csproj$") then
      table.insert(found, vim.fs.joinpath(root, name))
    end
  end
  table.sort(found)
  return found
end

local function read(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local s = f:read("*a")
  f:close()
  -- .NET templates write launchSettings.json with a UTF-8 BOM, which vim.json rejects.
  return (s:gsub("^\239\187\191", ""))
end

---@class DotnetProject
---@field path string .csproj path
---@field dir string
---@field name string
---@field web boolean ASP.NET / Blazor style SDK
---@field runnable boolean
---@field test boolean

---@param path string
---@return DotnetProject
function M.inspect(path)
  local text = read(path) or ""
  local sdk = text:match('<Project[^>]-Sdk="([^"]+)"') or ""
  local output = (text:match("<OutputType>%s*(%w+)%s*</OutputType>") or ""):lower()
  local test = text:match("Microsoft%.NET%.Test%.Sdk") ~= nil
    or text:match("<IsTestProject>%s*true") ~= nil
    or sdk:match("MSTest%.Sdk") ~= nil
  local web = sdk:match("%.Web") ~= nil or sdk:match("BlazorWebAssembly") ~= nil
  local runnable = not test
    and (output == "exe" or output == "winexe" or web or sdk:match("%.Worker") ~= nil)
  return {
    path = path,
    dir = vim.fs.dirname(path),
    name = vim.fn.fnamemodify(path, ":t:r"),
    web = web,
    runnable = runnable,
    test = test,
  }
end

--- launchSettings.json profiles that run the project itself (commandName "Project").
---@param project DotnetProject
---@return table<string, table>[] list of { name, profile }
function M.launch_profiles(project)
  local text = read(vim.fs.joinpath(project.dir, "Properties", "launchSettings.json"))
  if not text then
    return {}
  end
  local ok, decoded = pcall(vim.json.decode, text, { luanil = { object = true, array = true } })
  if not ok or type(decoded) ~= "table" or type(decoded.profiles) ~= "table" then
    return {}
  end
  local out = {}
  for name, profile in pairs(decoded.profiles) do
    if type(profile) == "table" and (profile.commandName or "Project") == "Project" then
      table.insert(out, { name = name, profile = profile })
    end
  end
  table.sort(out, function(a, b)
    return a.name < b.name
  end)
  return out
end

--- Split a command line the way a shell would, enough for launchSettings commandLineArgs.
local function split_args(s)
  local args, cur, quote = {}, nil, nil
  for ch in s:gmatch(".") do
    if quote then
      if ch == quote then
        quote = nil
      else
        cur = (cur or "") .. ch
      end
    elseif ch == '"' or ch == "'" then
      quote = ch
      cur = cur or ""
    elseif ch:match("%s") then
      if cur then
        table.insert(args, cur)
        cur = nil
      end
    else
      cur = (cur or "") .. ch
    end
  end
  if cur then
    table.insert(args, cur)
  end
  return args
end

-- Coroutine helpers: only valid inside the coroutine nvim-dap resolves configurations in.

local function system(cmd, opts)
  local co = coroutine.running()
  vim.system(cmd, vim.tbl_extend("force", { text = true }, opts or {}), function(out)
    vim.schedule(function()
      coroutine.resume(co, out)
    end)
  end)
  return coroutine.yield()
end

local function select(items, opts)
  local co = coroutine.running()
  vim.ui.select(items, opts, function(choice)
    vim.schedule(function()
      coroutine.resume(co, choice)
    end)
  end)
  return coroutine.yield()
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "dotnet" })
end

--- Ask msbuild for project properties. Works before a build: it only evaluates the project.
---@return table<string, string>|nil
local function get_properties(project, props, extra)
  local cmd = { "dotnet", "msbuild", project.path, "-p:Configuration=Debug" }
  vim.list_extend(cmd, extra or {})
  for _, p in ipairs(props) do
    table.insert(cmd, "-getProperty:" .. p)
  end
  local out = system(cmd, { cwd = project.dir })
  if out.code ~= 0 then
    notify(
      "msbuild could not read " .. project.name .. ":\n" .. (out.stdout or "") .. (out.stderr or ""),
      vim.log.levels.ERROR
    )
    return nil
  end
  -- msbuild prints a bare value for one -getProperty, and JSON only for several.
  if #props == 1 then
    return { [props[1]] = vim.trim(out.stdout or "") }
  end
  local ok, decoded = pcall(vim.json.decode, out.stdout)
  if not ok or type(decoded) ~= "table" or type(decoded.Properties) ~= "table" then
    notify("Unexpected msbuild output for " .. project.name, vim.log.levels.ERROR)
    return nil
  end
  return decoded.Properties
end

--- Build the project; on failure fill the quickfix list with the compiler errors and open it.
---@return boolean ok
function M.build(project, extra)
  notify("Building " .. project.name .. "…")
  local cmd = {
    "dotnet",
    "build",
    project.path,
    "-c",
    "Debug",
    "-nologo",
    "-v",
    "q",
    "-clp:NoSummary",
    "-p:GenerateFullPaths=true",
  }
  vim.list_extend(cmd, extra or {})
  local out = system(cmd, { cwd = project.dir })
  local lines = vim.split((out.stdout or "") .. (out.stderr or ""), "\n", { trimempty = true })
  vim.fn.setqflist({}, " ", {
    title = "dotnet build " .. project.name,
    lines = lines,
    efm = "%f(%l\\,%c): %trror %m,%f(%l\\,%c): %tarning %m,%-G%.%#",
  })
  if out.code ~= 0 then
    notify("Build failed: " .. project.name .. " (see quickfix)", vim.log.levels.ERROR)
    vim.cmd("botright copen")
    return false
  end
  return true
end

--- Resolve everything needed to start debugging: target framework, build, output path.
--- Returns the extra msbuild args (framework) and the built .dll, or nil if cancelled/failed.
---@return string[]|nil extra, string|nil program
function M.prepare(project)
  local props = get_properties(project, { "TargetFramework", "TargetFrameworks" })
  if not props then
    return nil
  end
  local extra = {}
  if (props.TargetFramework or "") == "" and (props.TargetFrameworks or "") ~= "" then
    local tfms = vim.split(props.TargetFrameworks, ";", { trimempty = true })
    local tfm = #tfms == 1 and tfms[1]
      or select(tfms, { prompt = project.name .. " targets several frameworks, run which?" })
    if not tfm then
      return nil
    end
    extra = { "-f", tfm }
  end
  if not M.build(project, extra) then
    return nil
  end
  local msbuild_extra = extra[2] and { "-p:TargetFramework=" .. extra[2] } or {}
  local out = get_properties(project, { "TargetPath" }, msbuild_extra)
  local program = out and out.TargetPath or ""
  if program == "" or vim.fn.filereadable(program) == 0 then
    notify(
      "Built " .. project.name .. " but could not find its output (" .. program .. ")",
      vim.log.levels.ERROR
    )
    return nil
  end
  return extra, program
end

--- The environment, args and cwd a launchSettings profile asks for (and sensible web defaults).
function M.profile_settings(project, profile)
  local env = {}
  local args = {}
  local cwd = project.dir
  if profile then
    for k, v in pairs(profile.environmentVariables or {}) do
      env[k] = tostring(v)
    end
    if profile.applicationUrl and not env.ASPNETCORE_URLS then
      env.ASPNETCORE_URLS = profile.applicationUrl
    end
    if type(profile.commandLineArgs) == "string" then
      args = split_args(profile.commandLineArgs)
    end
    if type(profile.workingDirectory) == "string" and profile.workingDirectory ~= "" then
      cwd = profile.workingDirectory:gsub("%$%(ProjectDir%)", project.dir .. "/")
    end
  end
  if project.web then
    env.ASPNETCORE_ENVIRONMENT = env.ASPNETCORE_ENVIRONMENT or "Development"
  end
  return env, args, cwd
end

local function make_config(project, profile_name, profile)
  local name = profile_name and ("C#: %s (%s)"):format(project.name, profile_name)
    or ("C#: %s"):format(project.name)
  return setmetatable({ type = "coreclr", request = "launch", name = name }, {
    __call = function(config)
      local dap = require("dap")
      local _, program = M.prepare(project)
      if not program then
        return vim.tbl_extend("force", config, { program = dap.ABORT })
      end
      local env, args, cwd = M.profile_settings(project, profile)
      if profile and profile.launchBrowser and project.web and env.ASPNETCORE_URLS then
        local url = vim.split(env.ASPNETCORE_URLS, ";")[1] .. "/" .. (profile.launchUrl or "")
        notify("App URL: " .. url)
      end
      return vim.tbl_extend("force", config, {
        program = program,
        args = args,
        cwd = cwd,
        env = env,
        stopAtEntry = false,
        justMyCode = true,
      })
    end,
  })
end

--- True when the buffer belongs to a .NET workspace.
function M.in_dotnet_workspace(bufnr)
  if vim.tbl_contains({ "cs", "razor", "fsharp" }, vim.bo[bufnr].filetype) then
    return true
  end
  return vim.fs.root(bufnr, function(name)
    return name:match("%.slnx?$") ~= nil or name:match("%.csproj$") ~= nil
  end) ~= nil
end

--- nvim-dap provider: runnable projects × launch profiles, plus attach.
function M.dap_configs(bufnr)
  if not M.in_dotnet_workspace(bufnr) then
    return {}
  end
  -- Once launch.json has an entry of the same name, show only that one (as VS Code does).
  local taken = {}
  local ok, from_json = pcall(require("dap.ext.vscode").getconfigs)
  for _, c in ipairs(ok and from_json or {}) do
    taken[c.name] = true
  end
  local configs = {}
  local function add(config)
    if not taken[config.name] then
      table.insert(configs, config)
    end
  end
  for _, path in ipairs(M.find_projects(M.root(bufnr))) do
    local project = M.inspect(path)
    if project.runnable then
      local profiles = M.launch_profiles(project)
      if #profiles == 0 then
        add(make_config(project))
      else
        for _, p in ipairs(profiles) do
          add(make_config(project, p.name, p.profile))
        end
      end
    end
  end
  add({
    type = "coreclr",
    request = "attach",
    name = "C#: Attach to process",
    processId = require("dap.utils").pick_process,
  })
  return configs
end

function M.setup()
  require("dap").providers.configs["dotnet"] = M.dap_configs
end

return M
