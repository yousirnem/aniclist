#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

if [[ ! -f "$TOKEN_FILE" ]]; then
  bash "$LIB_DIR/auth.sh" || exit 1
fi

# Variables for filters
search=""
season=""
year=""
genre=""
format=""
choice=""

# Parse arguments
args=("$@")
i=1 # Start from 1 because $0 is new when sourced? No, wait. 
# In bin/anilist: source "$LIB_DIR/new.sh"
# So positional parameters of the parent are available.
# $1 is "new"

while [[ $i -lt $# ]]; do
  case "${args[$i]}" in
    search)
      choice="Search"
      ;;
    recommendations)
      choice="Recommendations"
      ;;
    --year)
      ((i++))
      year="${args[$i]}"
      ;;
    --season)
      ((i++))
      season="${args[$i]}"
      ;;
    --genre)
      ((i++))
      genre="${args[$i]}"
      ;;
    --format)
      ((i++))
      format="${args[$i]}"
      ;;
    *)
      if [[ -z "$choice" ]]; then
        # Default to search if first arg is not a command
        choice="Search"
        search="${args[$i]}"
      else
        search="$search ${args[$i]}"
      fi
      ;;
  esac
  ((i++))
done

# If no choice made via args, ask via rofi
if [[ -z "$choice" ]]; then
  options="Search\nRecommendations\nCurrent Season\nUpcoming Season"
  choice=$(echo -e "$options" | rofi -dmenu -i -p "Choose an option")
fi

[ -z "$choice" ] && exit 0

if [[ "$choice" == "Current Season" || "$choice" == "Upcoming Season" ]]; then
  month=$(date +%m)
  year=$(date +%Y)
  
  # Determine current season
  if [[ "$month" =~ ^(01|02|03)$ ]]; then current_season="WINTER"
  elif [[ "$month" =~ ^(04|05|06)$ ]]; then current_season="SPRING"
  elif [[ "$month" =~ ^(07|08|09)$ ]]; then current_season="SUMMER"
  else current_season="FALL"; fi

  if [[ "$choice" == "Current Season" ]]; then
    season="$current_season"
  else
    # Determine upcoming season
    case "$current_season" in
      WINTER) season="SPRING" ;;
      SPRING) season="SUMMER" ;;
      SUMMER) season="FALL" ;;
      FALL) season="WINTER"; year=$((year + 1)) ;;
    esac
  fi
  choice="Search" # Re-use Search logic with the determined season/year
fi

if [[ "$choice" == "Search" ]]; then
  # If search term was not provided in arguments
  if [[ -z "$search" && -z "$year" && -z "$season" && -z "$genre" && -z "$format" ]]; then
    search=$(rofi -dmenu -i -p "Search anime")
    [ -z "$search" ] && exit 0
  fi

  # AniList search query
  query=$(get_new_search_query)
  
  # Build variables JSON with jq
  variables=$(jq -n \
    --arg s "$search" \
    --arg sn "$season" \
    --argjson y "${year:-null}" \
    --arg g "$genre" \
    --arg f "$format" \
    '{
      search: (if $s == "" then null else $s end),
      season: (if $sn == "" then null else $sn end),
      seasonYear: $y,
      genre: (if $g == "" then null else $g end),
      format: (if $f == "" then null else $f end)
    }')
    
  response=$(call_api "$query" "$variables")

  # Parse results
  mapfile -t results < <(
    echo "$response" | jq -r '
      .data.Page.media[]
      | "\(.id)::\(.title.romaji // .title.english // .title.native)"
    '
  )
elif [[ "$choice" == "Recommendations" ]]; then
  # Get user's anime list
  username=$(< "$USER_FILE")
  user_anime_query=$(get_all_user_media_query)
  user_anime_variables=$(jq -n --arg u "$username" '{userName: $u}')
  user_anime_response=$(call_api "$user_anime_query" "$user_anime_variables")
  user_anime_ids=$(echo "$user_anime_response" | jq '[.data.MediaListCollection.lists[].entries[].media.id]')

  # Get recommendations
  query=$(get_user_recommendations_query)
  variables="{}"
  response=$(call_api "$query" "$variables")

  # Parse and filter results
  mapfile -t results < <(
    echo "$response" | jq -r --argjson watched_ids "$user_anime_ids" '
      .data.Page.recommendations | map(
        select(.mediaRecommendation.id as $id | $watched_ids | index($id) | not)
      )[] | .mediaRecommendation | "\(.id)::\(.title.romaji // .title.english // .title.native)"
    '
  )
fi

count="${#results[@]}"

if [ "$count" -eq 0 ]; then
  dunstify -u low "AniList" "No results found"
  exit 1
fi

# Auto-pick if only 1 result and search was via CLI
if [ "$count" -eq 1 ] && [[ -n "$search" || -n "$year" || -n "$season" || -n "$genre" || -n "$format" ]]; then
  choice="${results[0]}"
else
  choice=$(printf "%s\n" "${results[@]}" | rofi -dmenu -i -p "Choose anime")
  [ -z "$choice" ] && exit 0
fi

# Extract ID and title
media_id="${choice%%::*}"
title="${choice#*::}"

# Apply naming exceptions (AniList -> ani-cli)
search_name=$(map_name "$title" "to_ani_cli")

# Play with ani-cli
echo "🎬 Playing $title (newly added)" >> "$LOG_FILE"
export ANILIST_ID="$media_id"
export ANILIST_EPISODE="1"
export ANILIST_NAME="$title"
ani-cli "$search_name" \
  --no-detach \
  --exit-after-play

# Set status to WATCHING AFTER playback
mutation=$(get_save_media_list_entry_mutation)
variables=$(jq -n --argjson mediaId "$media_id" '{mediaId: $mediaId, status: "CURRENT"}')
call_api "$mutation" "$variables" > /dev/null
dunstify -u low "✅ $title → Watching"
rm -f "$CACHE_DIR/waybar_unwatched.json"
