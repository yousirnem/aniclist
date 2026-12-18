#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.sh"
source "${SCRIPT_DIR}/utils.sh"

# ---------------------------------------------------------------------------
# Credentials check — guide the user to create their config file first
# ---------------------------------------------------------------------------
_print_credentials_guide() {
    cat >&2 <<'EOF'

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  AniList CLI — first-run setup
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

You need to create an AniList API client and add your credentials
to:  ~/.config/aniclist/config.sh

Steps:
  1. Go to https://anilist.co/settings/developer
  2. Click "Create New Client"
  3. Set the redirect URI to exactly:  peace
     (or any value — it just needs to match what you put in the
      config file below)
  4. Copy the Client ID and Client Secret shown after saving.

Then create the file:

  mkdir -p ~/.config/aniclist
  cat > ~/.config/aniclist/config.sh << 'CONF'
CLIENT_ID="your_client_id_here"
CLIENT_SECRET="your_client_secret_here"
REDIRECT_URI="peace"
CONF
  chmod 600 ~/.config/aniclist/config.sh

Then run:  aniclist auth

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
EOF
}

if [[ -z "${CLIENT_ID:-}" || -z "${CLIENT_SECRET:-}" || -z "${REDIRECT_URI:-}" ]]; then
    _print_credentials_guide
    exit 1
fi

# ---------------------------------------------------------------------------
# Auth flow
# ---------------------------------------------------------------------------
ACCESS_TOKEN=""
if [[ -s "$TOKEN_FILE" ]]; then
    ACCESS_TOKEN="$(<"$TOKEN_FILE")"
fi

if [[ -z "$ACCESS_TOKEN" ]]; then
    CODE=""

    AUTH_URL="https://anilist.co/api/v2/oauth/authorize?client_id=${CLIENT_ID}&redirect_uri=${REDIRECT_URI}&response_type=code"

    notify "Copy the URL" "$AUTH_URL"
    echo "$AUTH_URL"

    if command -v xdg-open >/dev/null 2>&1; then
        xdg-open "$AUTH_URL" >/dev/null 2>&1 &
    elif command -v open >/dev/null 2>&1; then
        open "$AUTH_URL" >/dev/null 2>&1 &
    fi
    sleep 10

    URL="$(prompt_url)"
    if [[ -z "$URL" ]]; then
        echo "❌ No URL provided" >&2
        exit 1
    fi

    CODE="${URL#*code=}"
    CODE="${CODE%%&*}"

    if [[ -z "$CODE" ]]; then
        echo "❌ No code found in URL. Aborting." >&2
        exit 1
    fi

    echo "⏳ Requesting access token..."

    RESPONSE=$(curl -s -X POST https://anilist.co/api/v2/oauth/token \
        -H "Content-Type: application/json" \
        -H "Accept: application/json" \
        -d '{
          "grant_type": "authorization_code",
          "client_id":     "'"${CLIENT_ID}"'",
          "client_secret": "'"${CLIENT_SECRET}"'",
          "redirect_uri":  "'"${REDIRECT_URI}"'",
          "code":          "'"${CODE}"'"
        }')

    ACCESS_TOKEN=$(echo "$RESPONSE" | jq -r '.access_token')

    if [[ "$ACCESS_TOKEN" != "null" && -n "$ACCESS_TOKEN" ]]; then
        mkdir -p "$DATA_DIR"
        echo "$ACCESS_TOKEN" > "$TOKEN_FILE"
        chmod 600 "$TOKEN_FILE"
        echo "✅ Access token saved"

        NAME_RESPONSE=$(curl -s -X POST https://graphql.anilist.co \
            -H "Authorization: Bearer $ACCESS_TOKEN" \
            -H "Content-Type: application/json" \
            --data-raw '{"query":"{ Viewer { id name } }"}')

        if echo "$NAME_RESPONSE" | jq -e '.data.Viewer.id' >/dev/null; then
            USERNAME=$(jq -r '.data.Viewer.name' <<<"$NAME_RESPONSE")
            notify "✅ Logged in as $USERNAME"
            echo "$USERNAME" > "$USER_FILE"
            chmod 600 "$USER_FILE"
        fi
    else
        echo "❌ Failed to get access token" >&2
        echo "$RESPONSE" | jq >&2
        exit 1
    fi
fi
