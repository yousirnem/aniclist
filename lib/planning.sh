#!/usr/bin/env bash
set -euo pipefail

export LOG_SOURCE="planning"
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

# Check for user authentication
if [[ ! -f "$USER_FILE" ]] || [[ ! -f "$TOKEN_FILE" ]]; then
  bash "$LIB_DIR/auth.sh" || exit 1
fi

USERNAME=$(< "$USER_FILE") # AniList username

# Choose between Serie, Movie and Random
choice=$(printf "Serie\nMovie\nRandom" | wofi --dmenu --insensitive --prompt "Choose")
[[ -z "$choice" ]] && exit 0

notify -u low "Looking Planning List..."

# Get planning list
query=$(get_media_list_collection_query)
variables=$(jq -n --arg userName "$USERNAME" '{userName: $userName, status: "PLANNING"}')
response=$(call_api "$query" "$variables")

# Get min_score from settings
min_score=$(get_setting "min_score" "0")

# Handle series
if [[ "$choice" == "Serie" ]]; then
  list=$(echo "$response" | jq -r --argjson min_score "$min_score" '
    .data.MediaListCollection.lists[]
    | .entries[]
    | select(.media.format != "MOVIE" and .media.status != "NOT_YET_RELEASED")
    | select(.media.averageScore >= $min_score)
    | "\(.media.title.romaji)|\(.media.id)"
  ')

  [[ -z "$list" ]] && notify -u low "Nothing in Planning (min score: $min_score)" && exit 0

  selection=$(printf '%s\n' "$list" | wofi --dmenu --insensitive --prompt "Serie")
  [[ -z "$selection" ]] && exit 0
  
  anime_name="${selection%%|*}"
  media_id="${selection##*|}"

# Handle movies
elif [[ "$choice" == "Movie" ]]; then
  list=$(echo "$response" | jq -r --argjson min_score "$min_score" '
    .data.MediaListCollection.lists[]
    | .entries[]
    | select(.media.format == "MOVIE" and .media.status != "NOT_YET_RELEASED")
    | select(.media.averageScore >= $min_score)
    | "\(.media.title.romaji)|\(.media.id)"
  ')

  [[ -z "$list" ]] && notify -u low "No Movie in Planning (min score: $min_score)" && exit 0

  selection=$(printf '%s\n' "$list" | wofi --dmenu --insensitive --prompt "Movie")
  [[ -z "$selection" ]] && exit 0
  
  anime_name="${selection%%|*}"
  media_id="${selection##*|}"

# Handle Random
else
  list=$(echo "$response" | jq -r --argjson min_score "$min_score" '
    .data.MediaListCollection.lists[]
    | .entries[]
    | select(.media.status != "NOT_YET_RELEASED")
    | select(.media.averageScore >= $min_score)
    | "\(.media.title.romaji)|\(.media.id)"
  ')

  [[ -z "$list" ]] && notify -u low "Nothing in Planning" && exit 0

  selection=$(printf '%s\n' "$list" | shuf -n 1)
  [[ -z "$selection" ]] && exit 0

  anime_name="${selection%%|*}"
  media_id="${selection##*|}"
  notify -u low "🎲 Random: $anime_name"
fi

# Apply naming exceptions (AniList -> ani-cli)
search_name=$(map_name "$anime_name" "to_ani_cli")

notify -u low "▶️ $anime_name"

if [[ "$choice" == "Movie" ]]; then
  ani-cli "$search_name" --no-detach --exit-after-play -S 1
else
  ani-cli "$search_name" --dmenu --no-detach --exit-after-play
fi

# Move from planning to watching AFTER playback
mutation=$(get_save_media_list_entry_mutation)
variables=$(jq -n --argjson mediaId "$media_id" '{mediaId: $mediaId, status: "CURRENT"}')
update=$(call_api "$mutation" "$variables")

notify -u low "✅ $anime_name → Watching"
rm -f "$CACHE_DIR/waybar_unwatched.json"
