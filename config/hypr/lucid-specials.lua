-- written by Lucid Settings > Workspaces, and rewritten on every change there
return {
    keep = true,
    hide_on_switch = false,
    dim = 0.2,
    blur = false,
    gaps = 0,
    workspaces = {
        special = { enabled = true, apps = {} },
        music = { enabled = true, apps = {
            { name = "YouTube Music", cmd = "exec 'pear-desktop'", class = { "com.github.th-ch.youtube-music", "youtube-music", "youtube music" } },
        } },
        comms = { enabled = true, apps = {
            { name = "Discord Phoenix", cmd = "if command -v discord-phoenix >/dev/null 2>&1; then exec discord-phoenix; elif [ -x "$HOME/.local/bin/discord-phoenix" ]; then exec "$HOME/.local/bin/discord-phoenix"; fi", class = { "com.discord.libdiscord", "discord-phoenix" } },
        } },
        todo = { enabled = true, apps = {} },
        sysmon = { enabled = true, apps = {
            { name = "btop", cmd = "if command -v kitty >/dev/null 2>&1; then exec kitty --class 'lucid.btop' -e 'btop'; elif command -v foot >/dev/null 2>&1; then exec foot --app-id='lucid.btop' 'btop'; elif command -v alacritty >/dev/null 2>&1; then exec alacritty --class 'lucid.btop' -e 'btop'; elif command -v ghostty >/dev/null 2>&1; then exec ghostty --class='lucid.btop' -e 'btop'; fi", class = { "lucid.btop" } },
        } },
    },
}
