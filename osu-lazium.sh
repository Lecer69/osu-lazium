#!/usr/bin/env bash
#   =======================================
#   osu-lazium
#   Install and manage osu!(lazer)
#   =======================================

LAZIUM_VERSION="1.1.0"

# Where --update fetches the script when it is not running from a git checkout
REPO_OWNER="Lecer69"
REPO_NAME="osu-lazium"
RAW_URL="https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/main/osu-lazium.sh"

# osu!lazer upstream
OSU_REPO="ppy/osu"
APPIMAGE_NAME="osu.AppImage"
ICON_URL="https://raw.githubusercontent.com/ppy/osu/master/assets/lazer.png"

# lazer-but-fast (unofficial performance build; installed separately)
LBF_REPO="shavitush/lazer-but-fast"
LBF_APPIMAGE_NAME="lazer-but-fast-x86_64.AppImage"

# Paths (XDG-aware)
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
BINDIR="${BINDIR:-$HOME/.local/bin}"

INSTALL_DIR="$XDG_DATA_HOME/osu-lazium"
APPIMAGE="$INSTALL_DIR/$APPIMAGE_NAME"
LAUNCHER="$INSTALL_DIR/launch"
ICON_FILE="$INSTALL_DIR/osu-lazium.png"
CHANNEL_FILE="$INSTALL_DIR/channel"
VERSION_FILE="$INSTALL_DIR/version"

CONFIG_DIR="$XDG_CONFIG_HOME/osu-lazium"
CONFIG_FILE="$CONFIG_DIR/config"
DEFAULT_CONFIG_NAME="config.default"
BUNDLED_CONFIG="$INSTALL_DIR/$DEFAULT_CONFIG_NAME"

# osu!lazer's own data directory (beatmaps, skins, scores); never touched by --remove
OSU_DATA_DIR="$XDG_DATA_HOME/osu"

# Desktop entries (root-owned system location; overridable for testing)
SYSTEM_DESKTOP_DIR="${SYSTEM_DESKTOP_DIR:-/usr/share/applications}"
DESKTOP_NAME="osu-lazer.desktop"
URI_DESKTOP_NAME="osu-lazer-uri-handler.desktop"
SYSTEM_DESKTOP="$SYSTEM_DESKTOP_DIR/$DESKTOP_NAME"
SYSTEM_URI_DESKTOP="$SYSTEM_DESKTOP_DIR/$URI_DESKTOP_NAME"

# lazer-but-fast lives under the main install dir but keeps its own AppImage and launcher
LBF_INSTALL_DIR="$INSTALL_DIR/lazer-but-fast"
LBF_APPIMAGE="$LBF_INSTALL_DIR/$LBF_APPIMAGE_NAME"
LBF_LAUNCHER="$LBF_INSTALL_DIR/launch"
LBF_VERSION_FILE="$LBF_INSTALL_DIR/version"
LBF_DESKTOP_NAME="lazer-but-fast.desktop"
SYSTEM_LBF_DESKTOP="$SYSTEM_DESKTOP_DIR/$LBF_DESKTOP_NAME"

SCRIPT_IN_BIN="$BINDIR/osu-lazium"
SCRPATH="${BASH_SOURCE[0]:-$0}"
[ -f "$SCRPATH" ] && SCRPATH="$(readlink -f -- "$SCRPATH" 2>/dev/null || printf '%s' "$SCRPATH")"
SCRDIR="$(cd -- "$(dirname -- "$SCRPATH")" 2>/dev/null && pwd || dirname -- "$SCRPATH")"

#   =====================================
#   =====================================
#          LOGGING / HELPERS
#   =====================================
#   =====================================

Info() {
    printf '\033[1;34mosu-lazium:\033[0m %s\n' "$*"
}

Warning() {
    printf '\033[0;33mosu-lazium (warning):\033[0m %s\n' "$*" >&2
}

Error() {
    printf '\033[1;31mosu-lazium (error):\033[0m %s\n' "$*" >&2
}

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || { Error "Missing required command: $1"; return 1; }
}

# Run a command as root only when needed (for /usr/share/applications)
run_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        sudo "$@"
    else
        Error "sudo is required to modify $SYSTEM_DESKTOP_DIR"
        return 1
    fi
}

# Quote one argument for a desktop entry Exec= line
desktop_exec_quote() {
    local s="$1"
    s="${s//%/%%}"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//\`/\\\`}"
    s="${s//\$/\\\$}"
    printf '"%s"' "$s"
}

# Locate the default config shipped in the repo, or the copy bundled at install
find_default_config() {
    local candidate
    for candidate in "$SCRDIR/$DEFAULT_CONFIG_NAME" "$BUNDLED_CONFIG"; do
        if [ -r "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

# Download the osu!lazer icon (best effort)
download_icon() {
    if curl -fsSL -o "$ICON_FILE.tmp" "$ICON_URL" 2>/dev/null; then
        mv -f "$ICON_FILE.tmp" "$ICON_FILE"
    else
        rm -f "$ICON_FILE.tmp"
        Warning "Could not download the osu!lazer icon; desktop entries will use the fallback name"
        return 1
    fi
}

# Install the osu-lazium command itself into BINDIR
install_command() {
    if [ ! -f "$SCRPATH" ]; then
        Warning "Script path unavailable (piped execution?); skipped installing the osu-lazium command"
        return 0
    fi
    if [ "$SCRPATH" != "$SCRIPT_IN_BIN" ]; then
        mkdir -p "$BINDIR"
        if install -m755 "$SCRPATH" "$SCRIPT_IN_BIN"; then
            Info "Installed command: $SCRIPT_IN_BIN"
        else
            Warning "Could not install command to $SCRIPT_IN_BIN"
        fi
    fi
    case ":$PATH:" in
        *":$BINDIR:"*) ;;
        *) Warning "$BINDIR is not in your PATH; add it to use 'osu-lazium' from anywhere" ;;
    esac
}

# Write the launcher that applies the config and executes the AppImage in place
# Usage: write_launcher <launcher-path> <appimage-filename> <install-hint>
write_launcher() {
    local launcher="$1" appimage_name="$2" install_hint="$3" content
    content="$(cat <<'EOF'
#!/usr/bin/env bash
# Generated by osu-lazium. Re-run --install or --lazer-but-fast to regenerate.
LAUNCHER_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
APPIMAGE="$LAUNCHER_DIR/@APPIMAGE_NAME@"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/osu-lazium/config"
PRE_CMD=""
EXTRA_ARGS=()

if [ -r "$CONFIG" ]; then
    set -a
    # shellcheck disable=SC1090
    . "$CONFIG"
    set +a
fi

if [ ! -x "$APPIMAGE" ]; then
    echo "osu-lazium: AppImage not found: $APPIMAGE (run: @INSTALL_HINT@)" >&2
    exit 1
fi

pre=()
if [ -n "${PRE_CMD:-}" ]; then
    read -r -a pre <<< "$PRE_CMD"
fi

exec env "${pre[@]}" "$APPIMAGE" "${EXTRA_ARGS[@]}" "$@"
EOF
)"
    content="${content//@APPIMAGE_NAME@/$appimage_name}"
    content="${content//@INSTALL_HINT@/$install_hint}"
    printf '%s\n' "$content" > "$launcher" || return 1
    chmod +x "$launcher"
}

# Print the latest release tag for a channel ("lazer" or "tachyon")
latest_tag() {
    local channel="$1" releases tags
    releases="$(curl -fsSL "https://api.github.com/repos/${OSU_REPO}/releases?per_page=100")" || return 1
    tags="$(printf '%s\n' "$releases" \
        | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' \
        | sed -E 's/.*"([^"]+)"$/\1/')"
    printf '%s\n' "$tags" | grep -E -- "-${channel}$" | head -n 1
}

#   =====================================
#   =====================================
#            INSTALL
#   =====================================
#   =====================================

Install() {
    require_cmd curl || return 1

    if [ "$(uname -m)" != "x86_64" ]; then
        Error "osu!lazer AppImage is x86_64 only (detected: $(uname -m))"
        return 1
    fi

    local lazer_tag tachyon_tag channel tag
    Info "Fetching latest osu!lazer releases..."
    lazer_tag="$(latest_tag lazer)" || { Error "Could not reach GitHub API for ppy/osu releases"; return 1; }
    tachyon_tag="$(latest_tag tachyon)" || { Error "Could not reach GitHub API for ppy/osu releases"; return 1; }
    if [ -z "$lazer_tag" ] || [ -z "$tachyon_tag" ]; then
        Error "Could not find the latest release tags on ppy/osu"
        return 1
    fi

    if [ -t 0 ]; then
        while :; do
            printf '\nSelect the osu!lazer release channel:\n'
            printf '  1) Lazer (stable)          %s\n' "$lazer_tag"
            printf '  2) Tachyon (experimental)  %s\n' "$tachyon_tag"
            printf 'Choice [1]: '
            local choice=""
            read -r choice || choice=""
            case "${choice:-1}" in
                1|lazer|Lazer) channel="lazer"; tag="$lazer_tag"; break ;;
                2|tachyon|Tachyon) channel="tachyon"; tag="$tachyon_tag"; break ;;
                *) Warning "Invalid choice: $choice" ;;
            esac
        done
    else
        channel="lazer"
        tag="$lazer_tag"
        Info "Non-interactive input: selecting Lazer (stable), $tag"
    fi

    if [ -f "$APPIMAGE" ]; then
        Info "Reinstalling over existing install in $INSTALL_DIR"
    fi
    mkdir -p "$INSTALL_DIR" || { Error "Could not create $INSTALL_DIR"; return 1; }

    local url="https://github.com/${OSU_REPO}/releases/download/${tag}/${APPIMAGE_NAME}"
    local tmp
    tmp="$(mktemp "$INSTALL_DIR/.osu.AppImage.XXXXXX")" || { Error "Could not create a temporary file in $INSTALL_DIR"; return 1; }

    Info "Downloading osu!lazer $tag..."
    local curl_opts=(-fL)
    [ -t 2 ] && curl_opts+=(--progress-bar) || curl_opts+=(-sS)
    if ! curl "${curl_opts[@]}" -o "$tmp" "$url"; then
        rm -f "$tmp"
        Error "Download failed: $url"
        return 1
    fi
    chmod +x "$tmp" || { rm -f "$tmp"; return 1; }
    mv -f "$tmp" "$APPIMAGE" || { rm -f "$tmp"; Error "Could not install AppImage to $APPIMAGE"; return 1; }
    printf '%s\n' "$channel" > "$CHANNEL_FILE"
    printf '%s\n' "$tag" > "$VERSION_FILE"

    # Icon (best effort; absolute path in the desktop entries)
    download_icon || true

    # Launcher
    write_launcher "$LAUNCHER" "$APPIMAGE_NAME" "osu-lazium --install" \
        || { Error "Could not write launcher: $LAUNCHER"; return 1; }

    # Config (only created if missing, so reinstall keeps settings)
    mkdir -p "$CONFIG_DIR"
    local default_cfg
    default_cfg="$(find_default_config)" || default_cfg=""
    if [ -n "$default_cfg" ]; then
        if [ "$default_cfg" != "$BUNDLED_CONFIG" ]; then
            install -m644 "$default_cfg" "$BUNDLED_CONFIG" \
                || Warning "Could not store default config at $BUNDLED_CONFIG"
        fi
        if [ ! -e "$CONFIG_FILE" ]; then
            install -m644 "$default_cfg" "$CONFIG_FILE" || { Error "Could not create $CONFIG_FILE"; return 1; }
            Info "Created default config: $CONFIG_FILE"
        fi
    elif [ ! -e "$CONFIG_FILE" ]; then
        Warning "Default config ($DEFAULT_CONFIG_NAME) not found; $CONFIG_FILE was not created"
    fi

    # Desktop entries
    local exec_q icon_value
    exec_q="$(desktop_exec_quote "$LAUNCHER")"
    if [ -f "$ICON_FILE" ]; then icon_value="$ICON_FILE"; else icon_value="osu-lazer"; fi

    local tmp_main tmp_uri
    tmp_main="$(mktemp)" || return 1
    tmp_uri="$(mktemp)" || { rm -f "$tmp_main"; return 1; }
    cat > "$tmp_main" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=osu! (Lazer)
GenericName=Rhythm Game
Comment=Free-to-win rhythm game
Exec=$exec_q %U
Icon=$icon_value
Terminal=false
Categories=Game;
EOF
    cat > "$tmp_uri" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=osu! (Lazer) URI handler
Comment=Handle osu:// links with osu!lazer
Exec=$exec_q %u
Icon=$icon_value
Terminal=false
NoDisplay=true
MimeType=x-scheme-handler/osu;
EOF

    Info "Installing desktop entries to $SYSTEM_DESKTOP_DIR (sudo)..."
    if ! run_root install -Dm644 "$tmp_main" "$SYSTEM_DESKTOP"; then
        rm -f "$tmp_main" "$tmp_uri"
        Error "Could not install $SYSTEM_DESKTOP"
        return 1
    fi
    if ! run_root install -Dm644 "$tmp_uri" "$SYSTEM_URI_DESKTOP"; then
        rm -f "$tmp_main" "$tmp_uri"
        Error "Could not install $SYSTEM_URI_DESKTOP"
        return 1
    fi
    rm -f "$tmp_main" "$tmp_uri"

    if command -v update-desktop-database >/dev/null 2>&1; then
        run_root update-desktop-database "$SYSTEM_DESKTOP_DIR" >/dev/null 2>&1 \
            || Warning "update-desktop-database failed; desktop entries may need a relogin"
    fi
    if command -v xdg-mime >/dev/null 2>&1; then
        xdg-mime default "$URI_DESKTOP_NAME" x-scheme-handler/osu >/dev/null 2>&1 \
            || Warning "Could not register the osu:// URI handler via xdg-mime"
    fi

    # Install the osu-lazium command itself
    install_command

    Info "osu!lazer $tag ($channel) installed at $APPIMAGE"
    Info "osu!lazer updates itself; 'osu-lazium --update' only updates this script."
    Info "Experimental build available separately: osu-lazium --lazer-but-fast"
    Info "Configure env vars / pre-commands with: osu-lazium --edit-config"
}

#   =====================================
#   =====================================
#           LAZER-BUT-FAST
#   =====================================
#   =====================================

# Print the latest lazer-but-fast release tag and Linux x86_64 AppImage URL (two lines)
lbf_latest_release() {
    local json tag url
    json="$(curl -fsSL --connect-timeout 10 --max-time 30 \
        "https://api.github.com/repos/${LBF_REPO}/releases/latest")" || return 1
    tag="$(printf '%s\n' "$json" \
        | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' \
        | sed -E 's/.*"([^"]+)"$/\1/' | head -n 1)"
    url="$(printf '%s\n' "$json" \
        | grep -oE '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*lazer-but-fast-x86_64\.AppImage"' \
        | sed -E 's/.*"([^"]+)"$/\1/' | head -n 1)"
    if [ -z "$tag" ] || [ -z "$url" ]; then
        return 1
    fi
    printf '%s\n%s\n' "$tag" "$url"
}

lbf_download() {
    local tag="$1" url="$2" tmp
    mkdir -p "$LBF_INSTALL_DIR" || { Error "Could not create $LBF_INSTALL_DIR"; return 1; }
    tmp="$(mktemp "$LBF_INSTALL_DIR/.lazer-but-fast.XXXXXX")" \
        || { Error "Could not create a temporary file in $LBF_INSTALL_DIR"; return 1; }
    local curl_opts=(-fL)
    [ -t 2 ] && curl_opts+=(--progress-bar) || curl_opts+=(-sS)
    Info "Downloading lazer-but-fast $tag..."
    if ! curl "${curl_opts[@]}" -o "$tmp" "$url"; then
        rm -f "$tmp"
        Error "Download failed: $url"
        return 1
    fi
    chmod +x "$tmp" || { rm -f "$tmp"; return 1; }
    mv -f "$tmp" "$LBF_APPIMAGE" \
        || { rm -f "$tmp"; Error "Could not install AppImage to $LBF_APPIMAGE"; return 1; }
    printf '%s\n' "$tag" > "$LBF_VERSION_FILE"
}

lbf_install_desktop_entry() {
    local exec_line icon_value tmp
    if [ -x "$SCRIPT_IN_BIN" ]; then
        exec_line="$(desktop_exec_quote "$SCRIPT_IN_BIN") --lazer-but-fast %U"
    else
        exec_line="$(desktop_exec_quote "$LBF_LAUNCHER") %U"
    fi
    if [ -f "$ICON_FILE" ]; then icon_value="$ICON_FILE"; else icon_value="osu-lazer"; fi

    tmp="$(mktemp)" || return 1
    cat > "$tmp" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=osu! (lazer-but-fast)
GenericName=Rhythm Game
Comment=Experimental performance-focused osu!lazer build (unofficial)
Exec=$exec_line
Icon=$icon_value
Terminal=false
Categories=Game;
EOF
    if [ -e "$SYSTEM_LBF_DESKTOP" ] && cmp -s "$tmp" "$SYSTEM_LBF_DESKTOP"; then
        rm -f "$tmp"
        return 0
    fi
    Info "Installing lazer-but-fast desktop entry to $SYSTEM_LBF_DESKTOP (sudo)..."
    if ! run_root install -Dm644 "$tmp" "$SYSTEM_LBF_DESKTOP"; then
        rm -f "$tmp"
        Error "Could not install $SYSTEM_LBF_DESKTOP"
        return 1
    fi
    rm -f "$tmp"
    if command -v update-desktop-database >/dev/null 2>&1; then
        run_root update-desktop-database "$SYSTEM_DESKTOP_DIR" >/dev/null 2>&1 \
            || Warning "update-desktop-database failed; the lazer-but-fast desktop entry may need a relogin"
    fi
}

# Ensure launcher, icon, command and desktop entry are present and current
lbf_setup_files() {
    mkdir -p "$LBF_INSTALL_DIR" || { Error "Could not create $LBF_INSTALL_DIR"; return 1; }
    write_launcher "$LBF_LAUNCHER" "$LBF_APPIMAGE_NAME" "osu-lazium --lazer-but-fast" \
        || { Error "Could not write launcher: $LBF_LAUNCHER"; return 1; }
    if [ ! -f "$ICON_FILE" ]; then
        download_icon || true
    fi
    install_command
    lbf_install_desktop_entry || true
}

LaunchLbf() {
    local -a launch_args=("$@")
    local installed_tag="" latest_info="" latest_tag="" latest_url="" answer=""

    if [ "$(uname -m)" != "x86_64" ]; then
        Error "lazer-but-fast AppImage is x86_64 only (detected: $(uname -m))"
        return 1
    fi

    if [ ! -x "$LBF_APPIMAGE" ]; then
        require_cmd curl || return 1
        Info "lazer-but-fast is not installed; fetching the latest release..."
        latest_info="$(lbf_latest_release)" \
            || { Error "Could not fetch the latest lazer-but-fast release from GitHub (${LBF_REPO})"; return 1; }
        latest_tag="$(printf '%s\n' "$latest_info" | sed -n '1p')"
        latest_url="$(printf '%s\n' "$latest_info" | sed -n '2p')"
        lbf_download "$latest_tag" "$latest_url" || return 1
        lbf_setup_files || return 1
        Info "Installed lazer-but-fast $latest_tag at $LBF_APPIMAGE"
    else
        lbf_setup_files || return 1

        [ -r "$LBF_VERSION_FILE" ] && installed_tag="$(cat "$LBF_VERSION_FILE")"
        installed_tag="${installed_tag:-unknown}"

        if command -v curl >/dev/null 2>&1; then
            if latest_info="$(lbf_latest_release)"; then
                latest_tag="$(printf '%s\n' "$latest_info" | sed -n '1p')"
                latest_url="$(printf '%s\n' "$latest_info" | sed -n '2p')"
                if [ "$latest_tag" != "$installed_tag" ]; then
                    if [ -t 0 ]; then
                        printf 'lazer-but-fast update available: %s -> %s. Update now? [Y/n]: ' \
                            "$installed_tag" "$latest_tag"
                        read -r answer || answer=""
                        case "$answer" in
                            ""|y|Y|yes|YES)
                                if ! lbf_download "$latest_tag" "$latest_url"; then
                                    Warning "Update failed; launching installed lazer-but-fast $installed_tag"
                                fi
                                ;;
                            *)
                                Info "Skipping update; launching lazer-but-fast $installed_tag."
                                ;;
                        esac
                    else
                        Info "lazer-but-fast update available ($installed_tag -> $latest_tag); run 'osu-lazium --lazer-but-fast' in a terminal to update"
                    fi
                fi
            else
                Warning "Could not check for lazer-but-fast updates; launching installed version"
            fi
        else
            Warning "curl not found; skipping lazer-but-fast update check"
        fi
    fi

    exec "$LBF_LAUNCHER" "${launch_args[@]}"
}

#   =====================================
#   =====================================
#              INFO
#   =====================================
#   =====================================

ShowInfo() {
    local channel="" version="" size=""
    [ -r "$CHANNEL_FILE" ] && channel="$(cat "$CHANNEL_FILE")"
    [ -r "$VERSION_FILE" ] && version="$(cat "$VERSION_FILE")"

    local appimage_state="not installed"
    if [ -x "$APPIMAGE" ]; then
        size="$(du -h -- "$APPIMAGE" 2>/dev/null | cut -f1)"
        appimage_state="installed (${size:-unknown size})"
    fi

    local launcher_state="missing"
    [ -x "$LAUNCHER" ] && launcher_state="present"
    local config_state="missing"
    [ -r "$CONFIG_FILE" ] && config_state="present"
    local desktop_state="missing"
    [ -e "$SYSTEM_DESKTOP" ] && desktop_state="installed"
    local uri_state="missing"
    [ -e "$SYSTEM_URI_DESKTOP" ] && uri_state="installed"
    local cmd_state="not installed"
    [ -e "$SCRIPT_IN_BIN" ] && cmd_state="installed"
    local data_state="not found"
    [ -d "$OSU_DATA_DIR" ] && data_state="present (kept by --remove)"

    local lbf_state="not installed" lbf_version="" lbf_size=""
    if [ -x "$LBF_APPIMAGE" ]; then
        lbf_size="$(du -h -- "$LBF_APPIMAGE" 2>/dev/null | cut -f1)"
        lbf_state="installed (${lbf_size:-unknown size})"
    fi
    [ -r "$LBF_VERSION_FILE" ] && lbf_version="$(cat "$LBF_VERSION_FILE")"
    local lbf_desktop_state="missing"
    [ -e "$SYSTEM_LBF_DESKTOP" ] && lbf_desktop_state="installed"

    printf '\n\033[1;34mosu-lazium\033[0m %s\n' "$LAZIUM_VERSION"
    printf '  %-18s %s\n' "script:" "$SCRPATH"
    printf '  %-18s %s\n' "install dir:" "$INSTALL_DIR"
    printf '  %-18s %s\n' "AppImage:" "$appimage_state"
    printf '  %-18s %s\n' "channel:" "${channel:-not set}"
    printf '  %-18s %s\n' "version:" "${version:-unknown} (tag at install; osu!lazer auto-updates)"
    printf '  %-18s %s\n' "launcher:" "$LAUNCHER ($launcher_state)"
    printf '  %-18s %s\n' "config:" "$CONFIG_FILE ($config_state)"
    printf '  %-18s %s\n' "desktop entry:" "$SYSTEM_DESKTOP ($desktop_state)"
    printf '  %-18s %s\n' "URI handler:" "$SYSTEM_URI_DESKTOP ($uri_state)"
    printf '  %-18s %s\n' "lazer-but-fast:" "$LBF_APPIMAGE ($lbf_state)"
    printf '  %-18s %s\n' "lbf version:" "${lbf_version:-not set}"
    printf '  %-18s %s\n' "lbf desktop:" "$SYSTEM_LBF_DESKTOP ($lbf_desktop_state)"
    printf '  %-18s %s\n' "command:" "$SCRIPT_IN_BIN ($cmd_state)"
    printf '  %-18s %s (%s)\n' "osu! data dir:" "$OSU_DATA_DIR" "$data_state"
    printf '\n'
}

#   =====================================
#   =====================================
#           EDIT CONFIG
#   =====================================
#   =====================================

EditConfig() {
    mkdir -p "$CONFIG_DIR"
    if [ ! -e "$CONFIG_FILE" ]; then
        local default_cfg
        if ! default_cfg="$(find_default_config)"; then
            Error "Default config ($DEFAULT_CONFIG_NAME) not found; run --install from the repo or create $CONFIG_FILE manually"
            return 1
        fi
        install -m644 "$default_cfg" "$CONFIG_FILE" || { Error "Could not create $CONFIG_FILE"; return 1; }
        Info "Created default config: $CONFIG_FILE"
    fi

    local editor="${EDITOR:-${VISUAL:-nano}}"
    local -a ed_cmd
    read -r -a ed_cmd <<< "$editor"
    if [ -z "${ed_cmd[0]:-}" ] || ! command -v "${ed_cmd[0]}" >/dev/null 2>&1; then
        if command -v nano >/dev/null 2>&1; then
            ed_cmd=(nano)
        elif command -v vi >/dev/null 2>&1; then
            ed_cmd=(vi)
        else
            Error "No editor found. Set \$EDITOR or edit $CONFIG_FILE manually."
            return 1
        fi
    fi

    "${ed_cmd[@]}" "$CONFIG_FILE"
}

#   =====================================
#   =====================================
#              UPDATE
#   =====================================
#   =====================================

Update() {
    local git_root=""
    if command -v git >/dev/null 2>&1; then
        git_root="$(git -C "$SCRDIR" rev-parse --show-toplevel 2>/dev/null)" || git_root=""
    fi

    if [ -n "$git_root" ] && [ -d "$git_root" ]; then
        Info "Updating osu-lazium from git checkout: $git_root"
        if ! git -C "$git_root" pull --ff-only; then
            Error "git pull failed in $git_root"
            return 1
        fi
        local repo_script="$git_root/osu-lazium.sh"
        if [ -f "$repo_script" ] && [ -e "$SCRIPT_IN_BIN" ] \
            && [ "$(readlink -f -- "$SCRIPT_IN_BIN")" != "$(readlink -f -- "$repo_script")" ]; then
            install -m755 "$repo_script" "$SCRIPT_IN_BIN" \
                && Info "Updated installed command: $SCRIPT_IN_BIN"
        fi
        Info "Script updated. osu!lazer itself is not touched (it auto-updates)."
        return 0
    fi

    require_cmd curl || return 1

    # Update either the installed command or the running script file
    local dest="$SCRPATH"
    [ -e "$SCRIPT_IN_BIN" ] && dest="$SCRIPT_IN_BIN"
    if [ ! -f "$dest" ]; then
        Error "Cannot locate the osu-lazium script to update"
        return 1
    fi
    dest="$(readlink -f -- "$dest" 2>/dev/null || printf '%s' "$dest")"
    local dest_dir
    dest_dir="$(dirname -- "$dest")"
    if [ ! -w "$dest_dir" ]; then
        Error "No write permission for $dest_dir; cannot update $dest"
        return 1
    fi

    Info "Downloading latest osu-lazium from $RAW_URL"
    local tmp
    tmp="$(mktemp "$dest_dir/.osu-lazium.XXXXXX")" || { Error "Could not create a temporary file in $dest_dir"; return 1; }
    if ! curl -fsSL -o "$tmp" "$RAW_URL"; then
        rm -f "$tmp"
        Error "Failed to download $RAW_URL"
        return 1
    fi
    if [ ! -s "$tmp" ] || ! bash -n "$tmp"; then
        rm -f "$tmp"
        Error "Downloaded script is empty or failed a syntax check; aborting update"
        return 1
    fi
    chmod +x "$tmp" || { rm -f "$tmp"; return 1; }
    if ! mv -f "$tmp" "$dest"; then
        rm -f "$tmp"
        Error "Could not replace $dest"
        return 1
    fi
    Info "Script updated: $dest. osu!lazer itself is not touched (it auto-updates)."
}

#   =====================================
#   =====================================
#              REMOVE
#   =====================================
#   =====================================

Remove() {
    if [ -t 0 ]; then
        printf 'This will remove osu!lazer, lazer-but-fast, their launchers, desktop entries and the osu-lazium command.\n'
        printf 'Beatmaps, skins, scores and settings in %s will be KEPT.\n' "$OSU_DATA_DIR"
        printf 'Continue? [y/N]: '
        local confirm=""
        read -r confirm || confirm=""
        case "$confirm" in
            y|Y|yes|YES) ;;
            *) Info "Cancelled."; return 0 ;;
        esac
    fi

    if [ -e "$SYSTEM_DESKTOP" ] || [ -e "$SYSTEM_URI_DESKTOP" ] || [ -e "$SYSTEM_LBF_DESKTOP" ]; then
        Info "Removing desktop entries from $SYSTEM_DESKTOP_DIR (sudo)..."
        run_root rm -f "$SYSTEM_DESKTOP" "$SYSTEM_URI_DESKTOP" "$SYSTEM_LBF_DESKTOP" \
            || Warning "Could not remove desktop entries from $SYSTEM_DESKTOP_DIR"
        if command -v update-desktop-database >/dev/null 2>&1; then
            run_root update-desktop-database "$SYSTEM_DESKTOP_DIR" >/dev/null 2>&1 || true
        fi
    fi

    if [ -e "$INSTALL_DIR" ]; then
        Info "Removing osu!lazer and lazer-but-fast files: $INSTALL_DIR"
        rm -rf -- "$INSTALL_DIR" || { Error "Could not remove $INSTALL_DIR"; return 1; }
    fi

    if [ -e "$SCRIPT_IN_BIN" ]; then
        Info "Removing command: $SCRIPT_IN_BIN"
        rm -f -- "$SCRIPT_IN_BIN"
    fi

    Info "osu!lazer uninstalled."
    [ -d "$OSU_DATA_DIR" ] && Info "Preserved beatmaps and data: $OSU_DATA_DIR"
    [ -e "$CONFIG_FILE" ] && Info "Preserved launcher config: $CONFIG_FILE"
    Info "Reinstall with: osu-lazium --install"
}

#   =====================================
#   =====================================
#               HELP
#   =====================================
#   =====================================

Help() {
    cat <<EOF
osu-lazium ${LAZIUM_VERSION} - install and manage osu!(lazer) on Linux

Usage: osu-lazium [OPTION]

Running without an option launches osu!lazer with the configured environment.

Options:
  --install        Download osu!lazer (Lazer stable or Tachyon), install the
                   AppImage, desktop entries, URI handler and this command
  --info           Show install paths, channel, version and status
  --edit-config    Edit launcher config (env vars, pre-commands like gamemoderun)
  --update         Update the osu-lazium script only (osu!lazer auto-updates)
  --lazer-but-fast Install on first run and launch lazer-but-fast (unofficial
                   performance build by shavitush).
  --remove         Uninstall osu!lazer and lazer-but-fast; keeps beatmaps and user data
  --help, -h       Show this help

Locations:
  AppImage:      $APPIMAGE
  Launcher:      $LAUNCHER
  Config:        $CONFIG_FILE
  Desktop:       $SYSTEM_DESKTOP
                 $SYSTEM_URI_DESKTOP
  LBF AppImage:  $LBF_APPIMAGE
  LBF Desktop:   $SYSTEM_LBF_DESKTOP
  Command:       $SCRIPT_IN_BIN
  osu! data:     $OSU_DATA_DIR (never removed by --remove)

The AppImage is run in place and never extracted, so osu!lazer's built-in
updater keeps working. Desktop entries are installed system-wide with sudo.
EOF
}

#   =====================================
#   =====================================
#            MAIN
#   =====================================
#   =====================================

case "${1:-}" in
    --install|install)
        Install
        ;;
    --info|info)
        ShowInfo
        ;;
    --edit-config|edit-config)
        EditConfig
        ;;
    --update|update)
        Update
        ;;
    --lazer-but-fast|lazer-but-fast)
        LaunchLbf "${@:2}"
        ;;
    --remove|remove)
        Remove
        ;;
    --help|-h|help)
        Help
        ;;
    "")
        if [ -x "$LAUNCHER" ]; then
            exec "$LAUNCHER"
        fi
        Error "osu!lazer is not installed ($LAUNCHER not found). Run: osu-lazium --install"
        exit 1
        ;;
    *)
        Error "Unknown argument: $1"
        Help
        exit 1
        ;;
esac
