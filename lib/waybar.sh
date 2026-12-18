#!/usr/bin/env bash
set -euo pipefail

export LOG_SOURCE="waybar"
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"
source "$(dirname "${BASH_SOURCE[0]}")/api.sh"

if [[ ! -f "$USER_FILE" ]] || [[ ! -f "$TOKEN_FILE" ]]; then
    echo '{"text": "󰦲", "tooltip": "AniList not authenticated", "class": "none"}'
    exit 0
fi

USER_ID=$(<"$USER_FILE")
WAYBAR_CACHE_FILE="$CACHE_DIR/waybar_unwatched.json"
CACHE_DURATION=300 # 5 minutes
BUFFER_SECONDS=$((2 * 3600)) # 2-hour grace period (matches watching.sh)

NOW=$(date +%s)
CUTOFF=$((NOW - BUFFER_SECONDS))

USE_CACHE=false
if [[ -f "$WAYBAR_CACHE_FILE" ]]; then
    LAST_MOD=$(stat -c %Y "$WAYBAR_CACHE_FILE")
    if ((NOW - LAST_MOD < CACHE_DURATION)); then
        USE_CACHE=true
    fi
fi

if [[ "$USE_CACHE" == "true" ]]; then
    all_data=$(cat "$WAYBAR_CACHE_FILE" 2>/dev/null || echo "[]")
else
    query=$(get_unwatched_airing_query)
    variables=$(jq -n --arg userName "$USER_ID" '{userName: $userName}')

    # We suppress stderr so Waybar doesn't fail if the API call prints logs or fails (e.g. offline)
    response=$(call_api "$query" "$variables" 2>/dev/null || echo "{}")

    if [[ "$(echo "$response" | jq -r '.data // empty')" != "" ]]; then
        all_data=$(echo "$response" | jq -c --argjson cutoff "$CUTOFF" '
          [
            .data.MediaListCollection.lists[].entries[]? // empty
            | (
                if .media.nextAiringEpisode != null then
                  # Estimate when the most recent episode aired (nextAiringEpisode - 7 days)
                  if ((.media.nextAiringEpisode.airingAt - 604800) > $cutoff) then
                    .media.nextAiringEpisode.episode - 2
                  else
                    .media.nextAiringEpisode.episode - 1
                  end
                elif .media.episodes != null then
                  .media.episodes
                else
                  0
                end
              ) as $total_aired
            | ($total_aired - .progress) as $available
            | {
                title: .media.title.romaji,
                status: .media.status,
                available: (if $available < 0 then 0 else $available end),
                next_episode: (.progress + 1),
                airing_at: (.media.nextAiringEpisode.airingAt // null)
              }
          ]
        ')

        echo "$all_data" >"$WAYBAR_CACHE_FILE"
    else
        # Fallback to cache if API fails
        all_data=$(cat "$WAYBAR_CACHE_FILE" 2>/dev/null || echo "[]")
    fi
fi

releasing_data=$(echo "$all_data" | jq -c '[.[] | select(.status == "RELEASING")]')
potential_available_data=$(echo "$releasing_data" | jq -c '[.[] | select(.available > 0)]')

available_data="$potential_available_data"
COUNT=$(echo "$available_data" | jq 'length')
TOTAL_AVAILABLE=$(echo "$available_data" | jq '[.[].available] | add // 0')

# Check availability for BINGE
binge_data=$(echo "$all_data" | jq -c '[.[] | select(.status == "FINISHED" and .available > 0)]')
BINGE_COUNT=$(echo "$binge_data" | jq 'length')
BINGE_TEXT=""
if [[ "$BINGE_COUNT" -gt 0 ]]; then
    BINGE_TEXT="\n\n󰚺 Right Click To Binge:\n"
    while read -r row; do
        bt=$(echo "$row" | jq -r '.title')
        be=$(echo "$row" | jq -r '.next_episode')
        ba=$(echo "$row" | jq -r '.available')
        if [[ "$ba" -eq 1 ]]; then
            BINGE_TEXT+="- $bt [Ep $be]\n"
        else
            BINGE_TEXT+="- $bt [$ba eps available]\n"
        fi
    done < <(echo "$binge_data" | jq -c '.[]')
    BINGE_TEXT="${BINGE_TEXT%\\n}"
fi

if [[ "$TOTAL_AVAILABLE" -eq 0 ]]; then
    closest=$(echo "$releasing_data" | jq -r --argjson now "$NOW" '
        [ .[] | select(.airing_at != null and .airing_at > $now) ]
        | sort_by(.airing_at)
        | .[0] // empty
    ')

    if [[ -z "$closest" ]]; then
        TOOLTIP="No airing episodes ready to watch${BINGE_TEXT}"
        echo "{\"text\": \"0\", \"tooltip\": \"$TOOLTIP\", \"class\": \"none\"}"
    else
        c_title=$(echo "$closest" | jq -r '.title')
        c_ep=$(echo "$closest" | jq -r '.next_episode')
        c_air=$(echo "$closest" | jq -r '.airing_at')
        c_rem=$((c_air - NOW))
        c_rem_fmt=$(format_duration "$c_rem")

        TOOLTIP="No episodes ready.\nNext: $c_title [Ep $c_ep] in $c_rem_fmt${BINGE_TEXT}"
        echo "{\"text\": \" \", \"tooltip\": \"$TOOLTIP\", \"class\": \"none\"}"
    fi
    exit 0
fi

TOOLTIP="󰕧 Ready to watch:\n"
while read -r row; do
    t=$(echo "$row" | jq -r '.title')
    a=$(echo "$row" | jq -r '.available')
    e=$(echo "$row" | jq -r '.next_episode')
    if [[ "$a" -eq 1 ]]; then
        TOOLTIP+="- $t [Ep $e]\n"
    else
        TOOLTIP+="- $t [$a eps available]\n"
    fi
done < <(echo "$available_data" | jq -c '.[]')

# Remove trailing \n
TOOLTIP="${TOOLTIP%\\n}"

echo "{\"text\": \"$TOTAL_AVAILABLE\", \"tooltip\": \"$TOOLTIP${BINGE_TEXT}\", \"class\": \"airing\"}"
