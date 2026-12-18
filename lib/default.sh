#!/usr/bin/env bash
set -euo pipefail

echo "Usage: aniclist [command]"
echo ""
echo "Available commands:"
echo "  watching  - Watch an episode from your current Watching list"
echo "  binge     - Binge watch a series from your Watching list"
echo "  planning  - Select and start a new anime from your Planning list"
echo "  new       - Search for and start a completely new anime"
echo "  score     - Rate an anime from your list"
echo "  review    - Write a review for an anime"
echo "  config    - Edit Anilist CLI configuration settings"
echo "  waybar    - Output JSON data for Waybar module"
echo "  auth      - Re-authenticate with AniList"
echo "  debug     - Check dependencies and view logs"
echo ""
echo "Run without arguments to see this help message."
