#!/usr/bin/env bash
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/config.sh"

# Ensure defaults exist if not set in config.sh
: "${API:=https://graphql.anilist.co}"
: "${LOG_FILE:=/tmp/anilist.log}"
: "${TOKEN_FILE:=}"

mkdir -p "$(dirname -- "$LOG_FILE")"

_log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE"
}

_notify_critical() {
  local title="$1"
  local body="$2"
  _log "ALERT [$title]: $body"
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -u critical "$title" "$body" || true
  fi
}

# Call AniList GraphQL API with retries and error reporting.
# Usage: call_api "<query>" "<json_variables>"
call_api() {
  local query="$1"
  local variables="${2:-null}"
  local max_retries=3
  local retry_count=0
  local wait_time=2
  local access_token=""

  local headers=(
    -sS
    -X POST
    -H "Content-Type: application/json"
    -H "Accept: application/json"
    --connect-timeout 5
    --max-time 10
  )

  if [[ -n "$TOKEN_FILE" && -f "$TOKEN_FILE" ]]; then
    access_token="$(< "$TOKEN_FILE")"
    access_token="${access_token//$'\r'/}"
    access_token="${access_token#"${access_token%%[![:space:]]*}"}"
    access_token="${access_token%"${access_token##*[![:space:]]}"}"
    if [[ -n "$access_token" ]]; then
      headers+=(-H "Authorization: Bearer $access_token")
    fi
  fi

  local json_payload
  json_payload=$(jq -n \
    --arg query "$query" \
    --argjson variables "$variables" \
    '{query: $query, variables: $variables}') || {
    _notify_critical "AniList Client Error" "Failed to encode JSON payload with jq"
    return 1
  }

  _log "API Request: variables=$variables | query=$(printf '%s' "$query" | tr '\n' ' ' | sed -E 's/[[:space:]]+/ /g')"

  while (( retry_count < max_retries )); do
    local response=""
    local curl_exit_code=0

    response=$(curl "${headers[@]}" -d "$json_payload" "$API") || curl_exit_code=$?

    if (( curl_exit_code != 0 )); then
      (( retry_count++ ))
      _log "Curl failed (exit $curl_exit_code). Retry $retry_count/$max_retries in ${wait_time}s..."
      sleep "$wait_time"
      (( wait_time *= 2 ))
      continue
    fi

    _log "API Response: $response"

    if ! printf '%s\n' "$response" | jq -e . >/dev/null 2>&1; then
      (( retry_count++ ))
      _log "Invalid JSON response from API. Retry $retry_count/$max_retries in ${wait_time}s..."
      sleep "$wait_time"
      (( wait_time *= 2 ))
      continue
    fi

    if printf '%s\n' "$response" | jq -e '.errors != null and (.errors | length > 0)' >/dev/null; then
      local error_msg
      error_msg=$(printf '%s\n' "$response" | jq -r '.errors[0].message // "Unknown GraphQL error"')

      if [[ "$error_msg" == *"Internal Server Error"* || "$error_msg" == *"Server Error"* || "$error_msg" == *"Too Many Requests"* ]]; then
        (( retry_count++ ))
        _log "Transient API error ($error_msg). Retry $retry_count/$max_retries in ${wait_time}s..."
        sleep "$wait_time"
        (( wait_time *= 2 ))
        continue
      fi

      _notify_critical "AniList API error" "$error_msg"
      return 1
    fi

    printf '%s\n' "$response"
    return 0
  done

  _notify_critical "AniList API failed" "Maximum retries reached ($max_retries)"
  return 1
}

# --- GraphQL Queries & Mutations ---

readonly QUERY_MEDIA_LIST_COLLECTION='
query ($userName: String, $status: MediaListStatus) {
  MediaListCollection(userName: $userName, type: ANIME, status: $status) {
    lists {
      name
      entries {
        id
        progress
        score
        media {
          id
          title {
            romaji
          }
          status
          format
          episodes
          averageScore
          nextAiringEpisode {
            episode
            airingAt
          }
        }
      }
    }
  }
}
'

readonly QUERY_SCHEDULE='
query ($search: String) {
  Media(search: $search, type: ANIME) {
    nextAiringEpisode {
      episode
      airingAt
    }
  }
}
'

readonly QUERY_SEARCH='
query ($search: String) {
  Page(perPage: 10) {
    media(search: $search, type: ANIME) {
      id
      title {
        romaji
      }
      mediaListEntry {
        id
        progress
      }
    }
  }
}
'

readonly MUTATION_SAVE_MEDIA_LIST_ENTRY='
mutation ($id: Int, $mediaId: Int, $progress: Int, $status: MediaListStatus) {
  SaveMediaListEntry(id: $id, mediaId: $mediaId, progress: $progress, status: $status) {
    id
    progress
    status
  }
}
'

readonly MUTATION_SAVE_MEDIA_LIST_ENTRY_WITH_SCORE='
mutation ($id: Int, $mediaId: Int, $progress: Int, $status: MediaListStatus, $score: Float) {
  SaveMediaListEntry(id: $id, mediaId: $mediaId, progress: $progress, status: $status, score: $score) {
    id
    progress
    status
    score
  }
}
'

readonly QUERY_NEW_SEARCH='
query ($search: String, $season: MediaSeason, $seasonYear: Int, $genre: String, $format: MediaFormat) {
  Page(perPage: 10) {
    media(search: $search, season: $season, seasonYear: $seasonYear, genre: $genre, format: $format, type: ANIME) {
      id
      title {
        romaji
        english
        native
      }
    }
  }
}
'

readonly QUERY_BINGE='
query ($userName: String) {
  MediaListCollection(userName: $userName, type: ANIME, status: CURRENT) {
    lists {
      name
      entries {
        progress
        media {
          id
          episodes
          status
          title {
            romaji
          }
          relations {
            edges {
              relationType
              node {
                id
                status
                title {
                  romaji
                }
              }
            }
          }
        }
      }
    }
  }
}
'

readonly QUERY_SCHEDULE_CHECK='
query ($userName: String) {
  MediaListCollection(userName: $userName, type: ANIME, status_in: [PLANNING, CURRENT]) {
    lists {
      entries {
        media {
          id
          title {
            romaji
          }
          nextAiringEpisode {
            episode
            airingAt
          }
        }
      }
    }
  }
}
'

readonly QUERY_USER_RECOMMENDATIONS='
query {
  Page(page: 1, perPage: 20) {
    recommendations(sort: RATING_DESC) {
      id
      mediaRecommendation {
        id
        title {
          romaji
          english
          native
        }
        type
      }
    }
  }
}
'

readonly QUERY_ALL_USER_MEDIA='
query ($userName: String) {
  MediaListCollection(userName: $userName, type: ANIME) {
    lists {
      entries {
        media {
          id
        }
      }
    }
  }
}
'

readonly QUERY_NEXT_AIRING_EPISODE='
query ($mediaId: Int) {
  Media(id: $mediaId, type: ANIME) {
    nextAiringEpisode {
      episode
    }
  }
}
'

readonly MUTATION_SAVE_REVIEW='
mutation ($mediaId: Int, $body: String, $summary: String, $score: Int, $private: Boolean) {
  SaveReview(mediaId: $mediaId, body: $body, summary: $summary, score: $score, private: $private) {
    id
  }
}
'

readonly QUERY_MEDIA_BY_ID='
query ($id: Int) {
  Media(id: $id, type: ANIME) {
    id
    title {
      romaji
    }
    mediaListEntry {
      id
      progress
    }
  }
}
'

readonly QUERY_UNWATCHED_AIRING='
query ($userName: String) {
  MediaListCollection(userName: $userName, type: ANIME, status_in: [CURRENT]) {
    lists {
      entries {
        progress
        media {
          title {
            romaji
          }
          status
          episodes
          nextAiringEpisode {
            episode
            airingAt
          }
        }
      }
    }
  }
}
'

readonly QUERY_ENGLISH_TITLE='
query ($id: Int) {
  Media(id: $id, type: ANIME) {
    title {
      english
    }
  }
}
'

# --- Helper Functions (Backward-Compatible API) ---

get_media_list_collection_query() { printf '%s\n' "$QUERY_MEDIA_LIST_COLLECTION"; }
get_schedule_query()            { printf '%s\n' "$QUERY_SCHEDULE"; }
get_search_query()              { printf '%s\n' "$QUERY_SEARCH"; }
get_save_media_list_entry_mutation() { printf '%s\n' "$MUTATION_SAVE_MEDIA_LIST_ENTRY"; }
get_save_media_list_entry_mutation_with_score() { printf '%s\n' "$MUTATION_SAVE_MEDIA_LIST_ENTRY_WITH_SCORE"; }
get_new_search_query()          { printf '%s\n' "$QUERY_NEW_SEARCH"; }
get_binge_query()               { printf '%s\n' "$QUERY_BINGE"; }
get_schedule_check_query()      { printf '%s\n' "$QUERY_SCHEDULE_CHECK"; }
get_user_recommendations_query(){ printf '%s\n' "$QUERY_USER_RECOMMENDATIONS"; }
get_all_user_media_query()      { printf '%s\n' "$QUERY_ALL_USER_MEDIA"; }
get_next_airing_episode_query() { printf '%s\n' "$QUERY_NEXT_AIRING_EPISODE"; }
get_save_review_mutation()      { printf '%s\n' "$MUTATION_SAVE_REVIEW"; }
get_media_by_id_query()         { printf '%s\n' "$QUERY_MEDIA_BY_ID"; }
get_unwatched_airing_query()    { printf '%s\n' "$QUERY_UNWATCHED_AIRING"; }

get_next_airing_episode() {
  local media_id="${1:?media_id is required}"
  local variables response
  variables=$(jq -n --argjson mediaId "$media_id" '{mediaId: $mediaId}')
  response=$(call_api "$QUERY_NEXT_AIRING_EPISODE" "$variables") || return 1
  printf '%s\n' "$response" | jq -r '.data.Media.nextAiringEpisode.episode // empty'
}

get_english_title() {
  local media_id="${1:?media_id is required}"
  local variables response
  variables=$(jq -n --argjson id "$media_id" '{id: $id}')
  response=$(call_api "$QUERY_ENGLISH_TITLE" "$variables") || return 1
  printf '%s\n' "$response" | jq -r '.data.Media.title.english // empty'
}
