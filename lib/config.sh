#!/usr/bin/env bash

# ---------------------------------------------------------------------------
# User config file: $HOME/.config/anilist/config.sh
# Users must create this file and set CLIENT_ID, CLIENT_SECRET, and
# REDIRECT_URI (the value you put in your AniList app settings).
# Template is printed on first run if the file is missing.
# ---------------------------------------------------------------------------
USER_CONFIG_FILE="$HOME/.config/anilist/config.sh"

# Load user credentials if the file exists; otherwise the values stay unset
# so that auth.sh can detect and prompt the user.
if [[ -f "$USER_CONFIG_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$USER_CONFIG_FILE"
fi

# Allow individual overrides via environment variables
CLIENT_ID="${ANILIST_CLIENT_ID:-${CLIENT_ID:-}}"
CLIENT_SECRET="${ANILIST_CLIENT_SECRET:-${CLIENT_SECRET:-}}"
REDIRECT_URI="${ANILIST_REDIRECT_URI:-${REDIRECT_URI:-}}"

# ---------------------------------------------------------------------------
# User data paths — always inside $HOME
# ---------------------------------------------------------------------------
DATA_DIR="$HOME/.local/share/anilist/data"
CACHE_DIR="$HOME/.cache/anilist"
LOGS_DIR="$HOME/.local/share/anilist/logs"

# ---------------------------------------------------------------------------
# Library location — set by the caller (bin/anilist) or detected here
# ---------------------------------------------------------------------------
# When installed via PKGBUILD: LIB_DIR=/usr/share/anilist/lib
# When running from the repo: LIB_DIR=<repo>/lib (set by bin/anilist before sourcing)
: "${LIB_DIR:=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
MPV_SCRIPTS_DIR="/usr/share/anilist/mpv"

# ---------------------------------------------------------------------------
# External tools
# ---------------------------------------------------------------------------
ANI_CLI="ani-cli"
ANI_SKIP="ani-skip"
MPV="mpv"
MENU="${MENU:-wofi}"

# Generic menu wrapper (supports wofi and rofi)
menu() {
    local prompt="${1:-Select}"
    case "$MENU" in
        wofi)
            wofi --dmenu --insensitive --prompt "$prompt"
            ;;
        rofi)
            rofi -dmenu -i -p "$prompt"
            ;;
        *)
            "$MENU" --dmenu --prompt "$prompt"
            ;;
    esac
}

# ---------------------------------------------------------------------------
# AniList API
# ---------------------------------------------------------------------------
API="https://graphql.anilist.co"
TOKEN_FILE="$DATA_DIR/anilist-token"
USER_FILE="$DATA_DIR/anilist-user"
SETTINGS_FILE="$DATA_DIR/settings.json"
LOG_FILE="$LOGS_DIR/anilist.log"
NEXT_RELEASE_CHECK_FILE="$CACHE_DIR/next_release_check.ts"
AIRING_DATA_CACHE_FILE="$CACHE_DIR/airing_data.json"

# ---------------------------------------------------------------------------
# Settings helpers
# ---------------------------------------------------------------------------
get_setting() {
    local key="$1"
    local default="${2:-}"
    if [[ -f "$SETTINGS_FILE" ]]; then
        local value
        value=$(jq -r ".$key" "$SETTINGS_FILE")
        if [[ "$value" == "null" ]]; then
            echo "$default"
        else
            echo "$value"
        fi
    else
        echo "$default"
    fi
}

set_setting() {
    local key="$1"
    local value="$2"
    mkdir -p "$DATA_DIR"
    if [[ ! -f "$SETTINGS_FILE" ]]; then
        echo "{}" > "$SETTINGS_FILE"
    fi
    local tmp_file
    tmp_file=$(mktemp)
    jq --arg key "$key" --arg value "$value" '.[$key] = $value' "$SETTINGS_FILE" > "$tmp_file" \
        && mv "$tmp_file" "$SETTINGS_FILE"
}
