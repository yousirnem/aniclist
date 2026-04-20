#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"

# Check if access token exists
ACCESS_TOKEN=""
if [[ -s "$TOKEN_FILE" ]]; then
  ACCESS_TOKEN="$(<"$TOKEN_FILE")"
fi

if [[ -z "$ACCESS_TOKEN" ]]; then
  # If no access token, start authorization flow
  CODE=""

  # Prompt for authorization code if not provided
  if [ -z "$CODE" ]; then
    AUTH_URL="https://anilist.co/api/v2/oauth/authorize?client_id=$CLIENT_ID&redirect_uri=$REDIRECT_URI&response_type=code"

    notify-send "Copy the url"
    echo "   $AUTH_URL"

    if command -v xdg-open >/dev/null 2>&1; then
      xdg-open "$AUTH_URL" >/dev/null 2>&1 &
    elif command -v open >/dev/null 2>&1; then
      open "$AUTH_URL" >/dev/null 2>&1 &
    fi
    sleep 10
    URL="$(prompt_url)"

    if [[ -z "$URL" ]]; then
      echo "❌ No URL provided"
      exit 1
    fi

    CODE="${URL#*code=}"
    CODE="${CODE%%&*}"
  fi

  if [ -z "$CODE" ]; then
    echo "❌ No code provided. Aborting."
    exit 1
  fi

  echo "⏳ Requesting access token..."

  # Request access token from AniList
  RESPONSE=$(curl -s -X POST https://anilist.co/api/v2/oauth/token \
    -H "Content-Type: application/json" \
    -H "Accept: application/json" \
    -d '{
    "grant_type": "authorization_code",
    "client_id": "'"$CLIENT_ID"'",
    "client_secret": "'"$CLIENT_SECRET"'",
    "redirect_uri": "'"$REDIRECT_URI"'",
    "code": "'"$CODE"'"
  }')

  ACCESS_TOKEN=$(echo "$RESPONSE" | jq -r '.access_token')

  # Save access token if successful
  if [ "$ACCESS_TOKEN" != "null" ] && [ -n "$ACCESS_TOKEN" ]; then
    echo "$ACCESS_TOKEN" >"$TOKEN_FILE"
    chmod 600 "$TOKEN_FILE"
    echo "✅ Access token saved"
    NAME_RESPONSE=$(curl -s -X POST https://graphql.anilist.co \
      -H "Authorization: Bearer $ACCESS_TOKEN" \
      -H "Content-Type: application/json" \
      --data-raw '{"query":"{ Viewer { id name } }"}')

    if echo "$NAME_RESPONSE" | jq -e '.data.Viewer.id' >/dev/null; then
      USERNAME=$(jq -r '.data.Viewer.name' <<<"$NAME_RESPONSE")
      notify-send "✅ logged in as $USERNAME"
      echo "$USERNAME" >"$USER_FILE"
      chmod 600 "$USER_FILE"
    fi

  else
    echo "❌ Failed to get access token"
    echo "$RESPONSE" | jq
    exit 1
  fi
fi
