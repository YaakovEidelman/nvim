#!/usr/bin/env bash
set -euo pipefail

if ! command -v pacman >/dev/null 2>&1; then
    echo "this script is for Arch. see the README for the package list." >&2
    exit 1
fi

want_optional=0
if [ "${1:-}" = "--optional" ]; then
    want_optional=1
fi

pkgs=(
    neovim
    git
    gcc
    make
    cmake
    nodejs
    npm
    ripgrep
    unzip
    tree-sitter-cli
    ttf-jetbrains-mono-nerd
)

if [ "${XDG_SESSION_TYPE:-}" = "x11" ]; then
    pkgs+=(xclip)
else
    pkgs+=(wl-clipboard)
fi

if [ "$want_optional" = 1 ]; then
    # Not Arch's dotnet-sdk: it is built from source, and netcoredbg (the C# debugger) cannot
    # debug apps on it (the session ends as soon as it starts). Microsoft's build comes from mise.
    pkgs+=(python python-pip go rustup fd)
fi

sudo pacman -S --needed "${pkgs[@]}"

if [ "$want_optional" = 1 ] && ! command -v dotnet >/dev/null 2>&1; then
    if command -v mise >/dev/null 2>&1; then
        mise use -g dotnet@latest
    else
        echo
        echo "C#: install Microsoft's .NET SDK with mise (mise use -g dotnet@latest), the AUR"
        echo "package dotnet-sdk-bin, or https://dot.net/v1/dotnet-install.sh. Not pacman's dotnet-sdk."
    fi
fi

if command -v rustup >/dev/null 2>&1 && ! rustup default >/dev/null 2>&1; then
    rustup default stable
fi

if [ "$want_optional" = 0 ]; then
    echo
    echo "skipped the language toolchains (python, .NET, go, rustup) and fd."
    echo "re-run with --optional to install them."
fi

nvim_version=$(nvim --version | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1)
if [ "$(printf '%s\n0.12\n' "$nvim_version" | sort -V | head -1)" != "0.12" ]; then
    echo
    echo "warning: neovim $nvim_version is too old, this config needs 0.12+."
    echo "install neovim-git from the AUR."
fi

echo
echo "Done. Still to do by hand:"
echo "  - set the Nerd Font in your terminal"
echo "  - start nvim: plugins and every language tool install themselves"
