#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"

if [[ ! -f "$AIRING_DATA_CACHE_FILE" ]]; then
    # Trigger a fetch if cache doesn't exist
    bash "$LIB_DIR/schedule_releases.sh" > /dev/null 2>&1
fi

NOW_TS=$(date +%s)
DATA=$(cat "$AIRING_DATA_CACHE_FILE" 2>/dev/null || echo "[]")

# Filter out old entries
DATA=$(echo "$DATA" | jq -c "[ .[] | select(.airingAt > $NOW_TS) ]")

NEXT=$(echo "$DATA" | jq -r '.[0] // empty')

if [[ -z "$NEXT" ]]; then
    echo '{"text": "No upcoming", "tooltip": "No upcoming releases in your list", "class": "none"}'
    exit 0
fi

TITLE=$(echo "$NEXT" | jq -r '.title')
EPISODE=$(echo "$NEXT" | jq -r '.episode')
AIRING_AT=$(echo "$NEXT" | jq -r '.airingAt')

REMAINING=$((AIRING_AT - NOW_TS))
REMAINING_FMT=$(format_duration "$REMAINING")

TOOLTIP="Upcoming releases:\n"
while read -r row; do
    t=$(echo "$row" | jq -r '.title')
    e=$(echo "$row" | jq -r '.episode')
    a=$(echo "$row" | jq -r '.airingAt')
    r=$((a - NOW_TS))
    rf=$(format_duration "$r")
    TOOLTIP+="- $t [$e] in $rf\n"
done < <(echo "$DATA" | jq -c '.[]')

# Remove trailing \n
TOOLTIP="${TOOLTIP%\\n}"

echo "{\"text\": \"$TITLE [$EPISODE] — $REMAINING_FMT\", \"tooltip\": \"$TOOLTIP\", \"class\": \"airing\"}"
