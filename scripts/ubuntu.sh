#!/usr/bin/env bash
# Ubuntu / Debian. Installs the required list; --optional adds the language toolchains.
set -euo pipefail

if ! command -v apt-get >/dev/null 2>&1; then
    echo "this script is for Ubuntu/Debian. see the README for the package list." >&2
    exit 1
fi

want_optional=0
if [ "${1:-}" = "--optional" ]; then
    want_optional=1
fi

pkgs=(git build-essential curl unzip tar gzip ripgrep ca-certificates)
if [ "${XDG_SESSION_TYPE:-}" = "x11" ]; then
    pkgs+=(xclip)
else
    pkgs+=(wl-clipboard)
fi
if [ "$want_optional" = 1 ]; then
    pkgs+=(python3 python3-venv python3-pip golang-go cmake fd-find)
fi

sudo apt-get update
sudo apt-get install -y "${pkgs[@]}"

# Ubuntu's neovim is too old: use the release build
have=$(nvim --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1 || true)
if [ -z "$have" ] || [ "$(printf '%s\n0.12\n' "$have" | sort -V | head -1)" != "0.12" ]; then
    arch=$(uname -m); [ "$arch" = aarch64 ] && arch=arm64
    tmp=$(mktemp -d)
    curl -fL -o "$tmp/nvim.tar.gz" "https://github.com/neovim/neovim/releases/latest/download/nvim-linux-$arch.tar.gz"
    sudo rm -rf "/opt/nvim-linux-$arch"
    sudo tar xzf "$tmp/nvim.tar.gz" -C /opt
    sudo ln -sf "/opt/nvim-linux-$arch/bin/nvim" /usr/local/bin/nvim
    rm -r "$tmp"
fi

if [ "$want_optional" = 1 ]; then
    # Ubuntu's nodejs is too old for the language servers
    node_major=$(node --version 2>/dev/null | grep -oE '^v[0-9]+' | tr -d v || echo 0)
    if [ "${node_major:-0}" -lt 20 ]; then
        curl -fsSL https://deb.nodesource.com/setup_lts.x | sudo -E bash -
        sudo apt-get install -y nodejs
    fi
    if ! command -v cargo >/dev/null 2>&1 && [ ! -x "$HOME/.cargo/bin/cargo" ]; then
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    fi
    # Microsoft's .NET, not apt's dotnet-sdk-* (source-built: netcoredbg can't debug on it)
    if ! command -v dotnet >/dev/null 2>&1; then
        curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel LTS
        if ! grep -q DOTNET_ROOT ~/.bashrc; then
            echo 'export DOTNET_ROOT=$HOME/.dotnet PATH=$HOME/.dotnet:$PATH' >> ~/.bashrc
        fi
    fi
else
    echo
    echo "skipped the language toolchains (python, node, go, rust, .NET, cmake) and fd."
    echo "re-run with --optional to install them."
fi

echo
echo "Done. Open a new terminal (PATH changes), then start nvim: plugins and every"
echo "language tool install themselves. :Tools shows anything still missing."
