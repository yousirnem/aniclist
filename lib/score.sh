#!/usr/bin/env bash
set -euo pipefail

export LOG_SOURCE="score"
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

# --- Sanity checks ---
[[ -f "$TOKEN_FILE" ]] || {
  echo "Missing token file"
  exit 1
}
[[ -f "$USER_FILE" ]] || {
  echo "Missing username file"
  exit 1
}

USERNAME=$(< "$USER_FILE")

# --- Queries ---

SCORE_FORMAT_QUERY=$(
  cat << 'EOF'
query {
  Viewer {
    mediaListOptions {
      scoreFormat
    }
  }
}
EOF
)

MEDIA_LIST_QUERY=$(
  cat << 'EOF'
query ($userName: String, $status: MediaListStatus) {
  MediaListCollection(userName: $userName, type: ANIME, status: $status) {
    lists {
      entries {
        score
        media {
          id
          title { romaji }
        }
      }
    }
  }
}
EOF
)

# --- Detect score format ---

score_format=$(
  call_api "$SCORE_FORMAT_QUERY" '{}' |
    jq -r '.data.Viewer.mediaListOptions.scoreFormat'
)

# --- Score rules per format ---

score_prompt=""
score_regex=""

case "$score_format" in
  POINT_10)
    score_prompt="Score (0–10)"
    score_regex='^([0-9]|10)$'
    ;;
  POINT_10_DECIMAL)
    score_prompt="Score (0–10, decimals ok)"
    score_regex='^([0-9]|10)(\.[0-9]+)?$'
    ;;
  POINT_100)
    score_prompt="Score (0–100)"
    score_regex='^([0-9]{1,2}|100)$'
    ;;
  POINT_5)
    score_prompt="Score (1–5)"
    score_regex='^[1-5]$'
    ;;
  POINT_3)
    score_prompt="Score (1–3)"
    score_regex='^[1-3]$'
    ;;
  *)
    echo "Unsupported score format: $score_format"
    exit 1
    ;;
esac

# --- Save mutation ---
save_score_mutation=$(get_save_media_list_entry_mutation_with_score)

# ------------------------------------------------------------------
# Single-anime mode: score.sh <media_id> [anime name]
# ------------------------------------------------------------------

if [[ $# -ge 1 && "$1" =~ ^[0-9]+$ ]]; then
  media_id="$1"
  anime_name="${2:-Anime}"

  score_input=$(rofi -dmenu -i -p "$anime_name — $score_prompt" -no-custom)
  [[ -z "$score_input" ]] && exit 0

  [[ "$score_input" =~ $score_regex ]] || {
    notify -u critical "AniList" "Invalid score format"
    exit 1
  }

  variables=$(jq -n \
    --argjson mediaId "$media_id" \
    --arg status "COMPLETED" \
    --argjson score "$score_input" \
    '{mediaId: $mediaId, status: $status, score: $score}')

  update=$(call_api "$save_score_mutation" "$variables")

  if echo "$update" | jq -e '.data.SaveMediaListEntry.id' > /dev/null; then
    notify -u low "AniList" "$anime_name → $score_input"
  else
    notify -u critical "AniList" "Failed to score $anime_name"
  fi

  exit 0
fi

# ------------------------------------------------------------------
# Batch mode: determine if we should re-check all or just pending
# ------------------------------------------------------------------

mode="${2:-pending}" # If called via anilist score recheck, $2 is recheck

if [[ "$mode" == "pending" ]]; then
  # Ask if user wants to recheck all
  choice=$(printf "Pending\nAll" | rofi -dmenu -i -p "Rate which anime?")
  if [[ "$choice" == "All" ]]; then
    mode="all"
  elif [[ -z "$choice" ]]; then
    exit 0
  fi
fi

variables=$(jq -n \
  --arg userName "$USERNAME" \
  --arg status "COMPLETED" \
  '{userName: $userName, status: $status}')

response=$(call_api "$MEDIA_LIST_QUERY" "$variables")

if [[ "$mode" == "all" ]]; then
  completed_list=$(echo "$response" | jq -r '
    .data.MediaListCollection.lists[]
    | .entries[]
    | "\(.media.title.romaji)|\(.media.id)|\(.score)"
  ' || true)
else
  completed_list=$(echo "$response" | jq -r '
    .data.MediaListCollection.lists[]
    | .entries[]
    | select(.score == 0)
    | "\(.media.title.romaji)|\(.media.id)|\(.score)"
  ' || true)
fi

[[ -z "$completed_list" ]] && {
  notify -u low "AniList" "No anime to score in $mode mode"
  exit 0
}

shuffled_list=$(printf "%s\n" "$completed_list" | shuf)

while IFS= read -r entry; do
  [[ -z "$entry" ]] && continue

  anime_name="${entry%%|*}"
  rest="${entry#*|}"
  media_id="${rest%%|*}"
  current_score="${rest##*|}"

  score_input=$(
    printf "\n" |
      rofi -dmenu -location 2 -i -p "$anime_name (Current: $current_score) — $score_prompt" \
        -theme-str 'window { height: 120px; } listview { lines: 1; }'
  )

  [[ -z "$score_input" ]] && continue
  [[ "$score_input" =~ $score_regex ]] || continue

  variables=$(jq -n \
    --argjson mediaId "$media_id" \
    --arg status "COMPLETED" \
    --argjson score "$score_input" \
    '{mediaId: $mediaId, status: $status, score: $score}')

  update=$(call_api "$save_score_mutation" "$variables")

  if echo "$update" | jq -e '.data.SaveMediaListEntry.id' > /dev/null; then
    notify -u low "AniList" "$anime_name → $score_input"
  fi
done <<< "$shuffled_list"
