#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

# User-specific cache for final result (e.g., for waybar)
CACHE_DIR_WIDGET="$HOME/.cache/aniclist"
CACHE_FILE_WIDGET="$CACHE_DIR_WIDGET/next_episode.json"
mkdir -p "$CACHE_DIR_WIDGET"

USER_ID=$(<"$USER_FILE")
NOW=$(date +%s)

# Ensure cache directory exists (from config.sh)
mkdir -p "$(dirname "$AIRING_DATA_CACHE_FILE")"

RE_FETCH=false

if [[ ! -f "$AIRING_DATA_CACHE_FILE" ]]; then
    RE_FETCH=true
else
    # Check if cache is older than 6 hours
    CACHE_TIME=$(stat -c %Y "$AIRING_DATA_CACHE_FILE")
    if (( NOW - CACHE_TIME > 21600 )); then
        RE_FETCH=true
    # Check if any episode has already aired
    elif jq -e --argjson now "$NOW" 'any(.[]; .airing_at <= $now)' "$AIRING_DATA_CACHE_FILE" >/dev/null; then
        RE_FETCH=true
    fi
fi

if [[ "$RE_FETCH" == "true" ]]; then
    query=$(get_media_list_collection_query)
    variables=$(jq -n --arg userName "$USER_ID" --arg status "CURRENT" '{userName: $userName, status: $status}')
    response=$(call_api "$query" "$variables")

    # Extract all releasing anime with upcoming episodes
    airing_data=$(jq -c '
      .data.MediaListCollection.lists[]
      | select(.name == "Watching")
      | .entries[]
      | select(.media.status == "RELEASING")
      | select(.media.nextAiringEpisode.airingAt != null)
      | {
          anime: .media.title.romaji,
          episode: .media.nextAiringEpisode.episode,
          airing_at: .media.nextAiringEpisode.airingAt
        }
    ' <<<"$response" | jq -s '.')

    echo "$airing_data" > "$AIRING_DATA_CACHE_FILE"
else
    airing_data=$(<"$AIRING_DATA_CACHE_FILE")
fi

# Find the closest upcoming episode
closest=$(jq -r --argjson now "$NOW" '
  .
  | map(select(.airing_at > $now))
  | sort_by(.airing_at)
  | .[0]
' <<<"$airing_data")

if [[ "$closest" == "null" || -z "$closest" ]]; then
    # If no upcoming episodes in cache but we didn't re-fetch, maybe try one last time?
    # Actually, if we already re-fetched and it's still null, then it's null.
    [[ "$RE_FETCH" == "false" ]] && {
        # Optional: could trigger a background fetch here or just wait for TTL
        :
    }
    exit 0
fi

airing_at=$(jq -r '.airing_at' <<<"$closest")
date_fmt=$(date -d "@$airing_at" '+%d/%m/%Y %H:%M')
remaining=$((airing_at - NOW))

final=$(jq --arg date "$date_fmt" --argjson rem "$remaining" '. + { date: $date, remaining: $rem }' <<<"$closest")

echo "$final" > "$CACHE_FILE_WIDGET"
# Also output to stdout for convenience if called manually
echo "$final"
