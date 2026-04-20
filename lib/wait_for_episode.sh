#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

main() {
  local title="$1"
  local episode="$2"
  local original_title="${3:-$title}"

  echo "Checking for episode availability" "Anime: $title Episode: $episode"

  while true; do
    if ani-cli -e "$episode" "$title"; then
      break
    fi
    
    # If alias failed, try original title
    if [[ "$title" != "$original_title" ]]; then
       if ani-cli -e "$episode" "$original_title"; then
         break
       fi
    fi

    dunstify "Episode not available yet" "Will retry in 10 minutes..."
    sleep 600
    dunstify "Retrying now..."
  done
}

main "$@"
