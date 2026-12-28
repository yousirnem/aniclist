#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"
source "$SCRIPT_DIR/utils.sh"

notify() {
  if command -v notify-send >/dev/null 2>&1; then
    notify-send "$@" || true
  fi
}

# Check if access token exists
ACCESS_TOKEN=""
if [[ -s "$TOKEN_FILE" ]]; then
  ACCESS_TOKEN="$(<"$TOKEN_FILE")"
fi

if [[ -z "$ACCESS_TOKEN" ]]; then
  AUTH_URL="https://anilist.co/api/v2/oauth/authorize?client_id=$CLIENT_ID&redirect_uri=$REDIRECT_URI&response_type=code"

  notify "Open AniList auth URL in your browser"
  echo "Open this URL in your browser:"
  echo "  $AUTH_URL"

  if command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$AUTH_URL" >/dev/null 2>&1 &
  elif command -v open >/dev/null 2>&1; then
    open "$AUTH_URL" >/dev/null 2>&1 &
  fi

  echo ""
  read -r -p "Paste the authorization code (or full redirect URL): " INPUT

  if [[ -z "$INPUT" ]]; then
    echo "❌ No code provided. Aborting."
    exit 1
  fi

  if [[ "$INPUT" == *"code="* ]]; then
    CODE="${INPUT#*code=}"
    CODE="${CODE%%&*}"
  else
    CODE="$INPUT"
  fi

  if [[ -z "$CODE" ]]; then
    echo "❌ Could not extract authorization code. Aborting."
    exit 1
  fi

  echo "⏳ Requesting access token..."

  # Request access token from AniList
  RESPONSE=$(curl -sS -X POST https://anilist.co/api/v2/oauth/token \
    -H "Content-Type: application/json" \
    -H "Accept: application/json" \
    -d "$(jq -n \
      --arg grant_type "authorization_code" \
      --arg client_id "$CLIENT_ID" \
      --arg client_secret "$CLIENT_SECRET" \
      --arg redirect_uri "$REDIRECT_URI" \
      --arg code "$CODE" \
      '{grant_type: $grant_type, client_id: $client_id, client_secret: $client_secret, redirect_uri: $redirect_uri, code: $code}')")

  ACCESS_TOKEN=$(jq -r '.access_token // empty' <<<"$RESPONSE")

  # Save access token if successful
  if [[ -n "$ACCESS_TOKEN" ]]; then
    mkdir -p "$(dirname -- "$TOKEN_FILE")"
    printf '%s\n' "$ACCESS_TOKEN" >"$TOKEN_FILE"
    chmod 600 "$TOKEN_FILE"
    echo "✅ Access token saved"

    NAME_RESPONSE=$(curl -sS -X POST https://graphql.anilist.co \
      -H "Authorization: Bearer $ACCESS_TOKEN" \
      -H "Content-Type: application/json" \
      --data-raw '{"query":"{ Viewer { id name } }"}')

    if jq -e '.data.Viewer.id' >/dev/null <<<"$NAME_RESPONSE"; then
      USERNAME=$(jq -r '.data.Viewer.name' <<<"$NAME_RESPONSE")
      notify "✅ logged in as $USERNAME"
      mkdir -p "$(dirname -- "$USER_FILE")"
      printf '%s\n' "$USERNAME" >"$USER_FILE"
      chmod 600 "$USER_FILE"
      echo "✅ Logged in as $USERNAME"
    fi
  else
    echo "❌ Failed to get access token"
    jq . <<<"$RESPONSE" || printf '%s\n' "$RESPONSE"
    exit 1
  fi
fi
