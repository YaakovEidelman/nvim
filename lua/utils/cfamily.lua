-- C / C++ debugging without a launch.json, like VS Code's "build and debug active file".
--
-- Debug menu entries (nvim-dap provider), depending on what the workspace has:
--   CMake project  "C/C++: CMake build and debug…"  configure (Debug, compile_commands.json for
--                  clangd) + build into build/, then pick one of the executables it produced
--   Makefile       "C/C++: make and debug…"         run make, then pick an executable
--   any C/C++ file "C/C++: Build and debug current file"  cc/c++ -g -O0, output next to the file
--   always         "C/C++: Debug an executable…", "C/C++: Attach to process"
-- Build errors land in the quickfix list and the launch is cancelled. Debugger: codelldb.
local M = {}

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "C/C++" })
end

function M.build_dir(root)
  return vim.fs.joinpath(root, "build")
end

-- Inside nvim-dap's coroutine: run a command without blocking the UI.
local function system(cmd, cwd)
  local co = coroutine.running()
  if not co or coroutine.isyieldable() == false then
    return vim.system(cmd, { text = true, cwd = cwd }):wait()
  end
  vim.system(cmd, { text = true, cwd = cwd }, function(out)
    vim.schedule(function()
      coroutine.resume(co, out)
    end)
  end)
  return coroutine.yield()
end

local function select(items, prompt, fmt)
  local co = coroutine.running()
  vim.ui.select(items, { prompt = prompt, format_item = fmt }, function(choice)
    vim.schedule(function()
      coroutine.resume(co, choice)
    end)
  end)
  return coroutine.yield()
end

--- Run build steps in order; on failure fill quickfix with compiler output and open it.
local function run_steps(title, steps)
  local output = {}
  for _, step in ipairs(steps) do
    local out = system(step.cmd, step.cwd)
    vim.list_extend(output, vim.split((out.stdout or "") .. (out.stderr or ""), "\n", { trimempty = true }))
    if out.code ~= 0 then
      vim.fn.setqflist({}, " ", { title = title, lines = output, efm = vim.o.errorformat })
      notify(title .. " failed (see quickfix)", vim.log.levels.ERROR)
      vim.cmd("botright copen")
      return false
    end
  end
  vim.fn.setqflist({}, " ", { title = title, lines = output, efm = vim.o.errorformat })
  return true
end

local function cmake_steps(root)
  local build = M.build_dir(root)
  local steps = {}
  if not vim.uv.fs_stat(vim.fs.joinpath(build, "CMakeCache.txt")) then
    table.insert(steps, {
      cmd = {
        "cmake",
        "-S",
        root,
        "-B",
        build,
        "-DCMAKE_BUILD_TYPE=Debug",
        "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
      },
      cwd = root,
    })
    -- Ninja when available: single-config, and the Visual Studio generator CMake picks by
    -- default on Windows ignores CMAKE_EXPORT_COMPILE_COMMANDS (clangd needs it).
    if vim.fn.executable("ninja") == 1 then
      vim.list_extend(steps[1].cmd, { "-G", "Ninja" })
    end
  end
  -- --config is for multi-config generators (Visual Studio, Xcode); others ignore it
  table.insert(steps, { cmd = { "cmake", "--build", build, "--parallel", "--config", "Debug" }, cwd = root })
  return steps
end

--- Blocking build used before running C/C++ tests (utils/test.lua).
function M.cmake_build_sync(root)
  notify("Building " .. vim.fs.basename(root) .. "…")
  return run_steps("cmake --build", cmake_steps(root))
end

local is_windows = vim.fn.has("win32") == 1

--- A native program: .exe on Windows, otherwise an ELF / Mach-O file (not a script).
local function is_program(path)
  if is_windows then
    return path:lower():match("%.exe$") ~= nil
  end
  local f = io.open(path, "rb")
  if not f then
    return false
  end
  local magic = f:read(4)
  f:close()
  return magic == "\127ELF"
    or magic == "\207\250\237\254" -- Mach-O 64-bit (cf fa ed fe)
    or magic == "\206\250\237\254" -- Mach-O 32-bit
    or magic == "\202\254\186\190" -- universal binary (ca fe ba be)
end

--- Programs under dir, skipping CMake internals and dependencies.
local function find_executables(dir, depth)
  local found = {}
  for name, type in
    vim.fs.dir(dir, {
      depth = depth or 4,
      skip = function(d)
        local base = vim.fs.basename(d)
        return base ~= "CMakeFiles" and base ~= "_deps" and base ~= ".git" and not base:match("^%.")
      end,
    })
  do
    local path = vim.fs.joinpath(dir, name)
    if
      type == "file"
      and (is_windows or vim.fn.executable(path) == 1)
      and is_program(path)
      and not name:match("%.so[%.%d]*$")
      and not name:match("%.dylib$")
    then
      table.insert(found, path)
    end
  end
  table.sort(found)
  return found
end

local function pick_executable(root, candidates)
  if #candidates == 0 then
    notify("The build produced no executables under " .. root, vim.log.levels.WARN)
    return nil
  end
  if #candidates == 1 then
    return candidates[1]
  end
  return select(candidates, "Debug which executable?", function(p)
    return vim.fs.relpath(root, p) or p
  end)
end

local function launch(name, resolve)
  return setmetatable({ type = "codelldb", request = "launch", name = name }, {
    __call = function(config)
      local program, cwd = resolve()
      if not program then
        return vim.tbl_extend("force", config, { program = require("dap").ABORT })
      end
      return vim.tbl_extend("force", config, {
        program = program,
        cwd = cwd or vim.fn.getcwd(),
        args = {},
        stopOnEntry = false,
      })
    end,
  })
end

local function project_root(bufnr, marker)
  local root = vim.fs.root(bufnr, marker)
  while root do
    local parent = vim.fs.root(vim.fs.dirname(root), marker)
    if not parent or parent == root then
      break
    end
    root = parent
  end
  return root
end

function M.dap_configs(bufnr)
  local ft = vim.bo[bufnr].filetype
  local is_c = ft == "c" or ft == "cpp"
  local cmake_root = project_root(bufnr, "CMakeLists.txt")
  local make_root = vim.fs.root(bufnr, { "Makefile", "makefile", "GNUmakefile" })
  if not is_c and not cmake_root and not make_root then
    return {}
  end
  local configs = {}

  if cmake_root then
    table.insert(
      configs,
      launch("C/C++: CMake build and debug…", function()
        notify("Building " .. vim.fs.basename(cmake_root) .. " (CMake, Debug)…")
        if not run_steps("cmake --build", cmake_steps(cmake_root)) then
          return nil
        end
        return pick_executable(cmake_root, find_executables(M.build_dir(cmake_root))), cmake_root
      end)
    )
  elseif make_root then
    table.insert(
      configs,
      launch("C/C++: make and debug…", function()
        notify("Running make…")
        if not run_steps("make", { { cmd = { "make" }, cwd = make_root } }) then
          return nil
        end
        return pick_executable(make_root, find_executables(make_root, 3)), make_root
      end)
    )
  end

  if is_c then
    local file = vim.api.nvim_buf_get_name(bufnr)
    table.insert(
      configs,
      launch("C/C++: Build and debug current file", function()
        local function first(list)
          for _, c in ipairs(list) do
            if vim.fn.executable(c) == 1 then
              return c
            end
          end
        end
        -- gcc/clang first (codelldb reads their debug info best); on Windows, MSVC's cl when
        -- run from a Developer shell
        local compiler = ft == "cpp" and first({ "g++", "clang++", "c++", "cl" })
          or first({ "gcc", "clang", "cc", "cl" })
        if not compiler then
          notify(
            "No C/C++ compiler on PATH. "
              .. (
                is_windows and "Install LLVM (winget install -e --id LLVM.LLVM) or use a Developer shell" or "See :Tools"
              ),
            vim.log.levels.ERROR
          )
          return nil
        end
        local out = vim.fn.fnamemodify(file, ":r") .. (is_windows and ".exe" or "")
        notify(("Compiling %s with %s…"):format(vim.fs.basename(file), compiler))
        local cmd
        if compiler == "cl" then
          cmd =
            { "cl", "/nologo", "/Zi", "/Od", "/EHsc", ft == "cpp" and "/std:c++20" or "/std:c17", file, "/Fe:" .. out }
        else
          local std = ft == "cpp" and "-std=c++20" or "-std=c17"
          cmd = { compiler, "-g", "-O0", "-Wall", std, file, "-o", out }
        end
        if not run_steps(compiler, { { cmd = cmd, cwd = vim.fs.dirname(file) } }) then
          return nil
        end
        return out, vim.fs.dirname(file)
      end)
    )
  end

  table.insert(
    configs,
    launch("C/C++: Debug an executable…", function()
      local path = require("dap.utils").pick_file({ executables = true })
      if path == nil or path == require("dap").ABORT then
        return nil
      end
      return path, vim.fn.getcwd()
    end)
  )
  table.insert(configs, {
    type = "codelldb",
    request = "attach",
    name = "C/C++: Attach to process",
    pid = require("dap.utils").pick_process,
  })
  return configs
end

function M.setup()
  require("dap").providers.configs["cfamily"] = M.dap_configs
end

return M
