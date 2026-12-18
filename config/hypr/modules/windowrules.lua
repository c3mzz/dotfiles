--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------
-- HyDE upstream window rules + essential Lucid desktop window rules
-- for Hyprland 0.57.2 Lua API.

local function compile_pattern(list, anchored)
    if type(list) ~= "table" or #list == 0 then return nil end
    local pat = table.concat(list, "|")
    if anchored == nil or anchored then
        return "^(" .. pat .. ")$"
    end
    return pat
end

--------------------------------
---- CORE & LUCID RULES     ----
--------------------------------

hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})

hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = "20 monitor_h-120",
    float = true,
})

hl.window_rule({
    name  = "float-lucid-settings",
    match = { class = "org.quickshell", title = "Lucid Settings" },

    float  = true,
    size   = "1180 800",
    center = true,
})

hl.window_rule({
    name  = "float-lucid-clock",
    match = { class = "^(lucid\\.clock)$" },

    float  = true,
    center = true,
})

hl.window_rule({
    name  = "float-lucid-print",
    match = { class = "^(lucid\\.print)$" },

    float  = true,
    center = true,
})

hl.window_rule({
    name  = "float-gnome-calculator",
    match = { class = "org.gnome.Calculator" },

    float  = true,
    size   = "200 400",
    center = true,
})

hl.window_rule({
    name  = "float-lucid-choosers",
    match = {
        class = "^(org\\.gnome\\.Nautilus|xdg-desktop-portal-gtk|xdg-desktop-portal-gnome|zenity|org\\.kde\\.kdialog|kdialog)$",
        title = "^(Choose an account picture|Choose a template|Choose a colour scheme|Export the palette|Add wallpaper|Save received files to|Send files|Send to .+)$",
    },

    float  = true,
    center = true,
})

-- Spotify / untitled floating XWayland popup menus: avoid frosted frames
hl.window_rule({
    name  = "plain-xwayland-menus",
    match = {
        class    = "^([Ss]potify)?$",
        title    = "^$",
        xwayland = true,
        float    = true,
    },

    no_blur   = true,
    no_shadow = true,
    rounding  = 0,
    decorate  = false,
})

--------------------------------
---- HYDE WINDOW RULES      ----
--------------------------------

local hyde_floating_class = compile_pattern({
    "Bitwarden",
    "org\\.keepassxc\\.KeePassXC",
    "hyprland-share-picker",
    "blueman-manager",
    "pavucontrol-qt",
    "com\\.gabm\\.satty",
    "vlc",
    "kvantummanager",
    "qt[56]ct",
    "nwg-(look|displays)",
    "org\\.pulseaudio\\.pavucontrol",
    "nm-(applet|connection-editor)",
    "hyprpolkitagent",
    "console-dropdown",
    ".*dialog.*",
    "[Xx]dg-desktop-portal-gtk",
    "org\\.freedesktop\\.impl\\.portal\\.desktop\\.(hyprland|gtk)",
}, true)

local hyde_floating_title = compile_pattern({
    "Progress Dialog — Dolphin",
    "Copying — Dolphin",
    "Choose Files",
    "Save As",
    "Confirm to replace files",
    "File Operation Progress",
    "Open",
    "Authentication Required",
    "Add Folder to Workspace",
    "File Upload.*",
    "Choose wallpaper.*",
    "Library.*",
    ".*dialog.*",
    "Open File",
    "Volume Control",
    "Save As.*",
    "File Already Exists — Dolphin",
    "Properties for.*",
}, true)

local hyde_modal_titles = compile_pattern({
    "Choose Files",
    "Open File",
    "Save As.*",
    "File Operation Progress",
    "Authentication Required",
    "File Upload.*",
}, true)

local hyde_modal_initial_titles = compile_pattern({
    "Open File",
    "Save As.*",
}, true)

-- Consolidated HyDE floating rules (dialogs, portals, utilities, dolphin popups)
hl.window_rule({
    name  = "hyde_floating_class",
    tag   = "+hyde_floating",
    match = { class = hyde_floating_class },

    float = true,
})

hl.window_rule({
    name  = "hyde_floating_title",
    tag   = "+hyde_floating",
    match = { title = hyde_floating_title },

    float = true,
})

-- Picture-in-Picture: pinned, floating, bottom-right, fully opaque
hl.window_rule({
    name  = "hyde_pin",
    tag   = "+hyde_pin",
    match = { title = "[Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture(.*)" },

    float   = true,
    move    = "(monitor_w*0.73) (monitor_h*0.72)",
    size    = "(monitor_w*0.25) (monitor_h*0.25)",
    pin     = true,
    opacity = "1.0 override",
})

-- Modals: floating, centered, pinned (pinentry and modal file choosers)
hl.window_rule({
    name  = "hyde_modals_pinentry",
    tag   = "+hyde_modals",
    match = { class = "^(pinentry-.*)$" },

    float  = true,
    center = true,
    pin    = true,
})

hl.window_rule({
    name  = "hyde_modals_title",
    tag   = "+hyde_modals",
    match = { title = hyde_modal_titles },

    float  = true,
    center = true,
    pin    = true,
})

hl.window_rule({
    name  = "hyde_modals_initial_title",
    tag   = "+hyde_modals",
    match = { initial_title = hyde_modal_initial_titles },

    float  = true,
    center = true,
    pin    = true,
})

-- XWayland video bridge: keep invisible and non-interactive
hl.window_rule({
    name  = "xwayland_video_bridge_fixes",
    match = { class = "xwaylandvideobridge" },

    no_initial_focus = true,
    no_focus         = true,
    no_anim          = true,
    no_blur          = true,
    no_shadow        = true,
    no_follow_mouse  = true,
    max_size         = "1 1",
    opacity          = 0.0,
    float            = true,
    workspace        = "special:xwayland_video_bridge silent",
})

-- Pyprland scratchpad no-anim tag persistence across reloads
hl.window_rule({
    name  = "pypr_noanim",
    match = { tag = "pypr_noanim" },

    no_anim = true,
})

-- File managers: stay opaque (main windows tile; dialogs float via rules above)
hl.window_rule({
    name  = "filemanagers-opaque",
    match = { class = "^((org\\.kde\\.)?dolphin|pcmanfm-qt|[Nn]emo|(org\\.kde\\.)?ark|(org\\.gnome\\.)?[Nn]autilus)$" },

    opacity = "1.0 override 1.0 override",
})

-- Media viewers/players: stay opaque so video and images are not washed out
hl.window_rule({
    name  = "hyde_media_opaque",
    match = { class = "^(mpv|vlc|org\\.kde\\.haruna|org\\.kde\\.gwenview|imv)$" },

    opacity = "1.0 override 1.0 override",
})
