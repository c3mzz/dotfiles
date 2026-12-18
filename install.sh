#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKIP_PACKAGES=false
SKIP_LUCID=false
SKIP_THEMES=false
OVERWRITE_PREFS=false
DRY_RUN=false
DEFAULT_THEME="Catppuccin Mocha"
TMP_DIRS=()

cleanup_tmp() {
    if (( ${#TMP_DIRS[@]} > 0 )); then
        local d
        for d in "${TMP_DIRS[@]}"; do
            [[ -n "$d" && -d "$d" ]] && rm -rf "$d"
        done
    fi
}
trap cleanup_tmp EXIT

usage() {
    cat <<'EOF'
Lucid x HyDE Hybrid Dotfiles Installer (Hyprland 0.57+ Lua + Quickshell)

Usage: ./install.sh [options]
  --skip-packages     Skip pacman package installation
  --skip-lucid        Skip checking/installing upstream Sn3akyy1/lucid base
  --skip-themes       Skip downloading curated HyDE theme packs
  --overwrite-prefs   Also overwrite existing ~/.config/quickshell/lucidprefs/prefs.json
  --dry-run           Show planned actions without modifying any files
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-packages) SKIP_PACKAGES=true ;;
        --skip-lucid) SKIP_LUCID=true ;;
        --skip-themes) SKIP_THEMES=true ;;
        --overwrite-prefs) OVERWRITE_PREFS=true ;;
        --dry-run) DRY_RUN=true ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
    shift
done

info() { printf '\033[1;34m[INFO]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[OK]\033[0m %s\n' "$*"; }

run() {
    if [[ "$DRY_RUN" == "true" ]]; then
        printf '[DRY-RUN] %s\n' "$*"
    else
        "$@"
    fi
}

# 1. Timestamped backup + one-command rollback script
backup_existing() {
    local bdir="$HOME/lucid-hyde-backup-$(date +%Y%m%d-%H%M%S)"
    info "Creating safety backup at $bdir"
    if [[ "$DRY_RUN" == "true" ]]; then
        return 0
    fi
    mkdir -p "$bdir"
    local d rel
    for d in hypr lucid rofi hyde xdg-desktop-portal gtk-3.0 gtk-4.0 qt6ct; do
        if [[ -e "$HOME/.config/$d" ]]; then
            cp -a "$HOME/.config/$d" "$bdir/$d"
        fi
    done
    for rel in \
        "quickshell/lucidwidgets/MediaWidget.qml" \
        "quickshell/lucidwidgets/widgets.json" \
        "quickshell/lucidprefs/prefs.json" \
        "YouTube Music/config.json"; do
        if [[ -f "$HOME/.config/$rel" ]]; then
            mkdir -p "$bdir/$(dirname "$rel")"
            cp -a "$HOME/.config/$rel" "$bdir/$rel"
        fi
    done
    cat > "$bdir/restore.sh" <<'RESTORE_EOF'
#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
for d in hypr lucid rofi hyde xdg-desktop-portal gtk-3.0 gtk-4.0 qt6ct; do
    if [[ -e "$DIR/$d" ]]; then
        rm -rf "$HOME/.config/$d"
        mkdir -p "$HOME/.config"
        cp -a "$DIR/$d" "$HOME/.config/$d"
    fi
done
for rel in \
    "quickshell/lucidwidgets/MediaWidget.qml" \
    "quickshell/lucidwidgets/widgets.json" \
    "quickshell/lucidprefs/prefs.json" \
    "YouTube Music/config.json"; do
    if [[ -f "$DIR/$rel" ]]; then
        mkdir -p "$HOME/.config/$(dirname "$rel")"
        cp -a "$DIR/$rel" "$HOME/.config/$rel"
    fi
done
systemctl --user restart xdg-desktop-portal-hyprland 2>/dev/null || true
command -v hyprctl >/dev/null 2>&1 && hyprctl reload || true
echo "Restored backup from $DIR"
RESTORE_EOF
    chmod +x "$bdir/restore.sh"
    ok "Backup ready (rollback anytime with $bdir/restore.sh)"
}

# 2. Install Arch/CachyOS dependencies
install_packages() {
    if [[ "$SKIP_PACKAGES" == "true" ]]; then
        info "Skipping package installation (--skip-packages)"
        return 0
    fi
    if ! command -v pacman >/dev/null 2>&1; then
        warn "pacman not found — install manually: rofi, imagemagick, jq, playerctl, brightnessctl, python, libnotify, git, awww, quickshell, pear-desktop"
        return 0
    fi
    local pkgs=(rofi imagemagick jq playerctl brightnessctl python libnotify git)
    for opt in awww quickshell matugen pear-desktop papirus-icon-theme; do
        if pacman -Si "$opt" >/dev/null 2>&1; then
            pkgs+=("$opt")
        fi
    done
    info "Installing required packages via pacman: ${pkgs[*]}"
    run sudo pacman -S --needed --noconfirm "${pkgs[@]}"
}

# 3. Ensure upstream Sn3akyy1/lucid base is installed
ensure_lucid_base() {
    if [[ "$SKIP_LUCID" == "true" ]]; then
        info "Skipping Lucid base check (--skip-lucid)"
        return 0
    fi
    if [[ -f "$HOME/.config/quickshell/shell.qml" && -d "$HOME/.config/lucid" ]]; then
        ok "Existing Lucid installation detected — preserving Lucid shell, cursor, fonts, and SDDM"
        return 0
    fi
    info "Lucid base not found. Cloning upstream Sn3akyy1/lucid..."
    local tmp_lucid
    if [[ "$DRY_RUN" == "true" ]]; then
        tmp_lucid="/tmp/lucid-upstream.XXXXXX"
    else
        tmp_lucid="$(mktemp -d -t lucid-upstream.XXXXXX)"
        TMP_DIRS+=("$tmp_lucid")
    fi
    run git clone --depth 1 https://github.com/Sn3akyy1/lucid "$tmp_lucid"
    if [[ "$DRY_RUN" == "false" ]]; then
        if [[ -x "$tmp_lucid/install.sh" ]]; then
            info "Running Sn3akyy1/lucid base installer..."
            (cd "$tmp_lucid" && ./install.sh)
        else
            warn "No install.sh found in Sn3akyy1/lucid; please install Lucid base manually, then re-run ./install.sh --skip-lucid"
            exit 1
        fi
        rm -rf "$tmp_lucid"
    fi
}

# 4. Install curated HyDE theme packs
install_hyde_themes() {
    if [[ "$SKIP_THEMES" == "true" ]]; then
        info "Skipping curated HyDE themes (--skip-themes)"
        return 0
    fi
    info "Fetching curated HyDE theme packs from HyDE-Project/hyde-themes..."
    run mkdir -p "$HOME/.config/hyde/themes"
    local tmp_dir
    if [[ "$DRY_RUN" == "true" ]]; then
        tmp_dir="/tmp/hyde-themes-install.XXXXXX"
    else
        tmp_dir="$(mktemp -d -t hyde-themes-install.XXXXXX)"
        TMP_DIRS+=("$tmp_dir")
    fi
    local branch src_themes
    local theme_items=()
    while IFS= read -r branch || [[ -n "$branch" ]]; do
        [[ -z "$branch" || "$branch" == \#* ]] && continue
        info "  -> Cloning $branch"
        if [[ "$DRY_RUN" == "true" ]]; then
            echo "[DRY-RUN] git clone --depth 1 --single-branch --branch $branch https://github.com/HyDE-Project/hyde-themes"
            continue
        fi
        if git clone --depth 1 --single-branch --branch "$branch" https://github.com/HyDE-Project/hyde-themes "$tmp_dir/$branch" >/dev/null 2>&1; then
            src_themes="$tmp_dir/$branch/Configs/.config/hyde/themes"
            if [[ -d "$src_themes" ]]; then
                shopt -s nullglob
                theme_items=("$src_themes"/*)
                shopt -u nullglob
                if (( ${#theme_items[@]} > 0 )); then
                    cp -a "${theme_items[@]}" "$HOME/.config/hyde/themes/"
                else
                    warn "Theme branch $branch had empty themes directory (skipping)"
                fi
            fi
        else
            warn "Failed to clone theme branch: $branch (continuing)"
        fi
    done < "$REPO_DIR/themes.lst"
    if [[ "$DRY_RUN" == "false" ]]; then
        rm -rf "$tmp_dir"
    fi
    ok "Curated HyDE themes installed in ~/.config/hyde/themes"
}

# 5. Deploy hybrid overlay
deploy_overlay() {
    info "Deploying Lucid x HyDE hybrid overlay..."

    # HyDE hybrid CLI & color bridge
    run mkdir -p "$HOME/.local/bin" "$HOME/.local/lib/hyde-hybrid"
    run install -m 755 "$REPO_DIR/local/bin/hyde-hybrid" "$HOME/.local/bin/hyde-hybrid"
    run install -m 755 "$REPO_DIR/local/lib/hyde-hybrid/color_bridge.py" "$HOME/.local/lib/hyde-hybrid/color_bridge.py"

    # Hyprland Lua modules, 19 HyDE animation presets, xdph 60fps cap, Lucid helpers
    run mkdir -p "$HOME/.config/hypr/modules" "$HOME/.config/hypr/hyde-animations"
    run install -m 644 "$REPO_DIR/config/hypr/hyprland.lua" "$HOME/.config/hypr/hyprland.lua"
    run install -m 644 "$REPO_DIR/config/hypr/xdph.conf" "$HOME/.config/hypr/xdph.conf"
    run install -m 644 "$REPO_DIR/config/hypr/lucid-specials.lua" "$HOME/.config/hypr/lucid-specials.lua"
    run install -m 644 "$REPO_DIR/config/hypr/lucid-glass.lua" "$HOME/.config/hypr/lucid-glass.lua"
    if [[ ! -f "$HOME/.config/hypr/lucid-settings.lua" ]]; then
        run install -m 644 "$REPO_DIR/config/hypr/lucid-settings.lua" "$HOME/.config/hypr/lucid-settings.lua"
    fi
    for f in "$REPO_DIR/config/hypr/modules/"*.lua; do
        run install -m 644 "$f" "$HOME/.config/hypr/modules/$(basename "$f")"
    done
    for f in "$REPO_DIR/config/hypr/hyde-animations/"*.lua; do
        run install -m 644 "$f" "$HOME/.config/hypr/hyde-animations/$(basename "$f")"
    done

    # Default HyDE animation preset
    run mkdir -p "$HOME/.config/hyde"
    if [[ ! -f "$HOME/.config/hyde/animation.conf" ]]; then
        run install -m 644 "$REPO_DIR/config/hyde/animation.conf" "$HOME/.config/hyde/animation.conf"
    fi

    # Lucid keybinds (HyDE verbatim + Lucid IPC remaps)
    run mkdir -p "$HOME/.config/lucid"
    run install -m 644 "$REPO_DIR/config/lucid/keybinds.json" "$HOME/.config/lucid/keybinds.json"

    # Rofi visual pickers (Theme / Wallpaper / Animation only)
    run mkdir -p "$HOME/.config/rofi"
    for f in "$REPO_DIR/config/rofi/"*.rasi; do
        run install -m 644 "$f" "$HOME/.config/rofi/$(basename "$f")"
    done

    # XDG desktop portal config
    run mkdir -p "$HOME/.config/xdg-desktop-portal"
    run install -m 644 "$REPO_DIR/config/xdg-desktop-portal/hyprland-portals.conf" "$HOME/.config/xdg-desktop-portal/hyprland-portals.conf"

    # Quickshell overlay (Pear Desktop high-res MediaWidget + widgets layout)
    if [[ -d "$HOME/.config/quickshell/lucidwidgets" ]]; then
        run install -m 644 "$REPO_DIR/config/quickshell-overlay/lucidwidgets/MediaWidget.qml" "$HOME/.config/quickshell/lucidwidgets/MediaWidget.qml"
        if [[ ! -f "$HOME/.config/quickshell/lucidwidgets/widgets.json" ]]; then
            run install -m 644 "$REPO_DIR/config/quickshell-overlay/lucidwidgets/widgets.json" "$HOME/.config/quickshell/lucidwidgets/widgets.json"
        fi
    else
        info "Skipping Lucid MediaWidget overlay (~/.config/quickshell/lucidwidgets not found)"
    fi
    if [[ -d "$HOME/.config/quickshell/lucidprefs" ]]; then
        local prefs_cfg="$HOME/.config/quickshell/lucidprefs/prefs.json"
        if [[ "$OVERWRITE_PREFS" == "true" || ! -f "$prefs_cfg" ]]; then
            run install -m 644 "$REPO_DIR/config/quickshell-overlay/lucidprefs/prefs.json" "$prefs_cfg"
        elif [[ "$DRY_RUN" == "true" ]]; then
            printf '[DRY-RUN] Patch %s (set specialMusicApps="" if "auto")\n' "$prefs_cfg"
        else
            # Ensure Pear Desktop isn't auto-captured into special:music
            python3 - "$prefs_cfg" <<'PYEOF' || warn "Could not patch $prefs_cfg"
import json, os, sys, tempfile

p = sys.argv[1]
with open(p, "r", encoding="utf-8") as f:
    data = json.load(f)
if data.get("specialMusicApps") == "auto":
    data["specialMusicApps"] = ""
    d = os.path.dirname(os.path.abspath(p))
    fd, tmp = tempfile.mkstemp(prefix=".prefs.", suffix=".tmp", dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as out:
            json.dump(data, out, indent=4, sort_keys=True)
            out.write("\n")
        os.chmod(tmp, os.stat(p).st_mode & 0o777)
        os.replace(tmp, p)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
PYEOF
        fi
    else
        info "Skipping Lucid prefs overlay (~/.config/quickshell/lucidprefs not found)"
    fi

    # Enable Pear Desktop high-res MPRIS plugin if config exists
    local pear_cfg="$HOME/.config/YouTube Music/config.json"
    if [[ -f "$pear_cfg" ]]; then
        if [[ "$DRY_RUN" == "true" ]]; then
            printf '[DRY-RUN] Patch %s (enable plugins.shortcuts.enabled=true)\n' "$pear_cfg"
        else
            python3 - "$pear_cfg" <<'PYEOF' || warn "Could not patch $pear_cfg"
import json, os, sys, tempfile

p = sys.argv[1]
with open(p, "r", encoding="utf-8") as f:
    data = json.load(f)
data.setdefault("plugins", {}).setdefault("shortcuts", {})["enabled"] = True
d = os.path.dirname(os.path.abspath(p))
fd, tmp = tempfile.mkstemp(prefix=".pear-cfg.", suffix=".tmp", dir=d)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as out:
        json.dump(data, out, indent="\t")
        out.write("\n")
    os.chmod(tmp, os.stat(p).st_mode & 0o777)
    os.replace(tmp, p)
except Exception:
    if os.path.exists(tmp):
        os.unlink(tmp)
    raise
PYEOF
        fi
    fi

    ok "Overlay deployed"
}

# 6. Apply theme & reload services
finalize() {
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY-RUN] Would apply '$DEFAULT_THEME', restart xdg-desktop-portal-hyprland, and reload Hyprland"
        return 0
    fi
    if [[ -d "$HOME/.config/hyde/themes/$DEFAULT_THEME" ]]; then
        info "Applying initial HyDE theme: $DEFAULT_THEME"
        "$HOME/.local/bin/hyde-hybrid" theme-set "$DEFAULT_THEME" || true
    fi
    systemctl --user restart xdg-desktop-portal-hyprland 2>/dev/null || true
    if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        info "Reloading Hyprland..."
        hyprctl reload || true
    fi
    ok "Installation complete! Make sure ~/.local/bin is in your PATH."
}

backup_existing
install_packages
ensure_lucid_base
install_hyde_themes
deploy_overlay
finalize
