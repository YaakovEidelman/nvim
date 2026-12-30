-- Overseer tasks for CMake projects: configure, build, run tests, clean (Ctrl+F5 / <leader>or).
-- Same build dir and flags as debugging (utils/cfamily.lua), so they share one build.
-- Overseer finds it by path: every lua/overseer/template/**/*.lua on the runtimepath is loaded.
local function root_of(dir)
  local root = vim.fs.root(dir, "CMakeLists.txt")
  while root do
    local parent = vim.fs.root(vim.fs.dirname(root), "CMakeLists.txt")
    if not parent or parent == root then
      break
    end
    root = parent
  end
  return root
end

---@type overseer.TemplateFileProvider
return {
  cache_key = function(opts)
    return root_of(opts.dir)
  end,
  generator = function(opts, cb)
    if vim.fn.executable("cmake") == 0 then
      return 'Command "cmake" not found'
    end
    local root = root_of(opts.dir)
    if not root then
      return "No CMakeLists.txt found"
    end
    local build = require("utils.cfamily").build_dir(root)
    local qf = { { "on_output_quickfix", open_on_exit = "failure", items_only = true }, "default" }
    local function task(name, cmd, components)
      return {
        name = name,
        builder = function()
          return { cmd = cmd, cwd = root, components = components or { "open_output", "default" } }
        end,
      }
    end
    cb({
      task("cmake configure (Debug)", {
        "cmake",
        "-S",
        root,
        "-B",
        build,
        "-DCMAKE_BUILD_TYPE=Debug",
        "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
      }, qf),
      task("cmake build", { "cmake", "--build", build, "--parallel" }, qf),
      task("ctest", { "ctest", "--test-dir", build, "--output-on-failure" }),
      task("cmake clean", { "cmake", "--build", build, "--target", "clean" }),
    })
  end,
}
