#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

STATUS="${STATUS_FILTER:-PAUSED}"
USER_ID=$(<"$USER_FILE")

# Get list for the status
query=$(get_media_list_collection_query)
variables=$(jq -n --arg userName "$USER_ID" --arg status "$STATUS" '{userName: $userName, status: $status}')
response=$(call_api "$query" "$variables")

list=$(echo "$response" | jq -r '
  .data.MediaListCollection.lists[]
  | .entries[]
  | "\(.media.id)|\(.media.title.romaji)|\(.progress)"
')

if [[ -z "$list" ]]; then
  dunstify -u low "No anime in $STATUS list"
  exit 0
fi

menu_options=""
while IFS='|' read -r media_id title progress; do
  menu_options+="$media_id: $title (Progress: $progress)\n"
done <<< "$list"
menu_options+="Exit"

choice=$(echo -e "$menu_options" | wofi --dmenu --insensitive --prompt "Select anime to move to WATCHING")

if [[ -z "$choice" || "$choice" == "Exit" ]]; then
  exit 0
fi

if [[ "$choice" =~ ^([0-9]+): ]]; then
  m_id="${BASH_REMATCH[1]}"
  title="${choice#*: }"
  title="${title% (Progress:*}"
  
  mutation=$(get_save_media_list_entry_mutation)
  variables=$(jq -n --argjson mediaId "$m_id" '{mediaId: $mediaId, status: "CURRENT"}')
  call_api "$mutation" "$variables" > /dev/null
  dunstify -u low "✅ $title moved to Watching"
  rm -f "$CACHE_DIR/waybar_unwatched.json"
fi
