#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKIP_PACKAGES=false
SKIP_LUCID=false
SKIP_THEMES=false
SKIP_CURSOR_PLUGIN=false
SKIP_NVIM=false
OVERWRITE_PREFS=false
DRY_RUN=false
RESTART_QUICKSHELL=false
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
  --skip-packages      Skip pacman package installation
  --skip-lucid         Skip checking/installing upstream Sn3akyy1/lucid base
  --skip-themes        Skip downloading curated HyDE theme packs
  --skip-cursor-plugin Skip building/loading the hypr-dynamic-cursors plugin
  --skip-nvim          Skip deploying Neovim (~/.config/nvim) configuration
  --overwrite-prefs    Also overwrite existing ~/.config/quickshell/lucidprefs/prefs.json
  --dry-run            Show planned actions without modifying any files
  -h, --help           Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-packages) SKIP_PACKAGES=true ;;
        --skip-lucid) SKIP_LUCID=true ;;
        --skip-themes) SKIP_THEMES=true ;;
        --skip-cursor-plugin) SKIP_CURSOR_PLUGIN=true ;;
        --skip-nvim) SKIP_NVIM=true ;;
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
    for d in hypr lucid rofi hyde xdg-desktop-portal gtk-3.0 gtk-4.0 qt6ct fontconfig fastfetch nvim; do
        if [[ -e "$HOME/.config/$d" ]]; then
            cp -a "$HOME/.config/$d" "$bdir/$d"
        fi
    done
    local qs_overlay_files=(
        "quickshell/shell.qml"
        "quickshell/Prefs.qml"
        "quickshell/Agenda.qml"
        "quickshell/ClockLink.qml"
        "quickshell/lucidbar/ClockCalendar.qml"
        "quickshell/lucidbar/Mpris.qml"
        "quickshell/lucidbar/ThermalProfile.qml"
        "quickshell/lucidclock/ClockApp.qml"
        "quickshell/lucidclock/RemindersPage.qml"
        "quickshell/luciddesktop/desktop-icons.py"
        "quickshell/luciddocks/Dock.qml"
        "quickshell/luciddocks/DockItem.qml"
        "quickshell/luciddocks/StackPopup.qml"
        "quickshell/lucidlumen/FileGlyph.qml"
        "quickshell/lucidlumen/GridCell.qml"
        "quickshell/lucidprefs/DateTimePage.qml"
        "quickshell/lucidprefs/calfeeds.py"
        "quickshell/lucidprefs/prefs.json"
        "quickshell/lucidui/ShapedImage.qml"
        "quickshell/lucidwidgets/MediaWidget.qml"
        "quickshell/lucidwidgets/VisualiserWidget.qml"
        "quickshell/lucidwidgets/WidgetLayer.qml"
        "quickshell/lucidwidgets/widgets.json"
        "YouTube Music/config.json"
    )
    for rel in "${qs_overlay_files[@]}"; do
        if [[ -f "$HOME/.config/$rel" ]]; then
            mkdir -p "$bdir/$(dirname "$rel")"
            cp -a "$HOME/.config/$rel" "$bdir/$rel"
        fi
    done
    for rel in \
        "bin/exe-thumbnailer" \
        "share/thumbnailers/exe.thumbnailer"; do
        if [[ -f "$HOME/.local/$rel" ]]; then
            mkdir -p "$bdir/local/$(dirname "$rel")"
            cp -a "$HOME/.local/$rel" "$bdir/local/$rel"
        fi
    done
    cat > "$bdir/restore.sh" <<'RESTORE_EOF'
#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
for d in hypr lucid rofi hyde xdg-desktop-portal gtk-3.0 gtk-4.0 qt6ct fontconfig fastfetch nvim; do
    if [[ -e "$DIR/$d" ]]; then
        rm -rf "$HOME/.config/$d"
        mkdir -p "$HOME/.config"
        cp -a "$DIR/$d" "$HOME/.config/$d"
    fi
done
for rel in \
    "quickshell/shell.qml" \
    "quickshell/Prefs.qml" \
    "quickshell/Agenda.qml" \
    "quickshell/ClockLink.qml" \
    "quickshell/lucidbar/ClockCalendar.qml" \
    "quickshell/lucidbar/Mpris.qml" \
    "quickshell/lucidbar/ThermalProfile.qml" \
    "quickshell/lucidclock/ClockApp.qml" \
    "quickshell/lucidclock/RemindersPage.qml" \
    "quickshell/luciddesktop/desktop-icons.py" \
    "quickshell/luciddocks/Dock.qml" \
    "quickshell/luciddocks/DockItem.qml" \
    "quickshell/luciddocks/StackPopup.qml" \
    "quickshell/lucidlumen/FileGlyph.qml" \
    "quickshell/lucidlumen/GridCell.qml" \
    "quickshell/lucidprefs/DateTimePage.qml" \
    "quickshell/lucidprefs/calfeeds.py" \
    "quickshell/lucidprefs/prefs.json" \
    "quickshell/lucidui/ShapedImage.qml" \
    "quickshell/lucidwidgets/MediaWidget.qml" \
    "quickshell/lucidwidgets/VisualiserWidget.qml" \
    "quickshell/lucidwidgets/WidgetLayer.qml" \
    "quickshell/lucidwidgets/widgets.json" \
    "YouTube Music/config.json"; do
    if [[ -f "$DIR/$rel" ]]; then
        mkdir -p "$HOME/.config/$(dirname "$rel")"
        cp -a "$DIR/$rel" "$HOME/.config/$rel"
    fi
done
for rel in \
    "bin/exe-thumbnailer" \
    "share/thumbnailers/exe.thumbnailer"; do
    if [[ -f "$DIR/local/$rel" ]]; then
        mkdir -p "$HOME/.local/$(dirname "$rel")"
        cp -a "$DIR/local/$rel" "$HOME/.local/$rel"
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
    for opt in awww quickshell matugen pear-desktop papirus-icon-theme python-pillow fastfetch neovim noto-fonts; do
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

# 3b. Ensure upstream Lucid base Hyprland modules & scripts are installed
# Even when Lucid Quickshell is already installed (e.g., on CachyOS where users
# kept their stock ~/.config/hypr/config/*.lua), hyprland.lua requires Lucid's
# base modules/*.lua and scripts/{reload,cursor-plugin}.sh.
ensure_lucid_hypr_base() {
    local required_modules=(
        binds.lua env.lua gestures.lua glass.lua input.lua json.lua
        layout.lua lumen.lua misc.lua monitors.lua plugins.lua
        specials.lua startup.lua
    )
    local required_scripts=(cursor-plugin.sh reload.sh)
    local missing=() m s

    for m in "${required_modules[@]}"; do
        [[ -f "$HOME/.config/hypr/modules/$m" ]] || missing+=("modules/$m")
    done
    for s in "${required_scripts[@]}"; do
        [[ -x "$HOME/.config/hypr/scripts/$s" ]] || missing+=("scripts/$s")
    done

    if (( ${#missing[@]} == 0 )); then
        ok "Lucid base Hyprland modules & scripts present"
        return 0
    fi

    info "Missing Lucid base Hyprland files (${#missing[@]}): ${missing[*]}"
    if [[ "$DRY_RUN" == "true" ]]; then
        printf '[DRY-RUN] Fetch support/hypr from https://github.com/Sn3akyy1/lucid and install missing base modules/scripts into ~/.config/hypr/\n'
        return 0
    fi

    local tmp_hypr
    tmp_hypr="$(mktemp -d -t lucid-hypr-base.XXXXXX)"
    TMP_DIRS+=("$tmp_hypr")

    info "Fetching support/hypr from upstream Sn3akyy1/lucid..."
    if git clone --depth 1 --filter=blob:none --sparse https://github.com/Sn3akyy1/lucid "$tmp_hypr" >/dev/null 2>&1 \
        && git -C "$tmp_hypr" sparse-checkout set support/hypr >/dev/null 2>&1; then
        :
    else
        rm -rf "$tmp_hypr"
        tmp_hypr="$(mktemp -d -t lucid-hypr-base.XXXXXX)"
        TMP_DIRS+=("$tmp_hypr")
        git clone --depth 1 https://github.com/Sn3akyy1/lucid "$tmp_hypr"
    fi

    mkdir -p "$HOME/.config/hypr/modules" "$HOME/.config/hypr/scripts"
    for m in "${required_modules[@]}"; do
        if [[ -f "$tmp_hypr/support/hypr/modules/$m" ]]; then
            install -m 644 "$tmp_hypr/support/hypr/modules/$m" "$HOME/.config/hypr/modules/$m"
        fi
    done
    for s in "${required_scripts[@]}"; do
        if [[ -f "$tmp_hypr/support/hypr/scripts/$s" ]]; then
            install -m 755 "$tmp_hypr/support/hypr/scripts/$s" "$HOME/.config/hypr/scripts/$s"
        fi
    done
    rm -rf "$tmp_hypr"

    for m in "${required_modules[@]}"; do
        if [[ ! -f "$HOME/.config/hypr/modules/$m" ]]; then
            warn "Required Lucid base module still missing: ~/.config/hypr/modules/$m"
            exit 1
        fi
    done
    ok "Lucid base Hyprland modules & scripts installed"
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

    # Stop running Quickshell before overwriting prefs, widgets, or lucid-*.lua
    # so it cannot race and clobber restored files on exit
    if [[ "$DRY_RUN" == "false" ]] && [[ "$OVERWRITE_PREFS" == "true" || -d "$HOME/.config/quickshell" ]] && command -v qs >/dev/null 2>&1; then
        if qs list 2>/dev/null | grep -Fq "Config path: $HOME/.config/quickshell/shell.qml"; then
            qs kill -p "$HOME/.config/quickshell" >/dev/null 2>&1 || true
            local tries=0
            while (( tries < 30 )) && qs list 2>/dev/null | grep -Fq "Config path: $HOME/.config/quickshell/shell.qml"; do
                sleep 0.1
                tries=$((tries + 1))
            done
            RESTART_QUICKSHELL=true
        fi
    fi

    # HyDE hybrid CLI, color bridge & Windows .exe icon thumbnailer
    run mkdir -p "$HOME/.local/bin" "$HOME/.local/lib/hyde-hybrid" "$HOME/.local/share/thumbnailers"
    run install -m 755 "$REPO_DIR/local/bin/hyde-hybrid" "$HOME/.local/bin/hyde-hybrid"
    run install -m 755 "$REPO_DIR/local/lib/hyde-hybrid/color_bridge.py" "$HOME/.local/lib/hyde-hybrid/color_bridge.py"
    run install -m 755 "$REPO_DIR/local/bin/exe-thumbnailer" "$HOME/.local/bin/exe-thumbnailer"
    if [[ "$DRY_RUN" == "true" ]]; then
        printf '[DRY-RUN] Render %s -> %s\n' "$REPO_DIR/local/share/thumbnailers/exe.thumbnailer" "$HOME/.local/share/thumbnailers/exe.thumbnailer"
    else
        sed "s|__HOME__|$HOME|g" "$REPO_DIR/local/share/thumbnailers/exe.thumbnailer" > "$HOME/.local/share/thumbnailers/exe.thumbnailer"
        chmod 644 "$HOME/.local/share/thumbnailers/exe.thumbnailer"
    fi

    # Hyprland Lua modules, 19 HyDE animation presets, xdph 60fps cap, Lucid helpers
    run mkdir -p "$HOME/.config/hypr/modules" "$HOME/.config/hypr/hyde-animations"
    run install -m 644 "$REPO_DIR/config/hypr/hyprland.lua" "$HOME/.config/hypr/hyprland.lua"
    run install -m 644 "$REPO_DIR/config/hypr/xdph.conf" "$HOME/.config/hypr/xdph.conf"
    run install -m 644 "$REPO_DIR/config/hypr/lucid-specials.lua" "$HOME/.config/hypr/lucid-specials.lua"
    run install -m 644 "$REPO_DIR/config/hypr/lucid-glass.lua" "$HOME/.config/hypr/lucid-glass.lua"
    if [[ ! -f "$HOME/.config/hypr/lucid-settings.lua" || "$OVERWRITE_PREFS" == "true" ]]; then
        run install -m 644 "$REPO_DIR/config/hypr/lucid-settings.lua" "$HOME/.config/hypr/lucid-settings.lua"
    fi
    if [[ ! -f "$HOME/.config/hypr/lucid-startup.lua" || "$OVERWRITE_PREFS" == "true" ]]; then
        run install -m 644 "$REPO_DIR/config/hypr/lucid-startup.lua" "$HOME/.config/hypr/lucid-startup.lua"
    fi
    for f in "$REPO_DIR/config/hypr/modules/"*.lua; do
        run install -m 644 "$f" "$HOME/.config/hypr/modules/$(basename "$f")"
    done
    for f in "$REPO_DIR/config/hypr/hyde-animations/"*.lua; do
        run install -m 644 "$f" "$HOME/.config/hypr/hyde-animations/$(basename "$f")"
    done

    # Default HyDE animation preset
    run mkdir -p "$HOME/.config/hyde"
    if [[ ! -f "$HOME/.config/hyde/animation.conf" || "$OVERWRITE_PREFS" == "true" ]]; then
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

    # Quickshell overlay (dock minimize, thermal profile, high-res art, calendar/reminders, exe icons, widgets)
    if [[ -d "$HOME/.config/quickshell" ]]; then
        local qrel qsrc qdst qmode
        while IFS= read -r -d '' qsrc; do
            qrel="${qsrc#"$REPO_DIR/config/quickshell-overlay/"}"
            case "$qrel" in
                lucidwidgets/widgets.json|lucidprefs/prefs.json) continue ;;
            esac
            qdst="$HOME/.config/quickshell/$qrel"
            run mkdir -p "$(dirname "$qdst")"
            if [[ "$qrel" == *.py ]]; then
                qmode=755
            else
                qmode=644
            fi
            run install -m "$qmode" "$qsrc" "$qdst"
            RESTART_QUICKSHELL=true
        done < <(find "$REPO_DIR/config/quickshell-overlay" -type f -print0 | sort -z)
    else
        info "Skipping Quickshell overlay (~/.config/quickshell not found)"
    fi

    if [[ -d "$HOME/.config/quickshell/lucidwidgets" ]]; then
        local widgets_cfg="$HOME/.config/quickshell/lucidwidgets/widgets.json"
        local install_widgets=false
        if [[ "$OVERWRITE_PREFS" == "true" || ! -f "$widgets_cfg" ]]; then
            install_widgets=true
        elif command -v jq >/dev/null 2>&1 && [[ "$(jq -r '(.instances // []) | length' "$widgets_cfg" 2>/dev/null || echo 1)" == "0" ]]; then
            install_widgets=true
        fi
        if [[ "$install_widgets" == "true" ]]; then
            run install -m 644 "$REPO_DIR/config/quickshell-overlay/lucidwidgets/widgets.json" "$widgets_cfg"
            RESTART_QUICKSHELL=true
        fi
    fi
    if [[ -d "$HOME/.config/quickshell/lucidprefs" ]]; then
        local prefs_cfg="$HOME/.config/quickshell/lucidprefs/prefs.json"
        if [[ "$OVERWRITE_PREFS" == "true" || ! -f "$prefs_cfg" ]]; then
            run install -m 644 "$REPO_DIR/config/quickshell-overlay/lucidprefs/prefs.json" "$prefs_cfg"
            RESTART_QUICKSHELL=true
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

    # Wire GTK3/GTK4 gtk.css -> colors.css and qt6ct.conf -> lucid.conf
    # (replaces stale distro shell imports such as CachyOS noctalia.css/noctalia.conf)
    local gtkdir gtkcss
    for gtkdir in "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0"; do
        gtkcss="$gtkdir/gtk.css"
        if [[ "$DRY_RUN" == "true" ]]; then
            printf '[DRY-RUN] Ensure %s imports colors.css\n' "$gtkcss"
        else
            mkdir -p "$gtkdir"
            if [[ ! -f "$gtkcss" ]]; then
                printf '@import url("colors.css");\n' > "$gtkcss"
            elif ! grep -q 'colors\.css' "$gtkcss"; then
                if grep -qxF '@import url("noctalia.css");' "$gtkcss"; then
                    sed -i 's|@import url("noctalia.css");|@import url("colors.css");|' "$gtkcss"
                else
                    local tmp_css
                    tmp_css="$(mktemp "$gtkdir/.gtk.css.XXXXXX")"
                    { printf '@import url("colors.css");\n'; cat "$gtkcss"; } > "$tmp_css"
                    mv -f "$tmp_css" "$gtkcss"
                fi
            fi
        fi
    done

    local qt6_cfg="$HOME/.config/qt6ct/qt6ct.conf"
    if [[ -f "$qt6_cfg" ]]; then
        if [[ "$DRY_RUN" == "true" ]]; then
            printf '[DRY-RUN] Ensure %s uses %s/.config/qt6ct/colors/lucid.conf\n' "$qt6_cfg" "$HOME"
        else
            python3 - "$qt6_cfg" "$HOME/.config/qt6ct/colors/lucid.conf" <<'PYEOF' || warn "Could not patch $qt6_cfg"
import os, re, sys, tempfile

cfg_path, target_scheme = sys.argv[1], sys.argv[2]
text = open(cfg_path, "r", encoding="utf-8").read()
orig = text
if re.search(r"^color_scheme_path=", text, re.M):
    text = re.sub(r"^color_scheme_path=.*$", f"color_scheme_path={target_scheme}", text, count=1, flags=re.M)
elif "[Appearance]" in text:
    text = text.replace("[Appearance]\n", f"[Appearance]\ncolor_scheme_path={target_scheme}\n", 1)
if re.search(r"^custom_palette=", text, re.M):
    text = re.sub(r"^custom_palette=.*$", "custom_palette=true", text, count=1, flags=re.M)
if text != orig:
    d = os.path.dirname(os.path.abspath(cfg_path))
    fd, tmp = tempfile.mkstemp(prefix=".qt6ct.", suffix=".tmp", dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as out:
            out.write(text)
        os.chmod(tmp, os.stat(cfg_path).st_mode & 0o777)
        os.replace(tmp, cfg_path)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
PYEOF
        fi
    fi

    # Fontconfig (Thai looped font preference) & Fastfetch
    run mkdir -p "$HOME/.config/fontconfig" "$HOME/.config/fastfetch"
    run install -m 644 "$REPO_DIR/config/fontconfig/fonts.conf" "$HOME/.config/fontconfig/fonts.conf"
    run install -m 644 "$REPO_DIR/config/fastfetch/config.jsonc" "$HOME/.config/fastfetch/config.jsonc"
    if [[ "$DRY_RUN" == "false" ]] && command -v fc-cache >/dev/null 2>&1; then
        fc-cache -f >/dev/null 2>&1 || true
    fi

    # Neovim (NvChad)
    if [[ "$SKIP_NVIM" == "true" ]]; then
        info "Skipping Neovim configuration (--skip-nvim)"
    elif [[ -d "$REPO_DIR/config/nvim" ]]; then
        if [[ "$DRY_RUN" == "true" ]]; then
            printf '[DRY-RUN] Deploy %s -> %s\n' "$REPO_DIR/config/nvim" "$HOME/.config/nvim"
        else
            rm -rf "$HOME/.config/nvim"
            mkdir -p "$HOME/.config"
            cp -a "$REPO_DIR/config/nvim" "$HOME/.config/nvim"
        fi
    fi

    ok "Overlay deployed"
}

# 6. Apply theme, build/load cursor plugin & reload services
finalize() {
    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY-RUN] Would apply '$DEFAULT_THEME', ensure cursor animation plugin, restart xdg-desktop-portal-hyprland, reload Hyprland, and ensure Lucid Quickshell is running"
        return 0
    fi
    if [[ -d "$HOME/.config/hyde/themes/$DEFAULT_THEME" ]]; then
        info "Applying initial HyDE theme: $DEFAULT_THEME"
        "$HOME/.local/bin/hyde-hybrid" theme-set "$DEFAULT_THEME" || true
    fi
    if [[ -f "$HOME/.config/hyde/animation.conf" ]]; then
        local cur_anim conf_anim
        cur_anim="$(jq -r '.animation // empty' "$HOME/.config/hyde/state.json" 2>/dev/null || true)"
        conf_anim="$(head -n 1 "$HOME/.config/hyde/animation.conf" | tr -d '[:space:]')"
        if [[ ( -z "$cur_anim" || "$OVERWRITE_PREFS" == "true" ) && -n "$conf_anim" && -f "$HOME/.config/hypr/hyde-animations/${conf_anim}.lua" ]]; then
            "$HOME/.local/bin/hyde-hybrid" anim-set "$conf_anim" || true
        fi
    fi

    # Build/load hypr-dynamic-cursors plugin for cursor tilt & finder animations
    local cursor_script="$HOME/.config/hypr/scripts/cursor-plugin.sh"
    local cursor_so="${XDG_DATA_HOME:-$HOME/.local/share}/lucid/plugins/dynamic-cursors.so"
    if [[ "$SKIP_CURSOR_PLUGIN" == "false" && -x "$cursor_script" ]]; then
        if [[ ! -f "$cursor_so" ]]; then
            if command -v git >/dev/null 2>&1 && command -v make >/dev/null 2>&1 \
                && command -v g++ >/dev/null 2>&1 && command -v pkg-config >/dev/null 2>&1 \
                && pkg-config --exists hyprland 2>/dev/null; then
                info "Building hypr-dynamic-cursors animation plugin..."
                "$cursor_script" build || warn "Could not build cursor plugin (optional; continuing)"
            else
                info "Skipping cursor plugin build (needs base-devel, git, and Hyprland headers)"
            fi
        fi
        if [[ -f "$cursor_so" && -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
            info "Ensuring hypr-dynamic-cursors plugin is loaded..."
            "$cursor_script" ensure || warn "Could not load cursor plugin (continuing)"
        fi
    fi

    systemctl --user restart xdg-desktop-portal-hyprland 2>/dev/null || true
    if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        info "Reloading Hyprland..."
        hyprctl reload || true
        local cerrs
        cerrs="$(hyprctl configerrors 2>/dev/null | sed '/^[[:space:]]*$/d' || true)"
        if [[ -n "$cerrs" ]]; then
            warn "Hyprland reported config errors after reload:"
            printf '%s\n' "$cerrs" >&2
        else
            ok "Hyprland reloaded with 0 config errors"
        fi

        # Ensure Lucid Quickshell is running (replacing conflicting stock shells like noctalia)
        local qs_running=false
        if command -v qs >/dev/null 2>&1 && qs list 2>/dev/null | grep -Fq "Config path: $HOME/.config/quickshell/shell.qml"; then
            qs_running=true
        fi
        if [[ "$RESTART_QUICKSHELL" == "true" || "$qs_running" == "false" ]]; then
            pkill -x noctalia 2>/dev/null || true
            if [[ "$qs_running" == "true" ]] && command -v qs >/dev/null 2>&1; then
                qs kill -p "$HOME/.config/quickshell" >/dev/null 2>&1 || true
                local tries=0
                while (( tries < 30 )) && qs list 2>/dev/null | grep -Fq "Config path: $HOME/.config/quickshell/shell.qml"; do
                    sleep 0.1
                    tries=$((tries + 1))
                done
            fi
            local launcher="$HOME/.config/lucid/launch-shell.sh"
            if [[ -x "$launcher" ]]; then
                info "Starting Lucid Quickshell..."
                hyprctl dispatch "hl.dsp.exec_cmd(\"$launcher\")" >/dev/null 2>&1 || setsid "$launcher" >/dev/null 2>&1 &
            fi
        fi
    fi
    ok "Installation complete! Make sure ~/.local/bin is in your PATH."
}

backup_existing
install_packages
ensure_lucid_base
ensure_lucid_hypr_base
install_hyde_themes
deploy_overlay
finalize
