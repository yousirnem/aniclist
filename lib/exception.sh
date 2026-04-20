#!/usr/bin/env bash
set -euo pipefail

EXCEPTIONS_FILE="$HOME/.local/share/anilist/data/namings-exceptions"

case "${2:-}" in
    add)
        if [[ -z "${3:-}" || -z "${4:-}" ]]; then
            echo "Usage: anilist exception add \"AniList Title\" \"Local/ani-cli Name\""
            exit 1
        fi
        echo "$3|$4" >> "$EXCEPTIONS_FILE"
        echo "✅ Added exception: $3 -> $4"
        ;;
    list)
        if [[ ! -f "$EXCEPTIONS_FILE" ]]; then
            echo "No exceptions found."
        else
            cat "$EXCEPTIONS_FILE"
        fi
        ;;
    remove)
        if [[ -z "${3:-}" ]]; then
            echo "Usage: anilist exception remove \"AniList Title\""
            exit 1
        fi
        sed -i "/^$3|/d" "$EXCEPTIONS_FILE"
        echo "✅ Removed exception for: $3"
        ;;
    *)
        echo "Usage: anilist exception {add|list|remove}"
        echo "  add \"AniList Title\" \"Local Name\""
        echo "  list"
        echo "  remove \"AniList Title\""
        ;;
esac
