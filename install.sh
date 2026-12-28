#!/usr/bin/env bash
# install.sh — local developer install
# For a system-wide Arch install use the PKGBUILD instead.
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

# Default to $HOME install; a package manager may override these
: "${DESTDIR:=}"
: "${PREFIX:=/usr}"

BIN_DIR="${DESTDIR}${PREFIX}/bin"
SHARE_DIR="${DESTDIR}${PREFIX}/share/aniclist"
PIXMAPS_DIR="${DESTDIR}${PREFIX}/share/pixmaps"
APPS_DIR="${DESTDIR}${PREFIX}/share/applications"

# Resolve real user's home when invoked via sudo (unless DESTDIR is set)
TARGET_HOME="${HOME:-}"
TARGET_USER="${USER:-root}"
if [[ -z "$DESTDIR" && -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
    TARGET_USER="$SUDO_USER"
    TARGET_HOME="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
fi

install_missing_deps() {
    local deps=(curl jq mpv ani-cli wofi)
    local repo_pkgs=()
    local aur_pkgs=()
    local dep

    for dep in "${deps[@]}"; do
        if ! command -v "$dep" >/dev/null 2>&1; then
            if [[ "$dep" == "ani-cli" ]]; then
                aur_pkgs+=("$dep")
            else
                repo_pkgs+=("$dep")
            fi
        fi
    done

    if (( ${#repo_pkgs[@]} > 0 )) && command -v pacman >/dev/null 2>&1; then
        echo "📦 Installing repo dependencies: ${repo_pkgs[*]}"
        pacman -S --needed --noconfirm "${repo_pkgs[@]}"
    fi

    if (( ${#aur_pkgs[@]} > 0 )); then
        local aur_helper=""
        for helper in paru yay; do
            if command -v "$helper" >/dev/null 2>&1; then
                aur_helper="$helper"
                break
            fi
        done

        if [[ -n "$aur_helper" && "$TARGET_USER" != "root" ]]; then
            echo "📦 Installing AUR dependencies via $aur_helper: ${aur_pkgs[*]}"
            sudo -u "$TARGET_USER" "$aur_helper" -S --needed --noconfirm "${aur_pkgs[@]}"
        else
            echo "⚠️  Cannot auto-install AUR packages (${aur_pkgs[*]}) as root without SUDO_USER/paru/yay." >&2
        fi
    fi
}

check_deps() {
    echo ""
    echo "🔍 Checking dependencies..."
    local deps=(curl jq mpv ani-cli wofi)
    for dep in "${deps[@]}"; do
        command -v "$dep" >/dev/null 2>&1 || echo "  ⚠️  $dep not found"
    done
}

run_auth() {
    local auth_cmd=("$BIN_DIR/aniclist" auth)
    if [[ ! -x "${auth_cmd[0]}" ]]; then
        auth_cmd=(aniclist auth)
    fi

    echo ""
    echo "🔐 Starting AniList authentication..."
    if [[ "$(id -u)" -eq 0 && "$TARGET_USER" != "root" ]]; then
        local uid
        uid="$(id -u "$TARGET_USER")"
        env \
            HOME="$TARGET_HOME" \
            USER="$TARGET_USER" \
            XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}" \
            DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$uid/bus}" \
            sudo -u "$TARGET_USER" --preserve-env=XDG_RUNTIME_DIR,DBUS_SESSION_BUS_ADDRESS "${auth_cmd[@]}"
    else
        "${auth_cmd[@]}"
    fi
}

install_missing_deps

echo "🚀 Installing aniclist-cli from $REPO_ROOT"
echo "   PREFIX=$PREFIX  DESTDIR=${DESTDIR:-<none>}"

# 1. Directories
echo "📁 Creating directories..."
mkdir -p "$BIN_DIR" "$SHARE_DIR/lib" "$PIXMAPS_DIR" "$APPS_DIR"

# 2. Main executable → /usr/bin/aniclist
echo "📋 Installing binary..."
install -Dm755 "$REPO_ROOT/bin/aniclist" "$BIN_DIR/aniclist"

# 3. Library scripts → /usr/share/aniclist/lib/
echo "📋 Installing lib scripts..."
shopt -s nullglob
lib_files=("$REPO_ROOT/lib/"*.sh "$REPO_ROOT/lib/"*.py)
shopt -u nullglob
if (( ${#lib_files[@]} > 0 )); then
    install -Dm755 -t "$SHARE_DIR/lib/" "${lib_files[@]}"
else
    echo "⚠️  No .sh/.py files found in lib/" >&2
fi

# 4. MPV Lua scripts → ~/.config/mpv/scripts/
echo "📋 Installing mpv scripts..."
MPV_CFG_DIR="${TARGET_HOME}/.config/mpv"
MPV_SCRIPTS_DIR="${MPV_CFG_DIR}/scripts"
mkdir -p "$MPV_SCRIPTS_DIR"

shopt -s nullglob
mpv_files=("$REPO_ROOT/mpv/"*.lua)
shopt -u nullglob
if (( ${#mpv_files[@]} > 0 )); then
    install -Dm644 -t "$MPV_SCRIPTS_DIR/" "${mpv_files[@]}"
else
    echo "⚠️  No .lua files found in $REPO_ROOT/mpv/" >&2
fi

if [[ -z "$DESTDIR" && "$TARGET_USER" != "root" && -n "$TARGET_HOME" ]]; then
    chown -R "$TARGET_USER:$(id -gn "$TARGET_USER")" "$MPV_CFG_DIR"
fi

# 5. Desktop file → /usr/share/applications/aniclist.desktop
echo "📋 Installing desktop entry..."
install -Dm644 "$REPO_ROOT/aniclist.desktop" "$APPS_DIR/aniclist.desktop"

# 6. Icon → /usr/share/pixmaps/aniclist.png  (if present in repo)
if [[ -f "$REPO_ROOT/aniclist.png" ]]; then
    echo "📋 Installing icon..."
    install -Dm644 "$REPO_ROOT/aniclist.png" "$PIXMAPS_DIR/aniclist.png"
fi

# 7. First-run: set up user credential template if running as a real user
created_config=0
if [[ -z "$DESTDIR" && -n "$TARGET_HOME" && "$PREFIX" == "/usr" ]]; then
    USER_CFG_DIR="$TARGET_HOME/.config/aniclist"
    USER_CFG_FILE="$USER_CFG_DIR/config.sh"
    if [[ ! -f "$USER_CFG_FILE" ]]; then
        echo ""
        echo "📝 Creating credential template at $USER_CFG_FILE"
        mkdir -p "$USER_CFG_DIR"
        chmod 700 "$USER_CFG_DIR"
        cat > "$USER_CFG_FILE" <<'EOF'
# AniList CLI — user credentials
# Get these from https://anilist.co/settings/developer
# Set the redirect URI in your AniList app to exactly: peace

CLIENT_ID="your_client_id_here"
CLIENT_SECRET="your_client_secret_here"
REDIRECT_URI="peace"
EOF
        chmod 600 "$USER_CFG_FILE"
        if [[ "$TARGET_USER" != "root" ]]; then
            chown -R "$TARGET_USER:$(id -gn "$TARGET_USER")" "$USER_CFG_DIR"
        fi
        created_config=1
        echo "   Edit $USER_CFG_FILE before authenticating."
    fi
fi

# 8. Dependency check
check_deps

echo ""
echo "✅ Installation complete!"

# 9. Automatic auth on interactive local installs
if [[ -z "$DESTDIR" && "$PREFIX" == "/usr" && -t 0 ]]; then
    if (( created_config )); then
        read -r -p "Open 'aniclist auth' now after editing config.sh? [y/N] " ans
        [[ "$ans" =~ ^[Yy]$ ]] && run_auth
    else
        run_auth
    fi
else
    echo "   Run 'aniclist auth' to authenticate."
fi
