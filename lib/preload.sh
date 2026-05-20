#!/usr/bin/env bash
set -euo pipefail

# This script is called by mpv to get the URL of the next episode
# Usage: preload.sh "Anime Name" <episode> [media_id]

ANIME_NAME="$1"
NEXT_EP="$2"
MEDIA_ID="${3:-}"

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"

# Map name if possible
SEARCH_NAME=$(map_name "$ANIME_NAME" "to_ani_cli")

# Use ani-cli to get the stream URL
# We use -S 1 to select the first provider
# We use -v to see the mpv command and extract the URL
# We use --no-detach and --exit-after-play but we need it to NOT actually play.
# A better way is to use a dummy player or just dump the URL if ani-cli supports it.

# In some ani-cli versions, ANI_CLI_PLAYER=true will skip playing.
# We can try to capture the URL from the output.

URL=$(ANI_CLI_PLAYER=echo ani-cli "$SEARCH_NAME" -e "$NEXT_EP" -S 1 --no-detach 2>/dev/null | grep -E '^http' | head -n 1)

if [[ -z "$URL" ]]; then
    # Try again with original name
    URL=$(ANI_CLI_PLAYER=echo ani-cli "$ANIME_NAME" -e "$NEXT_EP" -S 1 --no-detach 2>/dev/null | grep -E '^http' | head -n 1)
fi

if [[ -n "$URL" ]]; then
    echo "$URL"
else
    exit 1
fi
