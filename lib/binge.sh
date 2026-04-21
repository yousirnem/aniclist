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

  # Exit if nothing to binge
  [[ -z "$anime_list" ]] && {
    dunstify -u low "Nothing left to binge"
    break
  }

  # Count items
  count=$(echo "$anime_list" | grep -c "^" || echo 0)

  # Select anime to binge
  if [[ "$count" -eq 1 ]]; then
    choice="$anime_list"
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
    # Create list of remaining episodes with parallel availability check
    search_term=$(map_name "$anime" "to_ani_cli")
    ep_list=""
    
    # Check next 10 episodes in parallel
    check_limit=10
    end_check=$((next + check_limit - 1))
    (( end_check > total )) && end_check=$total

    RESULTS_FILE=$(mktemp)
    trap 'rm -f "$RESULTS_FILE"' EXIT

    check_ep() {
      local ep="$1"
      if ANI_CLI_PLAYER=true ani-cli "$search_term" -e "$ep" --no-detach --exit-after-play -S 1 >/dev/null 2>&1; then
        echo "$ep|READY" >> "$RESULTS_FILE"
      else
        echo "$ep|NOT_READY" >> "$RESULTS_FILE"
      fi
    }

    echo "Checking availability for next episodes..."
    for ((e=next; e<=end_check; e++)); do
      check_ep "$e" &
    done
    wait

    # Gather results into an associative array (or just a sorted list for simple bash)
    declare -A ep_status
    while IFS='|' read -r ep status; do
      ep_status["$ep"]="$status"
    done < "$RESULTS_FILE"

    for ((e=next; e<=total; e++)); do
      if [[ -n "${ep_status[$e]:-}" ]]; then
        if [[ "${ep_status[$e]}" == "READY" ]]; then
          ep_list+="Episode $e (Ready)\n"
        else
          ep_list+="Episode $e (Not found)\n"
        fi
      else
        ep_list+="Episode $e\n"
      fi
    done
    ep_list+="[Back to Anime Selection]\n[Stop Binge]"

    # Determine if we should auto-play the next episode
    AUTO_PLAY_NEXT=$(get_setting "binge_auto_play_next" "false")

    # If only one episode left or auto-play is enabled, start immediately
    if [[ "$AUTO_PLAY_NEXT" == "true" || $((total - current)) -eq 1 ]]; then
        # Even if only one, we already checked it above
        if [[ "${ep_status[$next]:-}" == "NOT_READY" ]]; then
            dunstify "Episode $next not found on provider"
            if [[ "$AUTO_PLAY_NEXT" == "true" ]]; then
                ep_choice="[Back to Anime Selection]"
            else
                ep_choice=$(printf "$ep_list" | rofi -dmenu -i -p "$anime (Next: $next/$total)")
            fi
        else
            ep_choice="Episode $next"
        fi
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

    # Apply naming exceptions (AniList -> ani-cli)
    search_term=$(map_name "$anime" "to_ani_cli")

    # Play next episode with ani-cli
    echo "🎬 Playing $anime episode $target_ep" >> "$LOG_FILE"
    ani-cli "$search_term" \
      -e "$target_ep" \
      --no-detach \
      --exit-after-play \
      --rofi

    # Stop binge if user quits mid-episode
    if [[ -f "$CACHE_DIR/stop_binge" ]]; then
      dunstify -u low "Binge stopped"
      exit 0
    fi

    # Update current progress for next iteration
    # If we played a specific episode, we assume we watched it.
    # Note: ani-cli update script will also update AniList.
    # We set current to target_ep to continue from there.
    current="$target_ep"
    
    # Optional: If multiple anime exist, should we ask again?
    # The roadmap says "If multiple -> show selection again"
    # This might mean AFTER each episode? That would be annoying.
    # I'll interpret it as "after the anime is finished or when user chooses to go back".
  done
done
