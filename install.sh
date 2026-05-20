#!/usr/bin/env bash
set -euo pipefail

# Get the directory where the install script is located
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
DESKTOP_DIR="$HOME/.local/share/applications"
MPV_DIR="$HOME/.config/mpv/scripts"
DATA_DIR="$HOME/.local/share/anilist/data"
CACHE_DIR="$HOME/.local/share/anilist/cache"
LOGS_DIR="$HOME/.local/share/anilist/logs"

echo "🚀 Installing Anilist from $REPO_ROOT..."

# 1. Create necessary directories
echo "📁 Creating directories..."
mkdir -p "$BIN_DIR" "$DESKTOP_DIR" "$MPV_DIR" "$DATA_DIR" "$CACHE_DIR" "$LOGS_DIR"

# 2. Symlink the main executable
echo "🔗 Symlinking anilist executable..."
chmod +x "$REPO_ROOT/bin/anilist"
ln -sf "$REPO_ROOT/bin/anilist" "$BIN_DIR/anilist"

# 2.1 Ensure other scripts are executable if needed
chmod +x "$REPO_ROOT/lib/preload.sh"
chmod +x "$REPO_ROOT/lib/discord_rpc.py"
chmod +x "$REPO_ROOT/install.sh"

# 3. Symlink the desktop file
echo "🔗 Symlinking desktop entry..."
ln -sf "$REPO_ROOT/anilist.desktop" "$DESKTOP_DIR/anilist.desktop"

# 4. Symlink MPV scripts
echo "🔗 Symlinking MPV scripts..."
for script in "$REPO_ROOT/mpv/"*.lua; do
    [ -e "$script" ] || continue
    ln -sf "$script" "$MPV_DIR/$(basename "$script")"
done

# 5. Check dependencies
echo "🔍 Checking dependencies..."
deps=(curl jq mpv rofi notify-send ani-cli)
for dep in "${deps[@]}"; do
    if ! command -v "$dep" >/dev/null; then
        echo "⚠️  Warning: $dep is not installed."
    fi
done

echo "✅ Installation complete! Make sure $BIN_DIR is in your PATH."
echo "You can now run 'anilist' from anywhere."
