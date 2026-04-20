#!/usr/bin/env bash

# Data and configuration paths (always in .local/share)
PREFIX="$HOME/.local/share/anilist"
DATA_DIR="$PREFIX/data"
CACHE_DIR="$PREFIX/cache"
LOGS_DIR="$PREFIX/logs"

# Code directories (can be overridden by the main script)
PROJECT_ROOT="${PROJECT_ROOT:-$(dirname "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)")}"
LIB_DIR="${LIB_DIR:-$PROJECT_ROOT/lib}"
MPV_DIR="$PROJECT_ROOT/mpv"

# External tools
ANI_CLI="ani-cli"
ANI_SKIP="ani-skip"
MPV="mpv"
ROFI="rofi"

# AniList API
API="https://graphql.anilist.co"
CLIENT_ID=""
CLIENT_SECRET=""
REDIRECT_URI="peace"
TOKEN_FILE="$DATA_DIR/anilist-token"
USER_FILE="$DATA_DIR/anilist-user"
LOG_FILE="$LOGS_DIR/anilist.log"
NEXT_RELEASE_CHECK_FILE="$CACHE_DIR/next_release_check.ts"
AIRING_DATA_CACHE_FILE="$CACHE_DIR/airing_data.json"
