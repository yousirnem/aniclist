#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

USER_ID=$(<"$USER_FILE")

# Check for newly released episodes based on schedule
if [[ ! -f "$NEXT_RELEASE_CHECK_FILE" ]]; then
  bash "$LIB_DIR/schedule_releases.sh"
else
  NEXT_CHECK_TS=$(<"$NEXT_RELEASE_CHECK_FILE")
  NOW_TS=$(date +%s)

  if ((NOW_TS >= NEXT_CHECK_TS)); then
    bash "$LIB_DIR/releasing.sh"
  fi
fi

# Get currently watching list
query=$(get_media_list_collection_query)
variables=$(jq -n --arg userName "$USER_ID" --arg status "CURRENT" '{userName: $userName, status: $status}')
response=$(call_api "$query" "$variables")

# Get only_airing setting
only_airing=$(get_setting "only_airing" "true")

# Filter for anime to check
if [[ "$only_airing" == "true" ]]; then
  # Only airing (RELEASING)
  watch_list=$(echo "$response" | jq -r '
    .data.MediaListCollection.lists[]
    | select(.name == "Watching")
    | .entries[]
    | select(.media.status == "RELEASING")
    | "\(.media.title.romaji)|\(.progress)|\(.media.id)"
  ')
else
  # Include all in Watching list
  watch_list=$(echo "$response" | jq -r '
    .data.MediaListCollection.lists[]
    | select(.name == "Watching")
    | .entries[]
    | "\(.media.title.romaji)|\(.progress)|\(.media.id)"
  ')
fi

[[ -z "$watch_list" ]] && {
  notify-send "No anime to watch"
}

not_released=()

play_episode() {
  local anime="$1"
  local last="$2"
  local media_id="$3"
  local next_ep=$((last + 1))

  local search_name
  search_name=$(map_name "$anime" "to_ani_cli")

  local output
  # Try with mapped name first
  echo "🎬 Playing $anime episode $next_ep" >> "$LOG_FILE"
  output=$(ani-cli "$search_name" -e "$next_ep" --no-detach --exit-after-play -S 1 2>&1 || true)

  # If it fails and the mapped name is different, try with the original name
  if { grep -q "No results found!" <<<"$output" || grep -q "Episode not released!" <<<"$output"; } && [[ "$search_name" != "$anime" ]]; then
      output=$(ani-cli "$anime" -e "$next_ep" --no-detach --exit-after-play -S 1 2>&1 || true)
  fi

  if grep -q "Episode not released!" <<<"$output" || grep -q "No results found!" <<<"$output"; then
    local next_airing_episode
    next_airing_episode=$(get_next_airing_episode "$media_id")

    if [[ -n "$next_airing_episode" && "$next_airing_episode" -eq $((last + 2)) ]]; then
      bash "$LIB_DIR/wait_for_episode.sh" "$search_name" "$next_ep" "$anime"
    else
      # Original logic for not released episodes
      local schedule_query
      schedule_query=$(get_schedule_query)
      local variables
      variables=$(jq -n --arg search "$anime" '{search: $search}')
      local schedule_response
      schedule_response=$(call_api "$schedule_query" "$variables")

      local airing_at
      airing_at=$(jq -r '.data.Media.nextAiringEpisode.airingAt // empty' <<<"$schedule_response")
      local ep_num
      ep_num=$(jq -r '.data.Media.nextAiringEpisode.episode // empty' <<<"$schedule_response")

      if [[ -n "$airing_at" ]]; then
        local now
        now=$(date +%s)
        local remaining
        remaining=$((airing_at - now))
        local date_fmt
        date_fmt=$(date -d "@$airing_at" '+%d/%m/%Y %H:%M')
        local remaining_fmt
        remaining_fmt=$(format_duration "$remaining")
        not_released+=("${anime:0:8}... [$ep_num] on $remaining_fmt")
      else
        not_released+=("$anime — Ep. $next_ep not yet available")
      fi
    fi
  fi
}

# Iterate through anime and try to play the next episode
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  IFS='|' read -r anime last media_id <<<"$line"
  play_episode "$anime" "$last" "$media_id"
done <<<"$watch_list"

# Notify about upcoming episodes
if ((${#not_released[@]})); then
  notify-send "Upcoming episodes" "$(printf "%s\n\n" "${not_released[@]}")"
fi
