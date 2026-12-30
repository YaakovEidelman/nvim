-- Thin wrapper around neotest.run.run used by every test key and the debug menu.
-- neotest-ctest only runs what is already built, so C/C++ tests in a CMake project are
-- rebuilt first (errors go to the quickfix list and the run is skipped), the way VS Code's
-- Testing view triggers a build.
local M = {}

local function cmake_build_dir(bufnr)
  local root = vim.fs.root(bufnr, "CMakeLists.txt")
  -- The outermost CMakeLists.txt is the project; nested ones are subdirectories.
  while root do
    local parent = vim.fs.root(vim.fs.dirname(root), "CMakeLists.txt")
    if not parent or parent == root then
      break
    end
    root = parent
  end
  return root and require("utils.cfamily").build_dir(root), root
end

function M.run(args)
  local bufnr = vim.api.nvim_get_current_buf()
  if vim.tbl_contains({ "c", "cpp" }, vim.bo[bufnr].filetype) then
    local build, root = cmake_build_dir(bufnr)
    if build then
      local ok = require("utils.cfamily").cmake_build_sync(root)
      if not ok then
        return
      end
    end
  end
  require("neotest").run.run(args)
end

return M
