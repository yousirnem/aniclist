#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

# Call AniList API
call_api() {
  local query="$1"
  local variables="$2"
  local max_retries=3
  local retry_count=0
  local wait_time=2
  local headers=(-s -X POST -H "Content-Type: application/json")

  if [[ -f "$TOKEN_FILE" ]]; then
    ACCESS_TOKEN=$(< "$TOKEN_FILE")
    headers+=(-H "Authorization: Bearer $ACCESS_TOKEN")
  fi

  local json_payload
  json_payload=$(jq -n \
    --arg query "$query" \
    --argjson variables "$variables" \
    '{query: $query, variables: $variables}')

  echo "API Request: query=$query, variables=$variables" >> "$LOG_FILE"

  while (( retry_count < max_retries )); do
    local response
    local curl_exit_code=0
    
    response=$(curl "${headers[@]}" -d "$json_payload" "$API") || curl_exit_code=$?

    if (( curl_exit_code != 0 )); then
      echo "Curl failed with exit code $curl_exit_code. Retry $((retry_count + 1))/$max_retries..." >> "$LOG_FILE"
      (( retry_count++ ))
      sleep "$wait_time"
      continue
    fi

    echo "API Response: $response" >> "$LOG_FILE"

    if echo "$response" | jq -e '.errors' > /dev/null; then
      local error_msg
      error_msg=$(echo "$response" | jq -r '.errors[0].message')
      
      # Retry on server errors
      if [[ "$error_msg" == *"Internal Server Error"* || "$error_msg" == *"Server Error"* ]]; then
        echo "API returned server error: $error_msg. Retry $((retry_count + 1))/$max_retries..." >> "$LOG_FILE"
        (( retry_count++ ))
        sleep "$wait_time"
        continue
      fi

      dunstify -u critical "AniList API error" "$error_msg"
      return 1
    fi

    echo "$response"
    return 0
  done

  dunstify -u critical "AniList API failed" "Maximum retries reached ($max_retries)"
  return 1
}

# Get query for media list collection
get_media_list_collection_query() {
  cat << 'EOF'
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
EOF
}

# Get query for airing schedule
get_schedule_query() {
  cat << 'EOF'
query ($search: String) {
  Media(search: $search, type: ANIME) {
    nextAiringEpisode {
      episode
      airingAt
    }
  }
}
EOF
}

# Get query for search
get_search_query() {
  cat << 'EOF'
query ($search: String) {
  Page(perPage: 10) {
    media(search: $search, type: ANIME) {
      id
      title { romaji }
      mediaListEntry {
        id
        progress
      }
    }
  }
}
EOF
}

# Get mutation for saving media list entry
get_save_media_list_entry_mutation() {
  cat << 'EOF'
mutation ($id: Int, $mediaId: Int, $progress: Int, $status: MediaListStatus) {
  SaveMediaListEntry(id: $id, mediaId: $mediaId, progress: $progress, status: $status) {
    id
    progress
    status
  }
}
EOF
}

# Get mutation for saving media list entry with score
get_save_media_list_entry_mutation_with_score() {
  cat << 'EOF'
mutation ($id: Int, $mediaId: Int, $progress: Int, $status: MediaListStatus, $score: Float) {
  SaveMediaListEntry(id: $id, mediaId: $mediaId, progress: $progress, status: $status, score: $score) {
    id
    progress
    status
    score
  }
}
EOF
}

# Get query for new search
get_new_search_query() {
  cat << 'EOF'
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
EOF
}

# Get query for binge command
get_binge_query() {
  cat << 'EOF'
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
EOF
}

get_schedule_check_query() {
  cat << 'EOF'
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
EOF
}

get_user_recommendations_query() {
  cat << 'EOF'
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
EOF
}

get_all_user_media_query() {
  cat << 'EOF'
query ($userName: String) {
  MediaListCollection(userName: $userName, type: ANIME, status_in: [PLANNING, CURRENT, COMPLETED, PAUSED, DROPPED]) {
    lists {
      entries {
        media {
          id
        }
      }
    }
  }
}
EOF
}

get_next_airing_episode_query() {
  cat << 'EOF'
query ($mediaId: Int) {
  Media(id: $mediaId, type: ANIME) {
    nextAiringEpisode {
      episode
    }
  }
}
EOF
}

get_next_airing_episode() {
  local media_id="$1"
  local query
  query=$(get_next_airing_episode_query)
  local variables
  variables=$(jq -n --argjson mediaId "$media_id" '{mediaId: $mediaId}')
  local response
  response=$(call_api "$query" "$variables")
  echo "$response" | jq -r '.data.Media.nextAiringEpisode.episode'
}


# Get mutation for saving review
get_save_review_mutation() {
  cat << 'EOF'
mutation ($mediaId: Int, $body: String, $summary: String, $score: Int, $private: Boolean) {
  SaveReview(mediaId: $mediaId, body: $body, summary: $summary, score: $score, private: $private) {
    id
  }
}
EOF
}

# Get query for media by ID
get_media_by_id_query() {
  cat << 'EOF2'
query ($id: Int) {
  Media(id: $id, type: ANIME) {
    id
    title { romaji }
    mediaListEntry {
      id
      progress
    }
  }
}
EOF2
}

get_unwatched_airing_query() {
  cat << 'INNER_EOF'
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
INNER_EOF
}
