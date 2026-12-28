#!/usr/bin/env bash
set -euo pipefail

export LOG_SOURCE="watching"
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
variables=$(jq -n --arg userName "$USER_ID" --arg status "CURRENT" '{userName: $userName, status:$status}')
response=$(call_api "$query" "$variables")

# Get only_airing setting
only_airing="true"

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

# Debug: show what was fetched
echo "DEBUG: Fetched anime from AniList (only_airing=$only_airing):"
echo "$watch_list" | while IFS="|" read -r title progress media_id next_ep airing; do
  echo "  - $title (progress: $progress, next_ep: $next_ep)"
done
echo ""

[[ -z "$watch_list" ]] && {
  notify-send "No anime to watch"
  exit 0
}

not_released=()
to_check=()
now=$(date +%s)
buffer_seconds=$((2 * 3600)) # 2-hour grace period after airing_at (adjust as needed)
cutoff=$((now - buffer_seconds))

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
      if (( airing_at <= cutoff )); then
        # Aired at least buffer_seconds ago
        to_check+=("$line")
      else
        # Either not aired yet or still inside the post-airing buffer
        remaining=$((airing_at - now))
        if (( remaining > 0 )); then
          remaining_fmt=$(format_duration "$remaining")
          not_released+=("$airing_at|${anime:0:15}... [$next_ep_num] in$remaining_fmt")
        else
          ready_in=$((airing_at + buffer_seconds - now))
          ready_fmt=$(format_duration "$ready_in")
          not_released+=("$((airing_at + buffer_seconds))|${anime:0:15}... [$next_ep_num] (buffer:$ready_fmt)")
        fi
      fi
    else
      # Releasing but no next episode data? Rare but possible.
      to_check+=("$line")
    fi
  fi
done <<<"$watch_list"

# 2. Prepare Ready List
ready_list=()
for entry in "${to_check[@]}"; do
  IFS='|' read -r anime last media_id next_ep_num airing_at <<<"$entry"
  target_ep=$((last + 1))

  # Try ID first, then Title
  search_name=$(map_name "$media_id" "to_ani_cli")
  if [[ -z "$search_name" ]]; then
    search_name=$(map_name "$anime" "to_ani_cli")
  fi

  ready_list+=("$anime|$last|$media_id|$target_ep|$search_name")
done

# Helper to play a ready_list entry by index
# Fallback order: current search_name -> AniList English title (API) -> Rofi manual exception
play_entry() {
  local idx="$1"
  local anime last media_id target_ep search_name selection search_term
  local tried_english=false english_title=""
  IFS='|' read -r anime last media_id target_ep search_name <<<"${ready_list[$idx]}"

  echo "Playing $anime episode $target_ep" >> "$LOG_FILE"
  export ANICLIST_ID="$media_id"
  export ANICLIST_EPISODE="$target_ep"
  export ANICLIST_NAME="$anime"

  while true; do
    # Parse selection index if provided (e.g., "Anime Name:2")
    selection="1"
    search_term="$search_name"
    if [[ "$search_term" =~ :([0-9]+)$ ]]; then
      selection="${BASH_REMATCH[1]}"
      search_term="${search_term%:*}"
    fi

    if ani-cli "$search_term" -e "$target_ep" --no-detach --exit-after-play -S "$selection"; then
      unset 'ready_list[$idx]'
      ready_list=("${ready_list[@]}")
      rm -f "$CACHE_DIR/waybar_unwatched.json"
      return 0
    fi

    # 1st fallback: fetch English title from AniList API once and retry automatically
    if [[ "$tried_english" == "false" ]]; then
      tried_english=true
      english_title=$(get_english_title "$media_id")

      if [[ -n "$english_title" && "$english_title" != "$search_term" ]]; then
        notify-send "Retrying with English title" "$anime → $english_title"
        search_name="$english_title"
        continue
      fi
    fi

    # 2nd fallback: both failed -> ask user via rofi to add/update a naming exception
    local choice
    choice=$(printf "Add Exception & Retry\nSkip\n" | rofi -dmenu -i -p "Not found: $search_term")
    [[ "$choice" != "Add Exception & Retry" ]] && return 1

    local new_term
    new_term=$(rofi -dmenu -lines 0 -p "ani-cli term (or term:index) for '$anime'")
    [[ -z "$new_term" ]] && return 1

    anilist exception add "$media_id" "$new_term"
    notify-send "Exception saved" "$anime → $new_term"
    search_name="$new_term"
  done
}
# 3. Auto-pick when only 1 anime is ready, otherwise open Rofi menu
if ((${#ready_list[@]} == 1)); then
  IFS='|' read -r single_anime _ _ single_ep _ <<<"${ready_list[0]}"
  notify-send "Auto-playing" "$single_anime — Episode$single_ep"
  play_entry 0
else
  while ((${#ready_list[@]} > 0)); do
    # Create menu options
    menu_options=""
    for i in "${!ready_list[@]}"; do
      IFS='|' read -r anime last media_id target_ep search_name <<<"${ready_list[$i]}"
      menu_options+="$i: $anime (Episode$target_ep)\n"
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

      action=$(printf "Play\nPause\nDrop" | rofi -dmenu -p "$anime")

      case "$action" in
        Play)
          play_entry "$idx"
          ;;
        Pause)
          mutation=$(get_save_media_list_entry_mutation)
          variables=$(jq -n --argjson mediaId "$media_id" '{mediaId: $mediaId, status: "PAUSED"}')
          call_api "$mutation" "$variables" > /dev/null
          notify -u low "$anime paused"
          rm -f "$CACHE_DIR/waybar_unwatched.json"
          unset 'ready_list[$idx]'
          ready_list=("${ready_list[@]}")
          ;;
        Drop)
          mutation=$(get_save_media_list_entry_mutation)
          variables=$(jq -n --argjson mediaId "$media_id" '{mediaId: $mediaId, status: "DROPPED"}')
          call_api "$mutation" "$variables" > /dev/null
          notify -u low "$anime dropped"
          rm -f "$CACHE_DIR/waybar_unwatched.json"
          unset 'ready_list[$idx]'
          ready_list=("${ready_list[@]}")
          ;;
      esac
    else
      break
    fi
  done
fi

# 5. Notify about upcoming episodes (sorted by time)
if ((${#not_released[@]} > 0)); then
  sorted_not_released=$(printf "\%s\n" "${not_released[@]}" | sort -n | cut -d'|' -f2-)
  notify-send "Upcoming episodes" "$sorted_not_released"
fi
