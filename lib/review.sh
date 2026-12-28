#!/usr/bin/env bash
set -euo pipefail

export LOG_SOURCE="review"
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

# Check for user authentication
[[ -f "$TOKEN_FILE" ]] || { bash "$LIB_DIR/auth.sh" || exit 1; }
USERNAME=$(< "$USER_FILE")

# List completed anime
query=$(get_media_list_collection_query)
variables=$(jq -n --arg userName "$USERNAME" --arg status "COMPLETED" '{userName: $userName, status: $status}')
response=$(call_api "$query" "$variables")

list=$(echo "$response" | jq -r '
  .data.MediaListCollection.lists[]
  | .entries[]
  | "\(.media.title.romaji)|\(.media.id)"
' || true)

[[ -z "$list" ]] && {
  notify -u low "AniList" "No completed anime found to review"
  exit 0
}

selection=$(printf "%s\n" "$list" | wofi --dmenu --insensitive --prompt "Review Anime")
[[ -z "$selection" ]] && exit 0

anime_name="${selection%%|*}"
media_id="${selection##*|}"

# Get summary
summary=$(wofi --dmenu --insensitive --prompt "Review Summary (Short)")
[[ -z "$summary" ]] && exit 0

# Get score (AniList reviews use 0-100 score internally usually, or 0-10 depending on format)
# We'll use a simple 0-100 prompt
score=$(wofi --dmenu --insensitive --prompt "Review Score (0-100)")
[[ -z "$score" || ! "$score" =~ ^[0-9]+$ ]] && exit 0

# Get body via $EDITOR
EDITOR="${EDITOR:-nvim}"
tmp_file=$(mktemp)
echo "# Review for $anime_name" > "$tmp_file"
echo "# Write your review below this line. Min 2200 characters recommended by AniList for public reviews." >> "$tmp_file"
echo "" >> "$tmp_file"

# Open editor
# Since we are in a CLI, we can just run it. 
# But wait, if we are running from a desktop shortcut, this might fail.
# We'll try to use a terminal if needed, but for now assume we are in a terminal.
if [[ -t 1 ]]; then
    $EDITOR "$tmp_file"
else
    # Not in terminal, might need something like xterm or a GUI editor
    if command -v xdg-open >/dev/null; then
        xdg-open "$tmp_file"
        echo "Please write your review in the opened editor and press enter here when done."
        read -r
    else
        echo "No terminal detected and xdg-open failed. Cannot open editor."
        exit 1
    fi
fi

# Read review body (strip comments)
body=$(grep -v "^#" "$tmp_file" | sed '/^[[:space:]]*$/d' | tr '\n' ' ' | sed 's/  */ /g')
rm "$tmp_file"

[[ -z "$body" ]] && {
  notify -u low "AniList" "Review body is empty, cancelling"
  exit 0
}

# Save review
mutation=$(get_save_review_mutation)
variables=$(jq -n \
  --argjson mediaId "$media_id" \
  --arg body "$body" \
  --arg summary "$summary" \
  --argjson score "$score" \
  --argjson private false \
  '{mediaId: $mediaId, body: $body, summary: $summary, score: $score, private: $private}')

update=$(call_api "$mutation" "$variables")

if echo "$update" | jq -e '.data.SaveReview.id' > /dev/null; then
  notify -u low "AniList" "Review for $anime_name saved!"
else
  notify -u critical "AniList" "Failed to save review"
fi
