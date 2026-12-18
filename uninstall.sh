#!/usr/bin/env bash
# uninstall.sh — remove files installed by install.sh
set -euo pipefail

: "${DESTDIR:=}"
: "${PREFIX:=/usr}"

PURGE_USER_DATA=false
for arg in "$@"; do
    case "$arg" in
        --purge|--purge-user-data)
            PURGE_USER_DATA=true
            ;;
        -h|--help)
            cat <<EOF
Usage: $(basename "$0") [--purge]

Removes files installed into:
  \${DESTDIR}\${PREFIX}/bin/aniclist
  \${DESTDIR}\${PREFIX}/share/aniclist/
  \${DESTDIR}\${PREFIX}/share/applications/anilist.desktop
  \${DESTDIR}\${PREFIX}/share/pixmaps/anilist.png

Options:
  --purge   Also remove ~/.config/aniclist and ~/.local/share/aniclist
EOF
            exit 0
            ;;
        *)
            echo "❌ Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

BIN_FILE="${DESTDIR}${PREFIX}/bin/aniclist"
SHARE_DIR="${DESTDIR}${PREFIX}/share/aniclist"
PIXMAPS_FILE="${DESTDIR}${PREFIX}/share/pixmaps/anilist.png"
APPS_FILE="${DESTDIR}${PREFIX}/share/applications/anilist.desktop"
APPS_DIR="${DESTDIR}${PREFIX}/share/applications"

echo "🗑️  Uninstalling anilist-cli"
echo "   PREFIX=$PREFIX  DESTDIR=${DESTDIR:-<none>}  PURGE_USER_DATA=$PURGE_USER_DATA"

# 1. Remove binary and shared files
rm -f "$BIN_FILE" "$PIXMAPS_FILE" "$APPS_FILE"
rm -rf "$SHARE_DIR"

# 2. Refresh desktop database if present
if [[ -d "$APPS_DIR" ]] && command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
fi

# 3. Optionally remove user config, tokens, cache, and logs
if [[ "$PURGE_USER_DATA" == true && -n "${HOME:-}" ]]; then
    echo "🧹 Removing user config and data directories..."
    rm -rf "$HOME/.config/aniclist" "$HOME/.local/share/aniclist"
fi

echo "✅ Uninstall complete!"
if [[ "$PURGE_USER_DATA" == false && -n "${HOME:-}" ]]; then
    echo "   User data preserved (pass --purge to remove ~/.config/aniclist and ~/.local/share/aniclist)."
fi

