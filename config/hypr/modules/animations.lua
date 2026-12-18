-------------------
---- ANIMATIONS ---
-------------------
-- HyDE animation preset loader for Hyprland 0.57.2.
-- Reads the active preset name from ~/.config/hyde/animation.conf (default "dynamic"),
-- loads ~/.config/hypr/hyde-animations/<preset>.lua via pcall, and falls back safely.

local HOME      = os.getenv("HOME") or ""
local CONF_FILE = HOME .. "/.config/hyde/animation.conf"
local PRESET_DIR = HOME .. "/.config/hypr/hyde-animations"
local DEFAULT_PRESET = "dynamic"

local ALIASES = {
    disable  = "00-disable",
    disabled = "00-disable",
    none     = "00-disable",
    default  = "01-default",
}

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function read_preset_name()
    local f = io.open(CONF_FILE, "r")
    if not f then return DEFAULT_PRESET end
    local name = ""
    for line in f:lines() do
        local cleaned = trim(line)
        if cleaned ~= "" and not cleaned:match("^#") then
            -- Accept either plain preset name ("classic") or "$ANIMATION=classic"
            cleaned = cleaned:gsub("^%$ANIMATION%s*=%s*", "")
            cleaned = cleaned:gsub("^['\"]", ""):gsub("['\"]$", "")
            cleaned = cleaned:gsub("%.lua$", ""):gsub("%.conf$", "")
            cleaned = trim(cleaned)
            if cleaned ~= "" then
                name = cleaned
                break
            end
        end
    end
    f:close()
    if name == "" then return DEFAULT_PRESET end
    -- Guard against path traversal
    if name:find("[/\\]") or name:find("%.%.") then return DEFAULT_PRESET end
    return name
end

local function apply_builtin_fallback()
    hl.config({ animations = { enabled = true } })
    hl.curve("wind",   { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })
    hl.curve("winIn",  { type = "bezier", points = { { 0.1, 1.1 },  { 0.1, 1.1 } } })
    hl.curve("winOut", { type = "bezier", points = { { 0.3, -0.3 }, { 0, 1 } } })
    hl.curve("liner",  { type = "bezier", points = { { 1, 1 },      { 1, 1 } } })

    hl.animation({ leaf = "windows",     enabled = true, speed = 6,  bezier = "wind",    style = "slide" })
    hl.animation({ leaf = "windowsIn",   enabled = true, speed = 6,  bezier = "winIn",   style = "slide" })
    hl.animation({ leaf = "windowsOut",  enabled = true, speed = 5,  bezier = "winOut",  style = "slide" })
    hl.animation({ leaf = "windowsMove", enabled = true, speed = 5,  bezier = "wind",    style = "slide" })
    hl.animation({ leaf = "border",      enabled = true, speed = 1,  bezier = "liner" })
    hl.animation({ leaf = "borderangle", enabled = true, speed = 30, bezier = "liner",   style = "once" })
    hl.animation({ leaf = "fade",        enabled = true, speed = 10, bezier = "default" })
    hl.animation({ leaf = "workspaces",  enabled = true, speed = 5,  bezier = "wind" })
end

local function try_load(name)
    local path = PRESET_DIR .. "/" .. name .. ".lua"
    local f = io.open(path, "r")
    if not f then return false end
    f:close()
    local ok = pcall(dofile, path)
    return ok
end

local function load_animation()
    -- Re-enable animations before applying a preset (00-disable turns them off)
    pcall(hl.config, { animations = { enabled = true } })
    pcall(hl.animation, { leaf = "global", enabled = true, speed = 10, bezier = "default" })

    local preset = read_preset_name()
    if try_load(preset) then return end

    local alias = ALIASES[preset:lower()]
    if alias and try_load(alias) then return end

    if preset ~= DEFAULT_PRESET and try_load(DEFAULT_PRESET) then return end
    if try_load("classic") then return end

    apply_builtin_fallback()
end

HydeAnimations = {
    apply = load_animation,
}

load_animation()
