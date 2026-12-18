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

# Clean search term for ani-cli
# Strips years, parentheticals, subtitles after colons, and extra punctuation
clean_search_term() {
  local term="$1"
  # Remove (TV), (2020), [Movie], etc.
  term=$(echo "$term" | sed -E 's/\([0-9]{4}\)//g; s/\(TV\)//g; s/\[[^]]+\]//g; s/\(.*\)//g')
  # Truncate at first colon — "Title: Long Subtitle" → "Title"
  term="${term%%:*}"
  # Strip leading/trailing whitespace and collapse internal spaces
  term=$(echo "$term" | sed -E 's/ +/ /g; s/^ //; s/ $//')
  echo "$term"
}

# Get mapped name for anime
# Usage: map_name "NAME_OR_ID" [direction]
# directions: to_ani_cli (default), to_anilist
map_name() {
  local identifier="$1"
  local direction="${2:-to_ani_cli}"
  local exceptions_file="$HOME/.local/share/aniclist/data/namings-exceptions"

  [[ ! -f "$exceptions_file" ]] && {
    if [[ "$direction" == "to_ani_cli" ]]; then
       clean_search_term "$identifier"
    else
       echo "$identifier"
    fi
    return
  }

  local mapped=""

  if [[ "$direction" == "to_ani_cli" ]]; then
    # 1. Try exact ID or Title match
    mapped=$(grep -i "^$identifier|" "$exceptions_file" | head -n 1 | cut -d'|' -f2)

    # 2. If no exact match and identifier is a title, try partial/case-insensitive
    if [[ -z "$mapped" && ! "$identifier" =~ ^[0-9]+$ ]]; then
       while IFS='|' read -r key val; do
         if [[ "$(echo "$identifier" | tr '[:upper:]' '[:lower:]')" == *"$(echo "$key" | tr '[:upper:]' '[:lower:]')"* ]]; then
           mapped="$val"
           break
         fi
       done < "$exceptions_file"
    fi

    # 3. Fallback: Clean the title for search
    if [[ -z "$mapped" ]]; then
       if [[ "$identifier" =~ ^[0-9]+$ ]]; then
          # If we only have an ID and no mapping, we can't search by ID on ani-cli
          # The caller should ideally pass the title as fallback
          echo "" 
       else
          clean_search_term "$identifier"
       fi
    else
       echo "$mapped"
    fi
  else
    # ani-cli -> AniList (Reverse lookup)
    mapped=$(grep -i "|$identifier$" "$exceptions_file" | head -n 1 | cut -d'|' -f1)
    echo "${mapped:-$identifier}"
  fi
}


# Send a desktop notification using whatever daemon is available.
# Usage: notify [-u URGENCY] SUMMARY [BODY]
# Urgency: low | normal | critical  (default: normal)
notify() {
  local urgency="normal"
  if [[ "${1:-}" == "-u" ]]; then
    urgency="$2"
    shift 2
  fi
  local summary="${1:-}"
  local body="${2:-}"

  if command -v dunstify >/dev/null 2>&1; then
    dunstify -u "$urgency" "$summary" "$body"
  elif command -v notify-send >/dev/null 2>&1; then
    # notify-send uses --urgency= and doesn't take a separate body arg the same way
    notify-send -u "$urgency" "$summary" ${body:+"$body"}
  else
    echo "NOTIFY [$urgency] $summary${body:+: $body}" >&2
  fi
}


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
