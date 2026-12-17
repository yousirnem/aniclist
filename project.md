# Anilist CLI Project Context

This project is a Bash-based CLI tool for managing anime watching progress via the AniList API and playing episodes using `ani-cli` and `mpv`.

## Project Structure

- `bin/anilist`: Main entry point. Dispatches commands to library scripts.
- `lib/`: Core logic implemented as Bash scripts.
    - `api.sh`: AniList GraphQL API interactions.
    - `auth.sh`: OAuth2 authentication with AniList.
    - `config.sh`: Global configuration, paths, and settings.
    - `utils.sh`: Helper functions for normalization and name mapping.
    - `watching.sh`: Main logic for episode availability checking and playback.
    - `list_status.sh`: Handles viewing and moving anime from PAUSED/DROPPED to WATCHING.
    - `preload.sh`: Scrapes next episode URL for preloading in mpv.
    - `discord_rpc.py`: Python helper for Discord Rich Presence.
    - `*cmd.sh`: Implementation of various subcommands.
- `mpv/`: Custom Lua scripts for `mpv` integration.
    - `anilist-update.lua`: Progress tracking.
    - `auto-skip.lua`: Intro/outro skipping logic with countdowns and preloading.
    - `skip-capture.lua`: HUD for adjusting skip timings.
    - `discord-rpc.lua`: Discord Rich Presence integration.
- `anilist.desktop`: Desktop entry for the application.
- `install.sh`: Installation script.

## Core Technologies

- **Shell**: Bash 4+
- **API**: AniList GraphQL API
- **Media Player**: mpv (with custom Lua scripts)
- **Episode Sourcing**: `ani-cli`
- **UI**: `rofi` for menus, `notify-send` / `dunstify` for notifications.
- **Data Handling**: `jq` for JSON processing.

## Key Workflows

1. **Authentication**: Handled by `lib/auth.sh`, stores tokens in `~/.local/share/anilist/data/`.
2. **Watching**: `lib/watching.sh` fetches the "CURRENT" list from AniList, checks availability via `ani-cli`, and presents a menu via `rofi`.
3. **Progress Update**: Integrated into `mpv` via Lua scripts that likely call back to the library or use `curl` directly to update AniList.

## Development Standards

- **Error Handling**: Use `set -euo pipefail` in scripts.
- **Logging**: Append to `$LOG_FILE` (defined in `config.sh`).
- **Dependencies**: Always check for `curl`, `jq`, `mpv`, `rofi`, `notify-send`, and `ani-cli`.
- **API**: Use `call_api` in `lib/api.sh` for all AniList interactions.
- **Conventions**: Library scripts are sourced by the main binary or other scripts. Use `PROJECT_ROOT` to resolve paths.
