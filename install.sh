#!/usr/bin/env bash
# install.sh — local developer install
# For a system-wide Arch install use the PKGBUILD instead.
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

# Default to $HOME install; a package manager may override these
: "${DESTDIR:=}"
: "${PREFIX:=/usr}"

BIN_DIR="${DESTDIR}${PREFIX}/bin"
SHARE_DIR="${DESTDIR}${PREFIX}/share/aniclist"
PIXMAPS_DIR="${DESTDIR}${PREFIX}/share/pixmaps"
APPS_DIR="${DESTDIR}${PREFIX}/share/applications"

echo "🚀 Installing aniclist-cli from $REPO_ROOT"
echo "   PREFIX=$PREFIX  DESTDIR=${DESTDIR:-<none>}"

# 1. Directories
echo "📁 Creating directories..."
mkdir -p "$BIN_DIR" "$SHARE_DIR/lib" "$SHARE_DIR/mpv" "$PIXMAPS_DIR" "$APPS_DIR"

# 2. Main executable → /usr/bin/aniclist
echo "📋 Installing binary..."
install -Dm755 "$REPO_ROOT/bin/aniclist" "$BIN_DIR/anilist"

# 3. Library scripts → /usr/share/aniclist/lib/
echo "📋 Installing lib scripts..."
shopt -s nullglob
lib_files=("$REPO_ROOT/lib/"*.sh "$REPO_ROOT/lib/"*.py)
shopt -u nullglob
if (( ${#lib_files[@]} > 0 )); then
    install -Dm755 -t "$SHARE_DIR/lib/" "${lib_files[@]}"
else
    echo "⚠️  No .sh/.py files found in lib/" >&2
fi

# 4. MPV Lua scripts → /usr/share/aniclist/mpv/
echo "📋 Installing mpv scripts..."
shopt -s nullglob
mpv_files=("$REPO_ROOT/mpv/"*.lua)
shopt -u nullglob
if (( ${#mpv_files[@]} > 0 )); then
    install -Dm644 -t "$SHARE_DIR/mpv/" "${mpv_files[@]}"
fi

# 5. Desktop file → /usr/share/applications/aniclist.desktop
echo "📋 Installing desktop entry..."
install -Dm644 "$REPO_ROOT/aniclist.desktop" "$APPS_DIR/aniclist.desktop"

# 6. Icon → /usr/share/pixmaps/aniclist.png  (if present in repo)
if [[ -f "$REPO_ROOT/aniclist.png" ]]; then
    echo "📋 Installing icon..."
    install -Dm644 "$REPO_ROOT/aniclist.png" "$PIXMAPS_DIR/aniclist.png"
fi

# 7. First-run: set up user credential template if running as a real user
if [[ -z "$DESTDIR" && -n "${HOME:-}" && "$PREFIX" == "/usr" ]]; then
    USER_CFG_DIR="$HOME/.config/aniclist"
    USER_CFG_FILE="$USER_CFG_DIR/config.sh"
    if [[ ! -f "$USER_CFG_FILE" ]]; then
        echo ""
        echo "📝 Creating credential template at $USER_CFG_FILE"
        mkdir -p "$USER_CFG_DIR"
        chmod 700 "$USER_CFG_DIR"
        cat > "$USER_CFG_FILE" <<'EOF'
# AniList CLI — user credentials
# Get these from https://anilist.co/settings/developer
# Set the redirect URI in your AniList app to exactly: peace

CLIENT_ID="your_client_id_here"
CLIENT_SECRET="your_client_secret_here"
REDIRECT_URI="peace"
EOF
        chmod 600 "$USER_CFG_FILE"
        echo "   Edit $USER_CFG_FILE then run: aniclist auth"
    fi
fi

# 8. Dependency check
echo ""
echo "🔍 Checking dependencies..."
deps=(curl jq mpv ani-cli)
for dep in "${deps[@]}"; do
    command -v "$dep" >/dev/null 2>&1 || echo "  ⚠️  $dep not found"
done
if ! command -v wofi >/dev/null 2>&1 && ! command -v rofi >/dev/null 2>&1; then
    echo "  ⚠️  neither wofi nor rofi found"
fi

echo ""
echo "✅ Installation complete!"
echo "   Run 'aniclist auth' to authenticate."
