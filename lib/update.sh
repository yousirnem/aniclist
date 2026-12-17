#!/usr/bin/env bash
set -uo pipefail

LOG="$HOME/.local/share/anilist/logs/update-debug.log"
mkdir -p "$(dirname "$LOG")"
exec >> "$LOG" 2>&1
echo "---- $(date) ----"

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$LIB_DIR/utils.sh"
source "$LIB_DIR/api.sh"

# Input arguments
NAME="$1"
EPISODE="$2"
PROVIDED_ID="${3:-}"

[[ -z "$NAME" && -z "$PROVIDED_ID" ]] && exit 1
[[ -z "$EPISODE" ]] && exit 1

# Check for user authentication
if [[ ! -f "$TOKEN_FILE" ]]; then
  bash "$LIB_DIR/auth.sh" || exit 1
fi

if [[ -n "$PROVIDED_ID" ]]; then
  echo "Using provided ID: $PROVIDED_ID"
  query=$(get_media_by_id_query)
  variables=$(jq -n --argjson id "$PROVIDED_ID" '{id: $id}')
  response=$(call_api "$query" "$variables")
  match=$(echo "$response" | jq -r '.data.Media // empty')
else
  # Apply naming exceptions
  NAME=$(map_name "$NAME" "to_anilist")
  echo "Searching for name: $NAME"
  query=$(get_search_query)
  variables=$(jq -n --arg search "$NAME" '{search: $search}')
  response=$(call_api "$query" "$variables")
  match=$(echo "$response" | jq -r '.data.Page.media[0] // empty')
fi

[[ -z "$match" || "$match" == "null" ]] && notify "❌ ${NAME:-$PROVIDED_ID} not found" && exit 1

# Parse match data
media_id=$(jq -r '.id' <<< "$match")
title=$(jq -r '.title.romaji' <<< "$match")
entry_id=$(jq -r '.mediaListEntry.id // "null"' <<< "$match")
progress=$(jq -r '.mediaListEntry.progress // 0' <<< "$match")

echo "Current progress for $title ($media_id): $progress. Watched episode: $EPISODE"

# Smart progress update
if (( EPISODE <= progress )); then
  echo "Already watched episode $EPISODE (progress is $progress). Skipping update."
  exit 0
fi

new_progress="$EPISODE"

# Update progress on AniList
mutation=$(get_save_media_list_entry_mutation)
variables=$(jq -n \
  --argjson id "$entry_id" \
  --argjson mediaId "$media_id" \
  --argjson progress "$new_progress" \
  '{id: $id, mediaId: $mediaId, progress: $progress, status: "CURRENT"}')

update=$(call_api "$mutation" "$variables")

# Notify user of the result
if echo "$update" | jq -e '.data.SaveMediaListEntry' > /dev/null; then
  notify "✅ $title → Ep. $new_progress"
  # Invalidate Waybar cache
  rm -f "$CACHE_DIR/waybar_unwatched.json"
else
  notify "❌ Error updating $title"
fi
