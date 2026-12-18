local animation = {
    name = "Disabled (No Animations)",
    icon = "󰇄",
    description = "Disable all animations",
}

if not hl then
    return animation
end

hl.config({ animations = { enabled = false } })

local leaves = {
    "global",
    "windows",
    "windowsIn",
    "windowsOut",
    "windowsMove",
    "layers",
    "layersIn",
    "layersOut",
    "fade",
    "fadeIn",
    "fadeOut",
    "fadeSwitch",
    "fadeShadow",
    "fadeGlow",
    "fadeDim",
    "fadeLayers",
    "fadeLayersIn",
    "fadeLayersOut",
    "fadePopups",
    "fadePopupsIn",
    "fadePopupsOut",
    "fadeDpms",
    "border",
    "borderangle",
    "shadowangle",
    "glowangle",
    "workspaces",
    "workspacesIn",
    "workspacesOut",
    "specialWorkspace",
    "specialWorkspaceIn",
    "specialWorkspaceOut",
    "zoomFactor",
    "monitorAdded",
}

for _, leaf in ipairs(leaves) do
    pcall(hl.animation, { leaf = leaf, enabled = false, speed = 1, bezier = "default" })
end

return animation
