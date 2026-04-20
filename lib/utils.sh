#!/usr/bin/env bash

# Normalize string
# Lowercase, remove special characters and extra spaces
prompt_url() {
  if command -v rofi >/dev/null 2>&1; then
    rofi -dmenu \
      -p "Paste AniList redirect URL" \
      -lines 0
  else
    read -rp "Paste the full redirected URL: " URL
    printf '%s\n' "$URL"
  fi
}

normalize() {
  echo "$1" |
    tr '[:upper:]' '[:lower:]' |
    sed -E 's/[:\-–—]/ /g; s/[^a-z0-9 ]//g; s/ +/ /g; s/^ //; s/ $//'
}

# Get mapped name for anime
# Usage: map_name "NAME" [direction]
# directions: to_ani_cli (default), to_anilist
map_name() {
  local name="$1"
  local direction="${2:-to_ani_cli}"
  local exceptions_file="$HOME/.local/share/anilist/data/namings-exceptions"

  [[ ! -f "$exceptions_file" ]] && echo "$name" && return

  # Clean the input name (remove extra spaces)
  name=$(echo "$name" | sed 's/^ *//;s/ *$//')

  local mapped
  if [[ "$direction" == "to_ani_cli" ]]; then
    # AniList -> ani-cli (Exact match or partial match)
    mapped=$(grep -i "^$name|" "$exceptions_file" | head -n 1 | cut -d'|' -f2)
    # If no exact match, try if the input contains the exception key
    if [[ -z "$mapped" ]]; then
       while IFS='|' read -r anilist_name anicli_name; do
         if [[ "$(echo "$name" | tr '[:upper:]' '[:lower:]')" == *"$(echo "$anilist_name" | tr '[:upper:]' '[:lower:]')"* ]]; then
           mapped="$anicli_name"
           break
         fi
       done < "$exceptions_file"
    fi
  else
    # ani-cli -> AniList
    mapped=$(grep -i "|$name$" "$exceptions_file" | head -n 1 | cut -d'|' -f1)
    # If no exact match, try if the input contains the exception value
    if [[ -z "$mapped" ]]; then
       while IFS='|' read -r anilist_name anicli_name; do
         if [[ "$(echo "$name" | tr '[:upper:]' '[:lower:]')" == *"$(echo "$anicli_name" | tr '[:upper:]' '[:lower:]')"* ]]; then
           mapped="$anilist_name"
           break
         fi
       done < "$exceptions_file"
    fi
  fi

  echo "${mapped:-$name}"
}

# Format duration in seconds to a human-readable format
format_duration() {
  local s=$1
  ((s < 0)) && echo "available" && return

  local d=$((s / 86400))
  local h=$(((s % 86400) / 3600))
  local m=$(((s % 3600) / 60))

  if ((d > 0)); then
    printf "%dd %dh %dm" "$d" "$h" "$m"
  elif ((h > 0)); then
    printf "%dh %dm" "$h" "$m"
  else
    printf "%dm" "$m"
  fi
}
