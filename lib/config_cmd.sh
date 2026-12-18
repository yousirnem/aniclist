#!/usr/bin/env bash

# Function to list all settings
list_settings() {
    if [[ -f "$SETTINGS_FILE" ]]; then
        echo "Current Settings:"
        jq -r 'to_entries | .[] | "  \(.key): \(.value)"' "$SETTINGS_FILE"
    else
        echo "No settings configured yet."
    fi
}

# Main command logic
case "${2:-}" in
    set)
        if [[ -z "${3:-}" || -z "${4:-}" ]]; then
            echo "Usage: aniclist config set <key> <value>"
            exit 1
        fi
        set_setting "$3" "$4"
        echo "✅ Setting '$3' updated to '$4'"
    ;;
    get)
        if [[ -z "${3:-}" ]]; then
            echo "Usage: aniclist config get <key>"
            exit 1
        fi
        get_setting "$3"
    ;;
    list|"")
        list_settings
    ;;
    *)
        echo "Unknown config subcommand: ${2:-}"
        echo "Available: set, get, list"
        exit 1
    ;;
esac
