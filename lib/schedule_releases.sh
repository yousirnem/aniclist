#!/usr/bin/env bash
set -euo pipefail

export LOG_SOURCE="schedule_releases"
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

if [[ ! -f "$USER_FILE" ]] || [[ ! -f "$TOKEN_FILE" ]]; then
    bash "$LIB_DIR/auth.sh" || exit 1
fi

USER_ID=$(< "$USER_FILE")
NOW_TS=$(date +%s)

# Get all airing anime from PLANNING and CURRENT lists
query=$(get_schedule_check_query)
variables=$(jq -n --arg userName "$USER_ID" '{userName: $userName}')
response=$(call_api "$query" "$variables")

# Parse upcoming releases
upcoming_releases=$(echo "$response" | jq -c '
    [
      .data.MediaListCollection.lists[].entries[].media
      | select(.nextAiringEpisode != null)
      | {
          id: .id,
          title: .title.romaji,
          episode: .nextAiringEpisode.episode,
          airingAt: .nextAiringEpisode.airingAt
        }
      | select(.airingAt > '$NOW_TS')
    ] | sort_by(.airingAt)
')

# Save all upcoming data
echo "$upcoming_releases" > "$AIRING_DATA_CACHE_FILE"

# Find the earliest upcoming airing time
next_airing_ts=$(echo "$upcoming_releases" | jq -r '.[0].airingAt // empty')

# If no upcoming releases are found, schedule the next check for 1 day from now
if [[ -z "$next_airing_ts" ]]; then
    next_airing_ts=$((NOW_TS + 86400)) # 24 hours in seconds
fi

# Save the next check timestamp to the cache file
echo "$next_airing_ts" > "$NEXT_RELEASE_CHECK_FILE"
echo "Next release check scheduled for: $(date -d "@$next_airing_ts")" >> "$LOG_FILE"
