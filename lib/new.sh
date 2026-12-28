#!/usr/bin/env bash
set -euo pipefail

export LOG_SOURCE="new"
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

notify() {
  local urgency="$1"
  local title="$2"
  local body="${3:-}"

  if command -v notify-send >/dev/null 2>&1; then
    if [[ -n "$body" ]]; then
      notify-send -u "$urgency" "$title" "$body" 2>/dev/null || printf '%s: %s\n' "$title" "$body" >&2
    else
      notify-send -u "$urgency" "$title" 2>/dev/null || printf '%s\n' "$title" >&2
    fi
  else
    if [[ -n "$body" ]]; then
      printf '%s: %s\n' "$title" "$body" >&2
    else
      printf '%s\n' "$title" >&2
    fi
  fi
}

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

# Parse arguments ($1 is "new", so start at index 1)
args=("$@")
i=1
while [[ $i -lt ${#args[@]} ]]; do
  case "${args[$i]}" in
    search)
      choice="Search"
      ;;
    recommendations)
      choice="Recommendations"
      ;;
    --year)
      (( ++i < ${#args[@]} )) || { notify "low" "AniList" "Missing value for --year"; exit 1; }
      year="${args[$i]}"
      ;;
    --season)
      (( ++i < ${#args[@]} )) || { notify "low" "AniList" "Missing value for --season"; exit 1; }
      season="${args[$i]^^}"
      ;;
    --genre)
      (( ++i < ${#args[@]} )) || { notify "low" "AniList" "Missing value for --genre"; exit 1; }
      genre="${args[$i]}"
      ;;
    --format)
      (( ++i < ${#args[@]} )) || { notify "low" "AniList" "Missing value for --format"; exit 1; }
      format="${args[$i]^^}"
      ;;
    *)
      choice="${choice:-Search}"
      search="${search:+$search }${args[$i]}"
      ;;
  esac
  ((++i))
done

# If no choice made via args, ask via wofi
if [[ -z "$choice" ]]; then
  options="Search\nRecommendations\nCurrent Season\nUpcoming Season"
  choice=$(echo -e "$options" | wofi --dmenu --insensitive --prompt "Choose an option")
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
    search=$(wofi --dmenu --insensitive --prompt "Search anime")
    [ -z "$search" ] && exit 0
  fi

  if [[ -n "$year" && ! "$year" =~ ^[0-9]{4}$ ]]; then
    notify "low" "AniList" "Invalid year: $year"
    exit 1
  fi

  # AniList search query
  query=$(get_new_search_query)

  # Build variables JSON with jq and omit null filters so AniList ignores unset fields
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
    } | with_entries(select(.value != null))')

  response=$(call_api "$query" "$variables")

  if echo "$response" | jq -e '.errors != null' >/dev/null 2>&1; then
    err_msg=$(echo "$response" | jq -r '.errors[0].message // "API error"')
    notify "low" "AniList Error" "$err_msg"
    exit 1
  fi

  # Parse results
  mapfile -t results < <(
    echo "$response" | jq -r '
      (.data.Page.media // [])[]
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

  if echo "$response" | jq -e '.errors != null' >/dev/null 2>&1; then
    err_msg=$(echo "$response" | jq -r '.errors[0].message // "API error"')
    notify "low" "AniList Error" "$err_msg"
    exit 1
  fi

  # Parse and filter results
  mapfile -t results < <(
    echo "$response" | jq -r --argjson watched_ids "$user_anime_ids" '
      (.data.Page.recommendations // []) | map(
        select(.mediaRecommendation.id as $id | $watched_ids | index($id) | not)
      )[] | .mediaRecommendation | "\(.id)::\(.title.romaji // .title.english // .title.native)"
    '
  )
fi

count="${#results[@]}"

if [ "$count" -eq 0 ]; then
  notify "low" "AniList" "No results found"
  exit 1
fi

# Auto-pick if only 1 result and search was via CLI
if [ "$count" -eq 1 ] && [[ -n "$search" || -n "$year" || -n "$season" || -n "$genre" || -n "$format" ]]; then
  choice="${results[0]}"
else
  choice=$(printf "%s\n" "${results[@]}" | wofi --dmenu --insensitive --prompt "Choose anime")
  [ -z "$choice" ] && exit 0
fi

# Extract ID and title
media_id="${choice%%::*}"
title="${choice#*::}"

# Apply naming exceptions (AniList -> ani-cli)
search_name=$(map_name "$title" "to_ani_cli")

# Play with ani-cli
echo "🎬 Playing $title (newly added)" >> "$LOG_FILE"
export ANICLIST_ID="$media_id"
export ANICLIST_EPISODE="1"
export ANICLIST_NAME="$title"
ani-cli "$search_name" \
  --no-detach \
  --exit-after-play

# Set status to WATCHING AFTER playback
mutation=$(get_save_media_list_entry_mutation)
variables=$(jq -n --argjson mediaId "$media_id" '{mediaId: $mediaId, status: "CURRENT"}')
call_api "$mutation" "$variables" > /dev/null
notify "low" "✅ $title → Watching"
rm -f "$CACHE_DIR/waybar_unwatched.json"
