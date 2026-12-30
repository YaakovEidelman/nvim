-- What this config needs from the machine, and how to get it.
--
-- Mason installs everything it can by itself (language servers, debuggers, formatters, the
-- tree-sitter CLI; see lua/plugins/mason.lua). This covers what it can't: system packages and
-- language toolchains. On startup, missing editor essentials open the :Tools window with a
-- copy-paste install command; a missing language toolchain is mentioned once, the first time
-- you open a file of that language. :Tools lists everything at any time and copies the install
-- command for what's missing to the clipboard.
local M = {}

local is_win = vim.fn.has("win32") == 1
local is_mac = vim.fn.has("mac") == 1

local function has(bin)
  return vim.fn.executable(bin) == 1
end

local function run(cmd)
  local ok, res = pcall(function()
    return vim.system(cmd, { text = true }):wait(5000)
  end)
  if not ok or not res or res.code ~= 0 then
    return nil
  end
  return res.stdout or ""
end

---@return "windows"|"mac"|"arch"|"ubuntu"|"fedora"|"linux"
function M.platform()
  if M._platform then
    return M._platform
  end
  local p = "linux"
  if is_win then
    p = "windows"
  elseif is_mac then
    p = "mac"
  else
    local f = io.open("/etc/os-release")
    if f then
      local s = f:read("*a")
      f:close()
      local id = (s:match('\nID="?([%w._-]+)') or s:match('^ID="?([%w._-]+)') or "")
        .. " "
        .. (s:match('ID_LIKE="?([^"\n]+)') or "")
      if id:find("arch") then
        p = "arch"
      elseif id:find("debian") or id:find("ubuntu") then
        p = "ubuntu"
      elseif id:find("fedora") or id:find("rhel") then
        p = "fedora"
      end
    end
  end
  M._platform = p
  return p
end

-- Probes, cached: each runs at most once per session.
local cache = {}
local function cached(key, fn)
  if cache[key] == nil then
    cache[key] = fn() and true or false
  end
  return cache[key]
end

--- A Python that can make virtualenvs (Mason installs debugpy, black and ruff into one). Ubuntu
--- ships python3 without venv/ensurepip, and Windows has a `python3` Store stub that only opens
--- the Store, so run it rather than trusting `executable()`.
local py_candidates = is_win and { "python", "py", "python3" } or { "python3", "python" }
local py_check = { "-I", "-S", "-c", "import venv, ensurepip" }

function M.python()
  if cache.python == nil then
    cache.python = false
    for _, py in ipairs(py_candidates) do
      if has(py) and run(vim.list_extend({ py }, py_check)) then
        cache.python = py
        break
      end
    end
  end
  return cache.python or nil
end

--- A C compiler, for treesitter parsers (and telescope-fzf-native, codelldb's C/C++ use).
--- On Windows the tree-sitter CLI finds MSVC through vswhere even when cl.exe isn't on PATH.
function M.cc()
  return cached("cc", function()
    if has("cc") or has("gcc") or has("clang") or has("cl") or has("zig") then
      return true
    end
    if is_win then
      local vswhere = (vim.env["ProgramFiles(x86)"] or "C:\\Program Files (x86)")
        .. "\\Microsoft Visual Studio\\Installer\\vswhere.exe"
      local out = vim.uv.fs_stat(vswhere)
        and run({
          vswhere,
          "-products",
          "*",
          "-requires",
          "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
          "-property",
          "installationPath",
        })
      return out and vim.trim(out) ~= ""
    end
  end)
end

local function node_major(out)
  return tonumber((out or ""):match("v(%d+)")) or 0
end

--- node + npm, new enough for the language servers Mason installs with npm (ts_ls, pyright...).
function M.node()
  if cache.node == nil then
    if not (has("node") and has("npm")) then
      cache.node = false
    else
      cache.node_major = node_major(run({ "node", "--version" }))
      cache.node = cache.node_major >= 20
    end
  end
  return cache.node
end

--- Runs the slow probes (they start a Python / node process, ~100ms) off the main loop, then
--- calls cb on it. M.python() / M.node() are instant afterwards.
function M.probe(cb)
  local pending = 2
  local function done()
    pending = pending - 1
    if pending == 0 then
      vim.schedule(cb)
    end
  end
  local function spawn(cmd, on_exit)
    local ok = pcall(vim.system, cmd, { text = true }, on_exit)
    if not ok then
      on_exit({ code = -1 })
    end
  end

  if cache.python ~= nil then
    done()
  else
    local i = 0
    local function try_next()
      i = i + 1
      local py = py_candidates[i]
      if not py then
        cache.python = false
        return done()
      end
      if not has(py) then
        return try_next()
      end
      spawn(vim.list_extend({ py }, py_check), function(res)
        if res.code == 0 then
          cache.python = py
          done()
        else
          try_next()
        end
      end)
    end
    -- has() is a vimscript function: call it on the main loop
    try_next = vim.schedule_wrap(try_next)
    try_next()
  end

  if cache.node ~= nil then
    done()
  elseif not (has("node") and has("npm")) then
    cache.node = false
    done()
  else
    spawn({ "node", "--version" }, function(res)
      cache.node_major = res.code == 0 and node_major(res.stdout) or 0
      cache.node = cache.node_major >= 20
      done()
    end)
  end
end

function M.go()
  return has("go")
end

function M.cargo()
  return has("cargo")
end

function M.dotnet()
  return has("dotnet")
end

--- Distro .NET builds (Arch's dotnet-sdk, Ubuntu's apt dotnet-sdk-*) are built from source, and
--- netcoredbg can't debug on them. Microsoft's builds report a portable RID (linux-x64);
--- source-built ones report the distro's (arch-x64, ubuntu.24.04-x64).
function M.dotnet_source_built()
  if is_win or is_mac or not has("dotnet") then
    return false
  end
  return cached("dotnet_sb", function()
    local info = run({ "dotnet", "--info" }) or ""
    local rid = info:match("RID:%s*(%S+)")
    return rid ~= nil and not rid:match("^linux%-")
  end)
end

-- Install commands -----------------------------------------------------------------------

local function mise(tool)
  return has("mise") and ("mise use -g " .. tool) or nil
end

local dotnet_linux = function()
  return mise("dotnet@latest")
    or "curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel LTS && "
      .. "echo 'export DOTNET_ROOT=$HOME/.dotnet PATH=$HOME/.dotnet:$PATH' >> ~/.bashrc"
end

-- pkg: package name per platform (combined into one package-manager command), or cmd: a full
-- command per platform for things a package manager doesn't do well.
local tools = {
  git = {
    label = "git",
    pkg = { arch = "git", ubuntu = "git", fedora = "git", mac = "git", windows = "Git.Git" },
  },
  cc = {
    label = "C compiler",
    why = "builds treesitter parsers (syntax highlighting)",
    pkg = { arch = "gcc", ubuntu = "build-essential", fedora = "gcc", linux = "gcc" },
    cmd = {
      mac = "xcode-select --install",
      windows = 'winget install -e --id Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"',
    },
  },
  curl = {
    label = "curl",
    why = "Mason downloads",
    pkg = { arch = "curl", ubuntu = "curl", fedora = "curl" },
  },
  unzip = {
    label = "unzip",
    why = "Mason unpacks stylua, codelldb",
    pkg = { arch = "unzip", ubuntu = "unzip", fedora = "unzip" },
  },
  tar = {
    label = "tar + gzip",
    why = "Mason unpacks downloads",
    pkg = { arch = "tar gzip", ubuntu = "tar gzip", fedora = "tar gzip" },
  },
  rg = {
    label = "ripgrep",
    why = "Telescope live grep",
    pkg = {
      arch = "ripgrep",
      ubuntu = "ripgrep",
      fedora = "ripgrep",
      mac = "ripgrep",
      windows = "BurntSushi.ripgrep.MSVC",
    },
  },
  clipboard = {
    label = "clipboard tool",
    why = "yank/paste with the system clipboard",
    pkg = {
      arch = vim.env.WAYLAND_DISPLAY and "wl-clipboard" or "xclip",
      ubuntu = vim.env.WAYLAND_DISPLAY and "wl-clipboard" or "xclip",
      fedora = vim.env.WAYLAND_DISPLAY and "wl-clipboard" or "xclip",
    },
  },
  node = {
    label = "Node.js 20+ and npm",
    group = "TypeScript/JavaScript, and the Python/HTML/CSS language servers",
    why = "TypeScript/JS, plus the Python, HTML and CSS language servers",
    pkg = {
      arch = "nodejs npm",
      fedora = "nodejs npm",
      mac = "node",
      windows = "OpenJS.NodeJS.LTS",
    },
    cmd = {
      -- Ubuntu's nodejs is too old for current typescript-language-server/pyright
      ubuntu = function()
        return mise("node@lts")
          or "curl -fsSL https://deb.nodesource.com/setup_lts.x | sudo -E bash - && sudo apt install -y nodejs"
      end,
    },
  },
  python = {
    label = "Python 3 with venv",
    why = "Python debugging, black, ruff, clang-format",
    pkg = {
      arch = "python python-pip",
      ubuntu = "python3 python3-venv python3-pip",
      fedora = "python3 python3-pip",
      mac = "python",
      windows = "Python.Python.3.13",
    },
  },
  go = {
    label = "Go",
    pkg = {
      arch = "go",
      ubuntu = "golang-go",
      fedora = "golang",
      mac = "go",
      windows = "GoLang.Go",
    },
    prefer_mise = "go@latest",
  },
  cargo = {
    label = "Rust (rustup)",
    pkg = { arch = "rustup", fedora = "rustup", mac = "rustup", windows = "Rustlang.Rustup" },
    cmd = {
      ubuntu = "curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y",
    },
    -- the rustup script already sets up stable; package-manager rustup doesn't
    after = {
      arch = "rustup default stable",
      fedora = "rustup-init -y",
      mac = "rustup default stable",
    },
  },
  dotnet = {
    label = ".NET SDK (Microsoft build)",
    pkg = { mac = "dotnet-sdk", windows = "Microsoft.DotNet.SDK.10" },
    cmd = {
      arch = dotnet_linux,
      ubuntu = dotnet_linux,
      fedora = dotnet_linux,
      linux = dotnet_linux,
    },
  },
  cmake = {
    label = "CMake",
    why = "C/C++ CMake projects, faster Telescope sorting",
    pkg = {
      arch = "cmake",
      ubuntu = "cmake",
      fedora = "cmake",
      mac = "cmake",
      windows = "Kitware.CMake",
    },
  },
  fd = {
    label = "fd",
    why = "faster Telescope find_files",
    pkg = {
      arch = "fd",
      ubuntu = "fd-find",
      fedora = "fd-find",
      mac = "fd",
      windows = "sharkdp.fd",
    },
  },
}

local function install_cmd(names)
  local plat = M.platform()
  local pkgs, lines, after = {}, {}, {}
  for _, name in ipairs(names) do
    local t = tools[name]
    local custom = t.cmd and (t.cmd[plat] or (plat ~= "windows" and plat ~= "mac" and t.cmd.linux))
    if type(custom) == "function" then
      custom = custom()
    end
    local m = t.prefer_mise and mise(t.prefer_mise)
    if m then
      table.insert(lines, m)
    elseif custom then
      table.insert(lines, custom)
    elseif t.pkg and t.pkg[plat] then
      table.insert(pkgs, t.pkg[plat])
    else
      table.insert(lines, "# " .. t.label .. ": install it with your package manager")
    end
    if t.after and t.after[plat] then
      table.insert(after, t.after[plat])
    end
  end
  if #pkgs > 0 then
    local pm = ({
      arch = "sudo pacman -S --needed ",
      ubuntu = "sudo apt install -y ",
      fedora = "sudo dnf install -y ",
      mac = "brew install ",
    })[plat]
    if plat == "windows" then
      for _, p in ipairs(pkgs) do
        table.insert(lines, 1, "winget install -e --id " .. p)
      end
    elseif pm then
      table.insert(lines, 1, pm .. table.concat(pkgs, " "))
    else
      table.insert(lines, 1, "# install with your package manager: " .. table.concat(pkgs, " "))
    end
  end
  vim.list_extend(lines, after)
  return lines
end

-- Checks ----------------------------------------------------------------------------------

-- Editor essentials, checked at startup.
local essentials = {
  {
    "git",
    function()
      return has("git")
    end,
  },
  { "cc", M.cc },
  {
    "rg",
    function()
      return has("rg")
    end,
  },
  {
    "curl",
    function()
      return is_win or has("curl") or has("wget")
    end,
  },
  {
    "tar",
    function()
      return is_win or (has("tar") and has("gzip"))
    end,
  },
  {
    "unzip",
    function()
      return is_win or has("unzip")
    end,
  },
  {
    "clipboard",
    function()
      if is_win or is_mac then
        return true
      end
      return has("wl-copy")
        or has("xclip")
        or has("xsel")
        or (vim.env.WAYLAND_DISPLAY == nil and vim.env.DISPLAY == nil)
    end,
  },
}

-- Per language, checked the first time a file of that type is opened.
local languages = {
  { name = "Go", ft = { "go", "gomod", "gowork", "gotmpl" }, needs = { { "go", M.go } } },
  { name = "C#", ft = { "cs", "razor" }, needs = { { "dotnet", M.dotnet } } },
  { name = "Rust", ft = { "rust" }, needs = { { "cargo", M.cargo } } },
  {
    name = "C/C++",
    ft = { "c", "cpp", "cmake" },
    needs = {
      { "cc", M.cc },
      {
        "cmake",
        function()
          return has("cmake")
        end,
        optional = true,
      },
    },
  },
  { name = "Python", ft = { "python" }, needs = { { "python", M.python }, { "node", M.node } } },
  {
    name = "TypeScript/JavaScript",
    ft = {
      "javascript",
      "javascriptreact",
      "typescript",
      "typescriptreact",
      "html",
      "css",
      "scss",
      "json",
      "vue",
      "svelte",
    },
    needs = { { "node", M.node } },
  },
}

local function missing_of(list)
  local out = {}
  for _, item in ipairs(list) do
    if not item[2]() then
      table.insert(out, item[1])
    end
  end
  return out
end

local function labels(names)
  return table.concat(
    vim.tbl_map(function(n)
      return tools[n].label
    end, names),
    ", "
  )
end

--- Everything, for :Tools. Returns lines, and the commands for what's missing.
local function report()
  -- groups: { { title, names } }, what's missing, in the order shown
  local lines, groups = {}, {}
  local function row(ok, name, note, group)
    local t = tools[name]
    table.insert(
      lines,
      ("  %s %-28s %s"):format(ok and "✓" or "✗", t.label, note or (not ok and t.why) or "")
    )
    if not ok then
      local g = groups[#groups]
      if not g or g[1] ~= group then
        g = { group, {} }
        table.insert(groups, g)
      end
      table.insert(g[2], name)
    end
  end
  table.insert(lines, ("Platform: %s    nvim %s"):format(M.platform(), tostring(vim.version())))
  table.insert(lines, "")
  table.insert(lines, "Editor")
  for _, item in ipairs(essentials) do
    row(item[2](), item[1], nil, "Editor")
  end
  local has_fd = has("fd") or has("fdfind")
  row(has_fd, "fd", not has_fd and ("optional: " .. tools.fd.why) or nil, "Optional")
  table.insert(lines, "")
  table.insert(lines, "Languages (only needed for the languages you use)")
  local seen = {}
  for _, item in ipairs(essentials) do
    seen[item[1]] = true
  end
  for _, lang in ipairs(languages) do
    for _, need in ipairs(lang.needs) do
      local key = need[1]
      if not seen[key] then
        seen[key] = true
        local ok = need[2]()
        local note
        if key == "node" and not ok and (cache.node_major or 0) > 0 then
          note = ("found Node %d, need 20+"):format(cache.node_major)
        elseif key == "dotnet" and ok and M.dotnet_source_built() then
          note = "distro build: debugging won't work, install Microsoft's"
          ok = false
        elseif not ok then
          note = tools[key].why or ("for " .. lang.name)
        end
        row(ok, key, note, tools[key].group or lang.name)
      end
    end
  end
  table.insert(lines, "")
  table.insert(
    lines,
    "Everything else (language servers, debuggers, formatters) Mason installs by itself: :Mason"
  )
  return lines, groups
end

function M.open()
  local lines, groups = report()
  -- One block per group, as a script: "#" starts a comment in sh and PowerShell alike, so
  -- the whole thing pastes into a terminal; drop the languages you don't use.
  local cmd = {}
  for _, g in ipairs(groups) do
    table.insert(cmd, "# " .. g[1])
    vim.list_extend(cmd, install_cmd(g[2]))
  end
  if #cmd > 0 then
    table.insert(lines, "")
    table.insert(lines, "Install what's missing (copied to the clipboard; y copies it again).")
    table.insert(lines, "Language toolchains are only needed for the languages you use:")
    table.insert(lines, "")
    for _, l in ipairs(cmd) do
      table.insert(lines, (l:sub(1, 1) == "#" and "  " or "    ") .. l)
    end
    table.insert(lines, "")
    table.insert(lines, "Then open a new terminal (PATH changes) and restart nvim.")
  else
    table.insert(lines, "")
    table.insert(lines, "Nothing missing.")
  end
  table.insert(lines, "")
  table.insert(lines, "q closes")

  local text = table.concat(cmd, "\n")
  local function copy()
    if text == "" then
      return
    end
    vim.fn.setreg('"', text)
    pcall(vim.fn.setreg, "+", text)
  end
  copy()

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  local width = 0
  for _, l in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  width = math.min(width + 2, vim.o.columns - 4)
  local height = math.min(#lines, vim.o.lines - 4)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = "rounded",
    title = " Tools ",
    title_pos = "center",
  })
  vim.wo[win].wrap = true
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, nowait = true })
  vim.keymap.set("n", "<Esc>", "<cmd>close<cr>", { buffer = buf, nowait = true })
  vim.keymap.set("n", "y", function()
    copy()
    vim.notify("Install command copied", vim.log.levels.INFO)
  end, { buffer = buf, nowait = true })
end

function M.setup()
  vim.api.nvim_create_user_command(
    "Tools",
    M.open,
    { desc = "Show what this config needs and how to install it" }
  )

  local headless = #vim.api.nvim_list_uis() == 0

  vim.api.nvim_create_autocmd("VimEnter", {
    once = true,
    callback = function()
      vim.defer_fn(function()
        local missing = missing_of(essentials)
        if #missing == 0 then
          return
        end
        if headless then
          io.stderr:write("Missing tools: " .. labels(missing) .. "\n")
        else
          M.open()
        end
      end, 300)
    end,
  })

  local warned = {}
  for _, lang in ipairs(languages) do
    vim.api.nvim_create_autocmd("FileType", {
      pattern = lang.ft,
      callback = function()
        if warned[lang.name] then
          return
        end
        warned[lang.name] = true
        vim.schedule(function()
          local miss = {}
          for _, need in ipairs(lang.needs) do
            if not need.optional and not need[2]() then
              table.insert(miss, need[1])
            end
          end
          local msg
          if #miss > 0 then
            msg = ("%s support needs %s. Install: %s   (:Tools for details)"):format(
              lang.name,
              labels(miss),
              table.concat(install_cmd(miss), " && ")
            )
          elseif lang.name == "C#" and M.dotnet_source_built() then
            msg = "C#: this .NET is a distro build and can't be debugged (netcoredbg). Install Microsoft's: "
              .. table.concat(install_cmd({ "dotnet" }), " && ")
              .. "   (:Tools)"
          end
          if msg then
            vim.notify(msg, vim.log.levels.WARN, { title = "Tools" })
          end
        end)
      end,
    })
  end
end

return M
