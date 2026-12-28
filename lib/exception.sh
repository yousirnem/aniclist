#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"

EXCEPTIONS_FILE="$HOME/.local/share/aniclist/data/namings-exceptions"
mkdir -p "$(dirname "$EXCEPTIONS_FILE")"
touch "$EXCEPTIONS_FILE"

# ---------------------------------------------------------------
# Subcommands: add | remove | list
# ---------------------------------------------------------------

exception_list() {
    if [[ ! -s "$EXCEPTIONS_FILE" ]]; then
        echo "No naming exceptions configured."
        return
    fi
    echo "Naming exceptions (AniList title / ID  →  ani-cli search term):"
    echo ""
    while IFS='|' read -r key val; do
        printf "  %-45s → %s\n" "$key" "$val"
    done < "$EXCEPTIONS_FILE"
}

exception_add() {
    local anilist_key="${1:-}"
    local anicli_val="${2:-}"

    # Interactive mode when args are missing
    if [[ -z "$anilist_key" ]]; then
        anilist_key=$(wofi --dmenu --prompt "AniList title or ID (key)")
        [[ -z "$anilist_key" ]] && exit 0
    fi

    if [[ -z "$anicli_val" ]]; then
        anicli_val=$(wofi --dmenu --prompt "ani-cli search term for '$anilist_key'")
        [[ -z "$anicli_val" ]] && exit 0
    fi

    # Remove any existing entry for this key first to avoid duplicates
    if [[ -s "$EXCEPTIONS_FILE" ]]; then
        local tmp
        tmp=$(mktemp)
        grep -iv "^$(printf '%s' "$anilist_key" | sed 's/[[\.*^$()+?{|]/\\&/g')|" "$EXCEPTIONS_FILE" > "$tmp" || true
        mv "$tmp" "$EXCEPTIONS_FILE"
    fi

    echo "${anilist_key}|${anicli_val}" >> "$EXCEPTIONS_FILE"
    echo "✅ Added: '$anilist_key' → '$anicli_val'"
}

exception_remove() {
    if [[ ! -s "$EXCEPTIONS_FILE" ]]; then
        echo "No exceptions to remove."
        exit 0
    fi

    local key="${1:-}"

    if [[ -z "$key" ]]; then
        # Interactive: pick from existing entries via wofi
        key=$(cat "$EXCEPTIONS_FILE" | wofi --dmenu --insensitive --prompt "Select exception to remove")
        [[ -z "$key" ]] && exit 0
        # Strip the value part if the user selected a full "key|value" line
        key="${key%%|*}"
    fi

    local tmp
    tmp=$(mktemp)
    grep -iv "^$(printf '%s' "$key" | sed 's/[[\.*^$()+?{|]/\\&/g')|" "$EXCEPTIONS_FILE" > "$tmp" || true
    mv "$tmp" "$EXCEPTIONS_FILE"
    echo "🗑 Removed exception for: '$key'"
}

# ---------------------------------------------------------------
# Dispatch — args come in as $2, $3, $4 from bin/aniclist
# ---------------------------------------------------------------
subcmd="${2:-}"

case "$subcmd" in
    add)
        exception_add "${3:-}" "${4:-}"
        ;;
    remove|rm)
        exception_remove "${3:-}"
        ;;
    list|"")
        exception_list
        ;;
    *)
        echo "Usage: aniclist exception <add|remove|list>"
        echo ""
        echo "  add [<anilist-key> <ani-cli-term>]   Map an AniList title/ID to an ani-cli search term"
        echo "  remove [<anilist-key>]               Remove an exception entry"
        echo "  list                                  Show all exceptions"
        echo ""
        echo "Examples:"
        echo "  aniclist exception add 'MASHLE: Kami Shinkakusha Kouho Senbatsu Shiken-hen' 'MASHLE:2'"
        echo "  aniclist exception add 166610 'MASHLE:2'"
        echo "  aniclist exception remove 166610"
        exit 1
        ;;
esac
