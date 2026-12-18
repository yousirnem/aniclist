#!/usr/bin/env bash

## Add still watching cap 

set -euo pipefail

export LOG_SOURCE="binge"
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
    notify -u critical "Binge fetch failed" "Check your connection or AniList status."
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
      )|\(
        .media.relations.edges
        | map(select(.relationType=="SEQUEL" and (.node.status=="FINISHED" or .node.status=="RELEASING")))
        | .[0].node.id // ""
      )"
  ')

  # Exit if nothing to binge, launch planning
  [[ -z "$anime_list" ]] && {
    notify -u low "Nothing left to binge, launching planning..."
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
    choice=$(printf "%s\n" "$anime_list" | menu "Select Anime to Binge")
  fi

  [[ -z "$choice" ]] && break
  
  # Parse choice
  IFS='|' read -r anime current total media_id sequel sequel_id <<< "$choice"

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
      answer=$(printf "Yes\nNo" | menu "Rate this anime?")
      if [[ "$answer" == "Yes" ]]; then
        bash "$LIB_DIR/score.sh" "$media_id" "$anime"
      fi

      # Ask to continue with sequel
      if [[ -n "$sequel" ]]; then
        next_choice=$(printf "Yes\nNo" | menu "Continue with $sequel?")
        if [[ "$next_choice" == "Yes" ]]; then
          # Add sequel to CURRENT so the outer loop re-fetch finds it
          if [[ -n "$sequel_id" ]]; then
            local_mutation=$(get_save_media_list_entry_mutation)
            local_vars=$(jq -n --argjson mediaId "$sequel_id" '{mediaId: $mediaId, status: "CURRENT"}')
            call_api "$local_mutation" "$local_vars" > /dev/null
            notify -u low "▶ Starting $sequel"
          else
            notify -u normal "Could not find sequel ID for $sequel — add it to your list manually"
          fi
          break
        fi
      fi

      notify -u low "$anime completed"
      break
    fi

    # Automatically target the next unwatched episode
    target_ep="$next"

    # Apply naming exceptions (automated step 2)
    search_term=$(map_name "$media_id" "to_ani_cli" | tr -d '\r\n')

    if [[ -z "$search_term" || "$search_term" == "$media_id" ]]; then
      if [[ "$anime" == *": "* ]]; then
        search_term="${anime#*: }"
      else
        mapped_title=$(map_name "$anime" "to_ani_cli" | tr -d '\r\n')
        search_term="${mapped_title:-$anime}"
      fi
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
    export ANICLIST_ID="$media_id"
    export ANICLIST_EPISODE="$target_ep"
    export ANICLIST_NAME="$anime"
    export ANICLIST_BINGE_MODE="1"

    # Build ani-cli arguments cleanly as an array so multi-word titles stay intact
    ani_args=(
      "$search_term"
      -S "$selection"
      --no-detach
      --exit-after-play
      -e "$target_ep"
    )

    echo "🚀 Command: $ANI_CLI ${ani_args[*]}"
    echo "🚀 Command: $ANI_CLI ${ani_args[*]}" >> "$LOG_FILE"

    ani_tmp=$(mktemp)
    "$ANI_CLI" "${ani_args[@]}" 2>&1 | tee "$ani_tmp" || true
    ani_exit="${PIPESTATUS[0]}"
    ani_output=$(< "$ani_tmp")
    rm -f "$ani_tmp"

    # Fallback: if auto-match hits Invalid episode!, open interactive picker without -S or -e.
    if echo "$ani_output" | grep -q "Invalid episode!"; then
      echo "⚠️ Episode $target_ep invalid for '$search_term' — falling back to interactive $MENU picker" >> "$LOG_FILE"
      notify -u normal "⚠️ $anime" "Ep $target_ep not found on auto-match. Pick the show and episode $target_ep manually."

      if [[ "$MENU" == "wofi" ]]; then
        ANI_CLI_EXTERNAL_MENU=1 "$ANI_CLI" --rofi --no-detach --exit-after-play "$search_term" || true
      else
        "$ANI_CLI" --rofi --no-detach --exit-after-play "$search_term"
      fi
      ani_exit=$?
    fi

    # Catch both non-zero exit codes and ani-cli's 0-exit "No results found!" message
    if (( ani_exit != 0 )) || echo "$ani_output" | grep -qE "No results found|Nothing found"; then
      echo "⚠️ Failed to play episode $target_ep (exit $ani_exit)" >> "$LOG_FILE"
      echo "⚠️ ani-cli output: $ani_output" >> "$LOG_FILE"
      notify -u normal "⚠️ $anime" "Playback failed or no results found for '$search_term' (ep $target_ep)"
      sleep 2
      break
    fi

    # Stop binge if user quits mid-episode
    if [[ -f "$CACHE_DIR/stop_binge" ]]; then
      notify -u low "Binge stopped"
      exit 0
    fi

    # Update AniList progress directly
    echo "📡 Updating AniList progress: $anime ep $target_ep" >> "$LOG_FILE"
    bash "$LIB_DIR/update.sh" "$anime" "$target_ep" "$media_id"

    # Update current progress for next iteration
    current="$target_ep"
  done
done
