#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

# Check for user authentication
if [[ ! -f "$USER_FILE" ]] || [[ ! -f "$TOKEN_FILE" ]]; then
  bash "$LIB_DIR/auth.sh" || exit 1
fi

USER_ID=$(< "$USER_FILE")

# Function to mark anime as completed
mark_completed() {
  local m_id="$1"
  local t_eps="$2"
  local mutation
  mutation=$(get_save_media_list_entry_mutation)
  local variables
  variables=$(jq -n \
    --argjson mediaId "$m_id" \
    --argjson progress "$t_eps" \
    '{mediaId: $mediaId, progress: $progress, status: "COMPLETED"}')
  call_api "$mutation" "$variables" > /dev/null
  rm -f "$CACHE_DIR/waybar_unwatched.json"
}

# Main Binge Loop (allows returning to selection)
while true; do
  # Get list of anime to binge
  query=$(get_binge_query)
  variables=$(jq -n --arg userName "$USER_ID" '{userName: $userName}')
  if ! response=$(call_api "$query" "$variables"); then
    dunstify -u critical "Binge fetch failed" "Check your connection or AniList status."
    exit 0
  fi

  # Parse anime list
  anime_list=$(echo "$response" | jq -r '
    .data.MediaListCollection.lists[]
    | select(.name == "Watching")
    | .entries[]
    | select(.media.status == "FINISHED")
    | "\(.media.title.romaji)|\(.progress)|\(.media.episodes // 0)|\(.media.id)|\(
        .media.relations.edges
        | map(select(.relationType=="SEQUEL" and (.node.status=="FINISHED" or .node.status=="RELEASING")))
        | .[0].node.title.romaji // ""
      )"
  ')

  # Exit if nothing to binge, launch planning
  [[ -z "$anime_list" ]] && {
    dunstify -u low "Nothing left to binge, launching planning..."
    source "$LIB_DIR/planning.sh"
    break
  }

  # Count items
  count=$(echo "$anime_list" | grep -c "^" || echo 0)

  # Select anime to binge
  if [[ "$count" -eq 1 ]]; then
    choice="$anime_list"
    IFS='|' read -r auto_anime _ <<< "$choice"
    echo "🎯 Auto-selecting: $auto_anime"
  else
    choice=$(printf "%s\n" "$anime_list" | rofi -dmenu -i -p "Select Anime to Binge")
  fi

  [[ -z "$choice" ]] && break
  
  # Parse choice
  IFS='|' read -r anime current total media_id sequel <<< "$choice"

  current=${current:-0}
  total=${total:-0}

  # Anime Binge Loop
  rm -f "$CACHE_DIR/stop_binge"
  while true; do
    next=$((current + 1))

    # Check if all episodes are watched
    if ((total > 0 && next > total)); then
      mark_completed "$media_id" "$total"

      # Ask to rate
      answer=$(printf "Yes\nNo" | rofi -dmenu -p "Rate this anime?")
      if [[ "$answer" == "Yes" ]]; then
        bash "$LIB_DIR/score.sh" "$media_id" "$anime"
      fi

      # Ask to continue with sequel
      if [[ -n "$sequel" ]]; then
        next_choice=$(printf "Yes\nNo" | rofi -dmenu -p "Continue with $sequel?")
        if [[ "$next_choice" == "Yes" ]]; then
           # We can't easily jump to a sequel in this loop without re-fetching
           # For now, just exit this inner loop and it will re-fetch
           break
        fi
      fi

      dunstify -u low "$anime completed"
      break
    fi

    # --- Selectable episode list ---
    search_term=$(map_name "$anime" "to_ani_cli")
    ep_list=""
    
    for ((e=next; e<=total; e++)); do
      ep_list+="Episode $e\n"
    done
    ep_list+="[Back to Anime Selection]\n[Stop Binge]"

    # Determine if we should auto-play the next episode
    AUTO_PLAY_NEXT=$(get_setting "binge_auto_play_next" "false")

    # If only one episode left or auto-play is enabled, start immediately
    if [[ "$AUTO_PLAY_NEXT" == "true" || $((total - current)) -eq 1 ]]; then
        ep_choice="Episode $next"
    else
        ep_choice=$(printf "$ep_list" | rofi -dmenu -i -p "$anime (Next: $next/$total)")
    fi

    [[ -z "$ep_choice" || "$ep_choice" == "[Stop Binge]" ]] && exit 0
    [[ "$ep_choice" == "[Back to Anime Selection]" ]] && break

    # Extract episode number
    if [[ "$ep_choice" =~ Episode\ ([0-9]+) ]]; then
        target_ep="${BASH_REMATCH[1]}"
    else
        # Fallback to next
        target_ep="$next"
    fi

    # Apply naming exceptions
    # 1. Try to map by ID
    search_term=$(map_name "$media_id" "to_ani_cli")
    
    # 2. If ID mapping returns empty (not in file), try to map by title
    if [[ -z "$search_term" ]]; then
       search_term=$(map_name "$anime" "to_ani_cli")
    fi

    # Parse selection index if provided (e.g., "Anime Name:2")
    selection="1"
    if [[ "$search_term" =~ :([0-9]+)$ ]]; then
        selection="${BASH_REMATCH[1]}"
        search_term="${search_term%:*}"
    fi

    # Play next episode with ani-cli
    echo "🎬 Playing $anime episode $target_ep (Search: $search_term, Selection: $selection)"
    echo "🎬 Playing $anime episode $target_ep" >> "$LOG_FILE"
    
    # Export metadata for MPV scripts
    export ANILIST_ID="$media_id"
    export ANILIST_EPISODE="$target_ep"
    export ANILIST_NAME="$anime"
    export ANILIST_BINGE_MODE="1"

    # Try with -S for speed and stability
    if ! ani-cli -e "$target_ep" -S "$selection" --no-detach --exit-after-play "$search_term"; then
        echo "⚠️ Failed to play episode $target_ep"
        echo "⚠️ Failed to play episode $target_ep, pausing..." >> "$LOG_FILE"
        sleep 2
        # On failure, don't update current, break inner loop to re-fetch/re-select
        break
    fi

    # Stop binge if user quits mid-episode
    if [[ -f "$CACHE_DIR/stop_binge" ]]; then
      dunstify -u low "Binge stopped"
      exit 0
    fi

    # Update current progress for next iteration
    current="$target_ep"
    
    # Optional: If multiple anime exist, should we ask again?
    # The roadmap says "If multiple -> show selection again"
    # This might mean AFTER each episode? That would be annoying.
    # I'll interpret it as "after the anime is finished or when user chooses to go back".
  done
done
