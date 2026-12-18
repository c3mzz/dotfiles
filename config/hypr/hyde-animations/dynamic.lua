-- HyDE Dynamic (theme default) animation preset (credit: https://github.com/prasanthrangan/hyprdots)

local animation = {
    name = "Dynamic",
    icon = "",
    description = "Signature HyDE dynamic wind slide animation profile",
}

if not hl then
    return animation
end

local scale = tonumber(_G.HYDE_ANIM_SCALE) or 1
local function prod(ds)
    return ds * scale
end

hl.curve("wind",   { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })
hl.curve("winIn",  { type = "bezier", points = { { 0.1, 1.1 },  { 0.1, 1.1 } } })
hl.curve("winOut", { type = "bezier", points = { { 0.3, -0.3 }, { 0, 1 } } })
hl.curve("liner",  { type = "bezier", points = { { 1, 1 },      { 1, 1 } } })

hl.animation({ leaf = "windows",             enabled = true, speed = prod(6),  bezier = "wind",    style = "slide" })
hl.animation({ leaf = "windowsIn",           enabled = true, speed = prod(6),  bezier = "winIn",   style = "slide" })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = prod(5),  bezier = "winOut",  style = "slide" })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = prod(5),  bezier = "wind",    style = "slide" })
hl.animation({ leaf = "border",              enabled = true, speed = prod(1),  bezier = "liner" })
hl.animation({ leaf = "borderangle",         enabled = true, speed = prod(30), bezier = "liner",   style = "once" })
hl.animation({ leaf = "fade",                enabled = true, speed = prod(10), bezier = "default" })
hl.animation({ leaf = "workspaces",          enabled = true, speed = prod(5),  bezier = "wind" })
hl.animation({ leaf = "workspacesIn",        enabled = true, speed = prod(5),  bezier = "wind" })
hl.animation({ leaf = "workspacesOut",       enabled = true, speed = prod(5),  bezier = "wind" })
hl.animation({ leaf = "specialWorkspace",    enabled = true, speed = prod(5),  bezier = "wind",    style = "slidefadevert 15%" })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = prod(5),  bezier = "wind",    style = "slidefadevert 15%" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = prod(5),  bezier = "wind",    style = "slidefadevert 15%" })

return animation
