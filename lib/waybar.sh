#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

if [[ ! -f "$USER_FILE" ]] || [[ ! -f "$TOKEN_FILE" ]]; then
    echo '{"text": "󰦲", "tooltip": "AniList not authenticated", "class": "none"}'
    exit 0
fi

USER_ID=$(< "$USER_FILE")
query=$(get_unwatched_airing_query)
variables=$(jq -n --arg userName "$USER_ID" '{userName: $userName}')

WAYBAR_CACHE_FILE="$CACHE_DIR/waybar_unwatched.json"

# We suppress stderr so Waybar doesn't fail if the API call prints logs or fails (e.g. offline)
response=$(call_api "$query" "$variables" 2>/dev/null || echo "{}")

if [[ "$(echo "$response" | jq -r '.data // empty')" != "" ]]; then
    parsed_data=$(echo "$response" | jq -c '
      [
        .data.MediaListCollection.lists[].entries[]? // empty
        | select(.media.status == "RELEASING")
        | . as $entry
        | (
            if .media.nextAiringEpisode != null then
              .media.nextAiringEpisode.episode - 1
            elif .media.episodes != null then
              .media.episodes
            else
              0
            end
          ) as $total_aired
        | ($total_aired - .progress) as $available
        | select($available > 0)
        | {
            title: .media.title.romaji,
            available: $available,
            next_episode: (.progress + 1)
          }
      ]
    ')
    
    echo "$parsed_data" > "$WAYBAR_CACHE_FILE"
else
    # Fallback to cache if API fails
    parsed_data=$(cat "$WAYBAR_CACHE_FILE" 2>/dev/null || echo "[]")
fi

COUNT=$(echo "$parsed_data" | jq 'length')

if [[ "$COUNT" -eq 0 ]]; then
    echo '{"text": "󰦲", "tooltip": "No airing episodes ready to watch", "class": "none"}'
    exit 0
fi

NEXT=$(echo "$parsed_data" | jq -r '.[0]')
TITLE=$(echo "$NEXT" | jq -r '.title')
AVAILABLE=$(echo "$NEXT" | jq -r '.available')
NEXT_EP=$(echo "$NEXT" | jq -r '.next_episode')

TOOLTIP="󰕧 Ready to watch:\n"
while read -r row; do
    t=$(echo "$row" | jq -r '.title')
    a=$(echo "$row" | jq -r '.available')
    e=$(echo "$row" | jq -r '.next_episode')
    if [[ "$a" -eq 1 ]]; then
        TOOLTIP+="- $t [Ep $e]\n"
    else
        TOOLTIP+="- $t [$a eps available]\n"
    fi
done < <(echo "$parsed_data" | jq -c '.[]')

# Remove trailing \n
TOOLTIP="${TOOLTIP%\\n}"

if [[ "$AVAILABLE" -eq 1 ]]; then
    TEXT="$TITLE [Ep $NEXT_EP ready]"
else
    TEXT="$TITLE [$AVAILABLE eps available]"
fi

echo "{\"text\": \"$TEXT\", \"tooltip\": \"$TOOLTIP\", \"class\": \"airing\"}"
