-----------------------
---- LOOK AND FEEL ----
-----------------------
-- HyDE-powered decorations loader.
-- Applies safe HyDE defaults first, then loads ~/.config/hypr/hyde-theme-active.lua
-- via pcall(dofile, ...) so any HyDE theme override wins without ever erroring if
-- the file is missing or malformed.

local HOME       = os.getenv("HOME") or ""
local THEME_FILE = HOME .. "/.config/hypr/hyde-theme-active.lua"

local DEFAULT_ACTIVE_BORDER   = { colors = { "rgba(ca9ee6ff)", "rgba(f2d5cfff)" }, angle = 45 }
local DEFAULT_INACTIVE_BORDER = { colors = { "rgba(b4befecc)", "rgba(6c7086cc)" }, angle = 45 }

local function apply_defaults()
    hl.config({
        general = {
            gaps_in          = 3,
            gaps_out         = 8,
            border_size      = 2,
            col = {
                active_border         = DEFAULT_ACTIVE_BORDER,
                inactive_border       = DEFAULT_INACTIVE_BORDER,
                nogroup_border_active = DEFAULT_ACTIVE_BORDER,
                nogroup_border        = DEFAULT_INACTIVE_BORDER,
            },
            resize_on_border = true,
            allow_tearing    = false,
            layout           = "dwindle",
        },

        decoration = {
            rounding           = 10,
            rounding_power     = 2,
            active_opacity     = 1.0,
            inactive_opacity   = 1.0,
            fullscreen_opacity = 1.0,
            dim_special        = 0.3,
            shadow = {
                enabled      = true,
                range        = 4,
                render_power = 3,
                color        = "rgba(1a1a1aee)",
            },
            blur = {
                enabled           = true,
                size              = 6,
                passes            = 3,
                new_optimizations = true,
                ignore_opacity    = true,
                xray              = false,
                special           = true,
                vibrancy          = 0.1696,
                noise             = 0.0117,
            },
        },

        group = {
            col = {
                border_active          = DEFAULT_ACTIVE_BORDER,
                border_inactive        = DEFAULT_INACTIVE_BORDER,
                border_locked_active   = DEFAULT_ACTIVE_BORDER,
                border_locked_inactive = DEFAULT_INACTIVE_BORDER,
            },
        },

        dwindle = {
            preserve_split = true,
        },

        animations = {
            enabled = true,
        },
    })
end

-- Normalize a single Hyprland color token (`0xAARRGGBB`, `rgb(RRGGBB)`, `#RRGGBB[AA]`)
-- into `rgba(rrggbbaa)` so Hyprland 0.57.2's Lua color parser always accepts it.
local function normalize_color(val)
    if type(val) ~= "string" then return val end
    local s = val:match("^%s*(.-)%s*$")
    local hex8 = s:match("^rgba%(%s*(%x%x%x%x%x%x%x%x)%s*%)$")
    if hex8 then return "rgba(" .. hex8:lower() .. ")" end
    local hex6 = s:match("^rgb%(%s*(%x%x%x%x%x%x)%s*%)$")
    if hex6 then return "rgba(" .. hex6:lower() .. "ff)" end
    local aa, rrggbb = s:match("^0[xX](%x%x)(%x%x%x%x%x%x)$")
    if aa and rrggbb then return "rgba(" .. rrggbb:lower() .. aa:lower() .. ")" end
    local ox6 = s:match("^0[xX](%x%x%x%x%x%x)$")
    if ox6 then return "rgba(" .. ox6:lower() .. "ff)" end
    local h6, h2 = s:match("^#(%x%x%x%x%x%x)(%x?%x?)$")
    if h6 then return "rgba(" .. h6:lower() .. (h2 ~= "" and h2:lower() or "ff") .. ")" end
    return s
end

-- Convert either a native Hyprland 0.57.2 gradient table `{ colors = {...}, angle = N }`
-- or a legacy multi-color gradient string `"rgba(...) rgba(...) 45deg"` into a valid
-- Hyprland 0.57.2 `HL.Gradient` table.
local function normalize_gradient(val)
    if type(val) == "table" and type(val.colors) == "table" and #val.colors > 0 then
        local cols = {}
        for _, c in ipairs(val.colors) do
            cols[#cols + 1] = normalize_color(c)
        end
        return { colors = cols, angle = tonumber(val.angle) or 0 }
    end
    if type(val) ~= "string" then return val end

    local colors = {}
    for tok in val:gmatch("%S+") do
        if tok:match("^rgba?%(") or tok:match("^0[xX]%x+") or tok:match("^#%x+") then
            colors[#colors + 1] = normalize_color(tok)
        end
    end
    local angle = tonumber(val:match("(%-?%d+%.?%d*)%s*[dD][eE][gG]")) or 0
    if #colors > 1 or val:match("[dD][eE][gG]") then
        if #colors == 0 then return nil end
        return { colors = colors, angle = angle }
    elseif #colors == 1 then
        return colors[1]
    end
    return normalize_color(val)
end

-- Map a flat theme table into Hyprland's nested hl.config schema if the active
-- theme file returns flat keys instead of nested general/decoration tables.
local function normalize_theme_table(t)
    if t.general or t.decoration or t.group or t.dwindle or t.animations or t.misc then
        if type(t.general) == "table" and type(t.general.col) == "table" then
            local col = t.general.col
            if col.active_border ~= nil then
                col.active_border = normalize_gradient(col.active_border)
                col.nogroup_border_active = normalize_gradient(col.nogroup_border_active or col.active_border)
            end
            if col.inactive_border ~= nil then
                col.inactive_border = normalize_gradient(col.inactive_border)
                col.nogroup_border = normalize_gradient(col.nogroup_border or col.inactive_border)
            end
        end
        if type(t.decoration) == "table" and type(t.decoration.shadow) == "table" then
            if t.decoration.shadow.color ~= nil then
                t.decoration.shadow.color = normalize_color(t.decoration.shadow.color)
            end
            if t.decoration.shadow.color_inactive ~= nil then
                t.decoration.shadow.color_inactive = normalize_color(t.decoration.shadow.color_inactive)
            end
        end
        return t
    end

    local out = { general = { col = {} }, decoration = { shadow = {}, blur = {} }, group = { col = {} } }
    local has_col, has_shadow, has_blur, has_group = false, false, false, false

    if t.gaps_in ~= nil then out.general.gaps_in = t.gaps_in end
    if t.gaps_out ~= nil then out.general.gaps_out = t.gaps_out end
    if t.border_size ~= nil then out.general.border_size = t.border_size end
    if t.active_border ~= nil then
        local ab = normalize_gradient(t.active_border)
        if ab ~= nil then
            out.general.col.active_border = ab
            out.general.col.nogroup_border_active = normalize_gradient(t.nogroup_border_active) or ab
            out.group.col.border_active = ab
            out.group.col.border_locked_active = ab
            has_col = true
            has_group = true
        end
    end
    if t.inactive_border ~= nil then
        local ib = normalize_gradient(t.inactive_border)
        if ib ~= nil then
            out.general.col.inactive_border = ib
            out.general.col.nogroup_border = normalize_gradient(t.nogroup_border) or ib
            out.group.col.border_inactive = ib
            out.group.col.border_locked_inactive = ib
            has_col = true
            has_group = true
        end
    end
    if not has_col then out.general.col = nil end
    if next(out.general) == nil then out.general = nil end
    if not has_group then out.group = nil end

    if t.rounding ~= nil then out.decoration.rounding = t.rounding end
    if t.rounding_power ~= nil then out.decoration.rounding_power = t.rounding_power end
    if t.active_opacity ~= nil then out.decoration.active_opacity = t.active_opacity end
    if t.inactive_opacity ~= nil then out.decoration.inactive_opacity = t.inactive_opacity end
    if t.fullscreen_opacity ~= nil then out.decoration.fullscreen_opacity = t.fullscreen_opacity end

    if type(t.shadow) == "table" then
        local sh = {}
        for k, v in pairs(t.shadow) do
            if k == "color" or k == "color_inactive" then
                sh[k] = normalize_color(v)
            else
                sh[k] = v
            end
        end
        out.decoration.shadow = sh
        has_shadow = true
    else
        if t.shadow_enabled ~= nil then out.decoration.shadow.enabled = t.shadow_enabled; has_shadow = true end
        if t.shadow_range ~= nil then out.decoration.shadow.range = t.shadow_range; has_shadow = true end
        if t.shadow_render_power ~= nil then out.decoration.shadow.render_power = t.shadow_render_power; has_shadow = true end
        if t.shadow_color ~= nil then out.decoration.shadow.color = normalize_color(t.shadow_color); has_shadow = true end
    end
    if not has_shadow then out.decoration.shadow = nil end

    if type(t.blur) == "table" then
        out.decoration.blur = t.blur
        has_blur = true
    else
        if t.blur_enabled ~= nil then out.decoration.blur.enabled = t.blur_enabled; has_blur = true end
        if t.blur_size ~= nil then out.decoration.blur.size = t.blur_size; has_blur = true end
        if t.blur_passes ~= nil then out.decoration.blur.passes = t.blur_passes; has_blur = true end
        if t.blur_vibrancy ~= nil then out.decoration.blur.vibrancy = t.blur_vibrancy; has_blur = true end
        if t.blur_noise ~= nil then out.decoration.blur.noise = t.blur_noise; has_blur = true end
        if t.blur_ignore_opacity ~= nil then out.decoration.blur.ignore_opacity = t.blur_ignore_opacity; has_blur = true end
    end
    if not has_blur then out.decoration.blur = nil end
    if next(out.decoration) == nil then out.decoration = nil end

    return out
end

local function load_hyde_theme()
    apply_defaults()
    local ok, res = pcall(dofile, THEME_FILE)
    if ok and type(res) == "table" then
        local cfg = normalize_theme_table(res)
        -- Apply each top-level section independently so a malformed option in
        -- one block can never prevent the remaining HyDE visuals from applying.
        for section, block in pairs(cfg) do
            pcall(hl.config, { [section] = block })
        end
    end
    -- Ensure core layout/animation defaults stay active unless explicitly turned off by preset
    pcall(hl.config, { dwindle = { preserve_split = true } })
end

-- Safe compatibility shim for Lucid Quickshell calling `LucidBorders.apply()`
-- whenever its own palette cache updates. Reloads the active HyDE theme so
-- Quickshell never errors and HyDE borders always stay authoritative.
LucidBorders = {
    apply = function()
        pcall(load_hyde_theme)
    end,
}

load_hyde_theme()
