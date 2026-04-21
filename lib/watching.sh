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

# Filter for anime list with enriched data
# Output format: title|progress|media_id|next_ep_num|airing_at
if [[ "$only_airing" == "true" ]]; then
  watch_list=$(echo "$response" | jq -r '
    .data.MediaListCollection.lists[]
    | select(.name == "Watching")
    | .entries[]
    | select(.media.status == "RELEASING")
    | "\(.media.title.romaji)|\(.progress)|\(.media.id)|\(.media.nextAiringEpisode.episode // "null")|\(.media.nextAiringEpisode.airingAt // "null")"
  ')
else
  watch_list=$(echo "$response" | jq -r '
    .data.MediaListCollection.lists[]
    | select(.name == "Watching")
    | .entries[]
    | "\(.media.title.romaji)|\(.progress)|\(.media.id)|\(.media.nextAiringEpisode.episode // "null")|\(.media.nextAiringEpisode.airingAt // "null")"
  ')
fi

[[ -z "$watch_list" ]] && {
  notify-send "No anime to watch"
  exit 0
}

not_released=()
to_check=()
now=$(date +%s)
one_day_later=$((now + 86400))

# 1. Pre-filtering Logic
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  IFS='|' read -r anime last media_id next_ep_num airing_at <<<"$line"
  
  target_ep=$((last + 1))
  
  # Determine if we should check it
  if [[ "$next_ep_num" == "null" || "$target_ep" -lt "$next_ep_num" ]]; then
    # Episode already aired (either it's a finished show or we are behind)
    to_check+=("$line")
  elif [[ "$target_ep" == "$next_ep_num" ]]; then
    if [[ "$airing_at" != "null" ]]; then
      if (( airing_at <= one_day_later )); then
        # Airing today or already passed
        to_check+=("$line")
      else
        # Airing later than 24h
        remaining=$((airing_at - now))
        remaining_fmt=$(format_duration "$remaining")
        not_released+=("$airing_at|${anime:0:15}... [$next_ep_num] in $remaining_fmt")
      fi
    else
      # Releasing but no next episode data? Rare but possible.
      to_check+=("$line")
    fi
  fi
done <<<"$watch_list"

# 2. Parallel Scan
RESULTS_FILE=$(mktemp)
trap 'rm -f "$RESULTS_FILE"' EXIT

check_availability() {
  local anime="$1"
  local last="$2"
  local media_id="$3"
  local next_ep_num="$4"
  local airing_at="$5"
  local target_ep=$((last + 1))
  local search_name
  search_name=$(map_name "$anime" "to_ani_cli")

  # Parallel check using dummy player
  if ANI_CLI_PLAYER=true ani-cli "$search_name" -e "$target_ep" --no-detach --exit-after-play -S 1 >/dev/null 2>&1; then
      echo "READY|$anime|$last|$media_id|$target_ep|$search_name" >> "$RESULTS_FILE"
  else
      # Try with original name if mapped name failed
      if [[ "$search_name" != "$anime" ]] && ANI_CLI_PLAYER=true ani-cli "$anime" -e "$target_ep" --no-detach --exit-after-play -S 1 >/dev/null 2>&1; then
          echo "READY|$anime|$last|$media_id|$target_ep|$anime" >> "$RESULTS_FILE"
      else
          echo "NOT_READY|$anime|$last|$media_id|$target_ep|$search_name|$airing_at" >> "$RESULTS_FILE"
      fi
  fi
}

if ((${#to_check[@]} > 0)); then
  echo "Checking availability for ${#to_check[@]} anime..."
  for entry in "${to_check[@]}"; do
    IFS='|' read -r anime last media_id next_ep_num airing_at <<<"$entry"
    check_availability "$anime" "$last" "$media_id" "$next_ep_num" "$airing_at" &
  done
  wait
fi

# 3. Process Results
ready_list=()

while IFS= read -r result; do
  [[ -z "$result" ]] && continue
  IFS='|' read -r status anime last media_id target_ep search_name extra <<<"$result"

  if [[ "$status" == "READY" ]]; then
    ready_list+=("$anime|$last|$media_id|$target_ep|$search_name")
  else
    airing_at="$extra"
    if [[ "$airing_at" != "null" && "$airing_at" != "" ]]; then
        remaining=$((airing_at - now))
        if (( remaining > 0 )); then
          remaining_fmt=$(format_duration "$remaining")
          not_released+=("$airing_at|${anime:0:15}... [$target_ep] in $remaining_fmt")
          # Run wait script in background if it airs very soon
          if (( remaining < 3600 )); then
             bash "$LIB_DIR/wait_for_episode.sh" "$search_name" "$target_ep" "$anime" &
          fi
        else
          not_released+=("0|${anime:0:15}... [$target_ep] not yet on provider")
        fi
    else
        not_released+=("9999999999|$anime — Ep. $target_ep not found")
    fi
  fi
done < "$RESULTS_FILE"

# 4. Interactive Rofi Menu Loop
while ((${#ready_list[@]} > 0)); do
  # Create menu options
  menu_options=""
  for i in "${!ready_list[@]}"; do
    IFS='|' read -r anime last media_id target_ep search_name <<<"${ready_list[$i]}"
    menu_options+="$i: $anime (Episode $target_ep)\n"
  done
  menu_options+="Exit"

  choice=$(echo -e "$menu_options" | rofi -dmenu -i -p "Select Episode to Watch")

  if [[ -z "$choice" || "$choice" == "Exit" ]]; then
    break
  fi

  # Extract index
  if [[ "$choice" =~ ^([0-9]+): ]]; then
    idx="${BASH_REMATCH[1]}"
    IFS='|' read -r anime last media_id target_ep search_name <<<"${ready_list[$idx]}"
    
    echo "🎬 Playing $anime episode $target_ep" >> "$LOG_FILE"
    ani-cli "$search_name" -e "$target_ep" --no-detach --exit-after-play -S 1
    
    # Remove from ready list after watching
    unset 'ready_list[$idx]'
    # Re-index array
    ready_list=("${ready_list[@]}")
  else
    break
  fi
done

# 5. Notify about upcoming episodes (sorted by time)
if ((${#not_released[@]} > 0)); then
  sorted_not_released=$(printf "%s\n" "${not_released[@]}" | sort -n | cut -d'|' -f2-)
  notify-send "Upcoming episodes" "$sorted_not_released"
fi
