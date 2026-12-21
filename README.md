# Lucid × HyDE Hybrid Dotfiles

A Hyprland (`0.57+` Lua API) desktop combining **[Sn3akyy1/lucid](https://github.com/Sn3akyy1/lucid)** (Quickshell UI, bars, dock, launcher, settings, cursor, fonts, SDDM) as the base with **[HyDE-Project/HyDE](https://github.com/HyDE-Project/HyDE)**'s Hyprland feel, curated theme packs, Wallbash color engine, animations, and Rofi visual pickers.

## Highlights

- **Lucid Shell Base:** Keeps Lucid's Quickshell bar, morphing dock, app launcher, notifications, OSD, desktop widgets, settings UI, cursor, fonts, and SDDM login screen untouched.
- **HyDE Hyprland Feel (Native Hyprland `0.57+` Lua):**
  - Verbatim HyDE keybind map in `keybinds.json` with Lucid `qs ipc call` remaps (preserving Lucid's `Super + /` cheat sheet & overlay close).
  - **19 HyDE animation presets** (`dynamic`, `classic`, `fast`, `diablo-1`, `end4`, `macos`, etc.) with live Rofi switcher.
  - HyDE theme-driven borders, gaps, rounding, blur, shadows, and window rules — decoupled from Lucid Settings so Lucid never overwrites them.
- **Unified HyDE Themes + Wallbash → Lucid Color Bridge (`hyde-hybrid`):**
  - Supports **curated HyDE theme packs** (`Catppuccin Mocha`, `Catppuccin Latte`, `Tokyo Night`, `Rosé Pine`, `Decay Green`, `Graphite Mono`) plus **all 4 Wallbash modes** (`Theme / Auto / Dark / Light`).
  - Atomically writes Lucid's 36-token Material 3 palette (`~/.cache/quickshell/matugen.json`), GTK3/GTK4 colors, Qt6ct palette, Hyprland Lua theme borders/blur, and Rofi theme colors — while strictly preserving Lucid's cursor, fonts, and SDDM.
  - Rofi is configured **strictly for Theme, Wallpaper, and Animation visual pickers** (apps stay on Lucid's launcher).
- **Extras Included:**
  - **Window Minimize / Unminimize + Dock Integration:** `Super + M` / `Super + Alt + M` moves windows to/from `special:minimized` (`modules/specials.lua`) with matching Lucid Dock restore & stack popup behavior.
  - **Thermal / Power Profile Bar Pill:** Click or scroll on the bar's `ThermalProfile` pill to switch between Quiet / Balanced / Perf with live CPU/GPU temps.
  - **High-Res Pear Desktop Media & Visualiser:** Desktop media card filters strictly to Pear Desktop, upgrades cover art up to `1024×1024` across `MediaWidget`, `Mpris`, and `ShapedImage`, and includes updated `VisualiserWidget` / `WidgetLayer` and Calendar / Reminders UI overlays.
  - **Windows `.exe` Icon Thumbnailer:** Extracts embedded PE icons via `~/.local/bin/exe-thumbnailer` + FreeDesktop `.thumbnailer` entry with Lucid Desktop & Lumen integration.
  - **High-Refresh Screen Share Fix:** Caps `xdg-desktop-portal-hyprland` screencopy to 60 FPS in `xdph.conf` to prevent 144Hz/240Hz WebRTC encoder throttling.
  - **Standalone Configs:** NvChad Neovim (`config/nvim`), Fastfetch (`config/fastfetch/config.jsonc`), and Fontconfig preferring `Noto Sans Thai Looped` (`config/fontconfig/fonts.conf`).

## Quick Install

```bash
git clone https://github.com/c3mzz/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
```

`install.sh` automatically creates a timestamped backup with a one-command `restore.sh` rollback script at `~/lucid-hyde-backup-YYYYMMDD-HHMMSS/` before making any changes.

Useful flags:
- `./install.sh --dry-run` — preview actions without modifying files
- `./install.sh --skip-lucid` — skip upstream Lucid base check if already installed
- `./install.sh --skip-packages` — skip `pacman` installation
- `./install.sh --skip-themes` — skip downloading HyDE theme packs
- `./install.sh --skip-cursor-plugin` — skip building/loading the `hypr-dynamic-cursors` animation plugin
- `./install.sh --skip-nvim` — skip deploying `~/.config/nvim`
- `./install.sh --overwrite-prefs` — also apply the repo's sanitized Lucid `prefs.json`

## Keybinds Cheat Sheet

| Shortcut | Action |
|---|---|
| `Super + A` | Lucid App Launcher |
| `Super + S` | Lucid Settings |
| `Super + /` | Keybind Cheat Sheet |
| `Super + Q` | Close Window / Overlay |
| `Super + M` / `Super + Alt + M` | Minimize / Restore Window |
| `Super + L` | Lock Screen |
| `Super + Backspace` | Session / Power Menu |
| `Super + .` | Emoji Picker |
| `Super + Shift + T` | HyDE Theme Visual Picker (Rofi) |
| `Super + Shift + W` | HyDE Wallpaper Visual Picker (Rofi) |
| `Super + Alt + Left / Right` | Previous / Next Wallpaper |
| `Super + Shift + R` | Cycle Wallbash Mode (`Theme / Auto / Dark / Light`) |
| `Super + Shift + Y` | HyDE Animation Preset Picker (Rofi) |

## CLI Usage (`hyde-hybrid`)

```bash
hyde-hybrid theme-select               # Visual Rofi theme picker
hyde-hybrid theme-set "Tokyo Night"    # Switch theme directly
hyde-hybrid wall-select                # Visual Rofi wallpaper picker
hyde-hybrid wallbash-cycle             # Cycle Theme / Auto / Dark / Light
hyde-hybrid anim-select                # Visual Rofi animation picker
hyde-hybrid anim-set classic           # Switch animation preset directly
```

## Credits

- Base desktop shell: [Sn3akyy1/lucid](https://github.com/Sn3akyy1/lucid)
- Themes, animations, keybinds & Wallbash inspiration: [HyDE-Project/HyDE](https://github.com/HyDE-Project/HyDE) & [HyDE-Project/hyde-themes](https://github.com/HyDE-Project/hyde-themes)
