#!/usr/bin/env bash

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
_binge_stopped=0
while true; do
  # Get list of anime to binge
  query=$(get_binge_query)
  variables=$(jq -n --arg userName "$USER_ID" '{userName: $userName}')
  if ! response=$(call_api "$query" "$variables"); then
    notify -u critical "Binge fetch failed" "Check your connection or AniList status."
    exit 0
  fi

  # Parse anime list — only FINISHED anime where you're behind
  anime_list=$(echo "$response" | jq -r '
    .data.MediaListCollection.lists[]
    | select(.name == "Watching")
    | .entries[]
    | select(.media.status == "FINISHED")
    | select(.progress < (.media.episodes // 0))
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

    target_ep="$next"

    # Apply naming exceptions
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

    echo "🎬 Playing $anime episode $target_ep (Search: $search_term, Selection: $selection)"
    echo "🎬 Playing $anime episode $target_ep" >> "$LOG_FILE"

    export ANICLIST_ID="$media_id"
    export ANICLIST_EPISODE="$target_ep"
    export ANICLIST_NAME="$anime"
    export ANICLIST_BINGE_MODE="1"

    ani_args=(
      "$search_term"
      -S "$selection"
      --no-detach
      --exit-after-play
      -e "$target_ep"
    )

    echo "🚀 Command: $ANI_CLI ${ani_args[*]}"
    echo "🚀 Command: $ANI_CLI ${ani_args[*]}" >> "$LOG_FILE"

    # Run ani-cli directly — no pipe, so it blocks until mpv fully exits
    set +e
    "$ANI_CLI" "${ani_args[@]}"
    ani_exit=$?
    set -e

    echo "ani-cli exit code: $ani_exit" >> "$LOG_FILE"

    # Give mpv lua shutdown 2 seconds to write stop_binge
    sleep 2

    # Check if user quit before episode finished
    if [[ -f "$CACHE_DIR/stop_binge" ]]; then
      rm -f "$CACHE_DIR/stop_binge"
      notify-send "Binge stopped"
      echo "Binge stopped by user at $anime ep $target_ep" >> "$LOG_FILE"
      _binge_stopped=1
      break
    fi

    # Non-zero exit = playback error (title not found, no sources, etc.)
    if (( ani_exit != 0 )); then
      echo "⚠️ Playback failed for $anime ep $target_ep (exit $ani_exit)" >> "$LOG_FILE"
      notify-send "⚠️ Playback failed" "$anime ep $target_ep"
      sleep 2
      break
    fi

    # Episode finished naturally (exit 0 AND no stop_binge) — update progress
    echo "📡 Updating AniList progress: $anime ep $target_ep" >> "$LOG_FILE"
    bash "$LIB_DIR/update.sh" "$anime" "$target_ep" "$media_id"
    current="$target_ep"
  done

  [[ $_binge_stopped -eq 1 ]] && break
done
