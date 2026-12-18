#!/usr/bin/env bash
# sync-dev.sh — pull live edited files back into the repo for committing.
# Only useful during local development (install.sh → edit in place → sync back).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Installed locations (matches install.sh system paths)
SYSTEM_BIN="/usr/bin/aniclist"
SYSTEM_LIB="/usr/share/aniclist/lib"
SYSTEM_MPV="/usr/share/aniclist/mpv"
SYSTEM_DESKTOP="/usr/share/applications/aniclist.desktop"

# Local-user fallbacks (dev install via install.sh without root)
LOCAL_BIN="$HOME/.local/bin/aniclist"
LOCAL_LIB="$HOME/.local/share/aniclist/lib"
LOCAL_MPV="$HOME/.config/mpv/scripts"
LOCAL_DESKTOP="$HOME/.local/share/applications/aniclist.desktop"

echo "🔄 Syncing live files back to $REPO_ROOT..."
mkdir -p "$REPO_ROOT/bin" "$REPO_ROOT/lib" "$REPO_ROOT/mpv"

# Main executable
for src in "$SYSTEM_BIN" "$LOCAL_BIN"; do
    if [[ -e "$src" ]]; then
        cp -fL "$src" "$REPO_ROOT/bin/aniclist"
        echo "  bin/aniclist ← $src"
        break
    fi
done

# Library scripts
for dir in "$SYSTEM_LIB" "$LOCAL_LIB"; do
    if [[ -d "$dir" ]]; then
        shopt -s nullglob
        files=("$dir/"*.sh "$dir/"*.py)
        shopt -u nullglob
        (( ${#files[@]} > 0 )) && cp -f "${files[@]}" "$REPO_ROOT/lib/"
        echo "  lib/ ← $dir"
        break
    fi
done

# MPV Lua scripts
for dir in "$SYSTEM_MPV" "$LOCAL_MPV"; do
    if [[ -d "$dir" ]]; then
        shopt -s nullglob
        files=("$dir/"*.lua)
        shopt -u nullglob
        (( ${#files[@]} > 0 )) && cp -f "${files[@]}" "$REPO_ROOT/mpv/"
        echo "  mpv/ ← $dir"
        break
    fi
done

# Desktop file — system version already has correct /usr/bin paths; just copy
for src in "$SYSTEM_DESKTOP" "$LOCAL_DESKTOP"; do
    if [[ -f "$src" ]]; then
        cp -f "$src" "$REPO_ROOT/aniclist.desktop"
        echo "  aniclist.desktop ← $src"
        break
    fi
done

echo "✅ Sync complete. Check 'git diff' before committing."
