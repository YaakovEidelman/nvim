# nvim config

Everything a fresh machine needs. Install the system packages for your OS, clone
this repo, start `nvim`.

Clone to `%LOCALAPPDATA%\nvim` on Windows, `~/.config/nvim` on Linux.

There are scripts in `scripts/` that run these installs for you — `windows.ps1`
(winget), `arch.sh` (pacman) and `ubuntu.sh` (apt). Each installs the required list only; pass
`-Optional` / `--optional` to get the extras too. Other distros: read the Linux
list and use your own package manager.

Start `nvim` and it sets itself up: lazy.nvim installs the plugins (pinned by
`lazy-lock.json`), Mason installs the language servers, debuggers, formatters and
test tools, and treesitter downloads a language's parser the first time you open
one of its files. Nothing to run by hand.

Mason only installs a language's tools once that language's toolchain is on the
machine (Go tools are built with `go`, csharpier is a dotnet tool, and so on), so
a machine without, say, .NET starts cleanly and simply has no C# support. Install
the toolchain later and the next `nvim` start fetches the rest. The list lives in
`lua/plugins/mason.lua`.

Anything Mason can't install (system packages, language toolchains) nvim tells you
about: if an editor essential is missing, the `:Tools` window opens at startup with
the install command for your OS (Arch, Ubuntu/Debian, Fedora, macOS, Windows) already
copied to the clipboard. A missing language toolchain is mentioned the first time you
open a file of that language. Run `:Tools` any time to see what's there and what isn't.

"Required" below means the editor itself needs it. Each language toolchain is
only needed for that language.

## Languages

Go, C#, Rust, C/C++, Python and TypeScript/JavaScript all get the same set:

| | |
|---|---|
| Errors and completion | LSP: gopls, roslyn, rust-analyzer (via rustaceanvim), clangd, pyright, tsc (TypeScript 7+) or ts_ls (older TypeScript) |
| Format (`<M-F>`) | gofumpt+goimports, csharpier, rustfmt, clang-format, black+ruff, prettier |
| Debug | delve, netcoredbg, codelldb (Rust and C/C++), debugpy, js-debug |
| Tests | neotest: neotest-golang, neotest-vstest, rustaceanvim, neotest-ctest (CMake/CTest), neotest-python (pytest), neotest-jest / neotest-vitest |
| Run without debugging | Overseer tasks: dotnet run/watch, go run, cargo, cmake, npm scripts, python file |

No `.vscode/launch.json` is needed. `<leader>dc` / `F5` lists what can be
debugged right here: the test under the cursor when in a test file, the
project's programs (C# projects and their `launchSettings.json` profiles, Rust
binaries, CMake executables, npm scripts, the current file...), plus any
`launch.json` entries. `<leader>dj` (`:DapLaunchJson`) writes a VS Code-style
`launch.json` (and `tasks.json`) if you want one to edit.

| Key | |
|---|---|
| `<leader>dc` / `F5` | start debugging (programs and tests) / continue |
| `<leader>bp` / `F9` | toggle breakpoint |
| `F10` / `F11` / `Shift+F11` | step over / into / out |
| `<leader>dq` / `Shift+F5` | stop |
| `K` | while debugging: value of the variable under the cursor; otherwise docs |
| mouse | while debugging: rest the pointer on a variable to see its value |
| `<leader>dT` / `<leader>rd` | debug the test under the cursor |
| `<leader>rt` / `rf` / `ra` / `rl` | run test under cursor / file / all / last |
| `<leader>rs` / `ro` / `]t` `[t` | test explorer / test output / next, previous failure |
| `Ctrl+F5` / `<leader>or` | run a task without the debugger |
| `gra` / `grn` / `gl` / `<leader>fd` | code actions / rename / error on this line / all errors |
| `Alt+n` / `Alt+p` (insert) | next / previous overload in the parameter popup |

## Windows

- Neovim 0.12+ — `winget install Neovim.Neovim`
- Git — `winget install Git.Git`
- MSVC C/C++ compiler — `winget install Microsoft.VisualStudio.2022.BuildTools -e --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"`
- CMake — `winget install Kitware.CMake`
- LLVM (clang) — optional, for "Build and debug current file" in C/C++ outside a Developer shell — `winget install -e --id LLVM.LLVM`
- Node.js LTS + npm — `winget install OpenJS.NodeJS.LTS`
- ripgrep — `winget install BurntSushi.ripgrep.MSVC`
- A Nerd Font — `winget install DEVCOM.JetBrainsMonoNerdFont`, then set it in your terminal
- `curl`, `tar`, PowerShell 5.1 — already in Windows 10/11, nothing to do
- tree-sitter CLI — nothing to do, Mason installs it (on every OS)

Language toolchains (each only for its language):

- Python 3 — Python, plus black, ruff, debugpy and clang-format — `winget install Python.Python.3.13`
- .NET SDK — C# — `winget install Microsoft.DotNet.SDK.10`
- Go — `winget install GoLang.Go`
- Rust — `winget install Rustlang.Rustup`, then `rustup default stable`
- `fd` — faster Telescope `find_files` — `winget install sharkdp.fd`
- VS Code — `<leader>gd` opens the cwd in it — `winget install Microsoft.VisualStudioCode`

## Linux (Ubuntu / Debian)

Ubuntu's `neovim` package is too old. Get the release build:

```
curl -fLO https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz
sudo tar xzf nvim-linux-x86_64.tar.gz -C /opt && sudo ln -sf /opt/nvim-linux-x86_64/bin/nvim /usr/local/bin/nvim
sudo apt install -y git build-essential curl unzip ripgrep xclip   # wl-clipboard on Wayland
```

Language toolchains (each only for its language):

- Python — `sudo apt install -y python3 python3-venv python3-pip` (`python3-venv` is
  what Mason needs for debugpy, black and ruff; Ubuntu leaves it out)
- Node.js 20+ — TypeScript/JS, and the Python/HTML/CSS language servers. Ubuntu's
  `nodejs` is too old: `curl -fsSL https://deb.nodesource.com/setup_lts.x | sudo -E bash - && sudo apt install -y nodejs`, or mise
- Go — `sudo apt install -y golang-go`, or mise
- Rust — `curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y`
- .NET — Microsoft's build: `curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel LTS`,
  then add `~/.dotnet` to `PATH` and set `DOTNET_ROOT=$HOME/.dotnet`. Not apt's
  `dotnet-sdk-*`: like Arch's it is built from source, and netcoredbg can't debug on it.
- C/C++ — `build-essential` above, plus `cmake`
- `fd-find` — faster Telescope `find_files`

## Linux (Arch)

```
sudo pacman -S --needed neovim git gcc make cmake nodejs npm ripgrep unzip \
  ttf-jetbrains-mono-nerd wl-clipboard
```

- `neovim` must be 0.12+. If your mirror doesn't have a new enough one yet, use the
  release build (see Ubuntu above) or `mise use -g neovim@latest`.
- `gcc` and `make` come with `base-devel` if you already have it. Only those two
  matter here — gcc compiles treesitter parsers, and gcc plus `cmake` build
  telescope-fzf-native.
- `unzip` is how Mason unpacks stylua and codelldb. It is not in `base` and
  nothing pulls it in, so it is usually the one that's missing.
- Mason also needs `curl`, `tar` and `gzip`, but `tar` and `gzip` ship in `base`
  and `curl` is a dependency of pacman itself, so on Arch they are already there.
  On a minimal non-Arch system, install them.
- `wl-clipboard` is for Wayland — use `xclip` on X11. `clipboard = "unnamedplus"`
  in `lua/options.lua` silently does nothing without one of them.

Language toolchains (each only for its language; `scripts/arch.sh --optional`
installs them all). mise works just as well for go, dotnet, node and rust:

- `python` and `python-pip` — Python, plus black, ruff, debugpy and clang-format
- .NET SDK — C#. Use Microsoft's build: `mise use -g dotnet@latest`, or the AUR
  package `dotnet-sdk-bin`. **Not** pacman's `dotnet-sdk`: it is built from source and
  netcoredbg cannot debug on it (the session ends right after it starts; building,
  tests and the language server still work).
- `go` — Go
- `rustup`, then `rustup default stable` — Rust (cargo, rustfmt, clippy)
- `gcc` and `cmake` from the required list already cover C/C++
- `fd` — faster Telescope `find_files`
- `postgresql` / `mariadb-clients` — dadbod DBUI needs the client CLI of whatever
  database you connect to

## First boot

1. Install the required packages, and the toolchains for the languages you use.
2. Clone this repo into the config path above.
3. Start `nvim` and wait for Mason to finish (`:Mason` shows progress).
4. `:checkhealth` if something looks off.

## Troubleshooting

**telescope-fzf-native.** It's optional. If the toolchain is missing, Telescope
falls back to its built-in Lua sorter and shows a one-time notification. After
installing CMake and a compiler, run `:Lazy build telescope-fzf-native.nvim`.

**`cannot open output file libfzf.dll: Permission denied` on Windows.** That's a
file lock, not a toolchain problem — once nvim has loaded the fzf extension it
holds `build/libfzf.dll` open and the linker can't overwrite it. Close all
Neovim instances and build from a terminal:

```
cd /c/Users/yeide/AppData/Local/nvim-data/lazy/telescope-fzf-native.nvim
rm -rf build
cmake -S. -Bbuild -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release
cmake --install build --prefix build
```

If it still fails with nvim closed, check for stray processes (`Get-Process nvim`)
or antivirus briefly locking the new `.dll`.
