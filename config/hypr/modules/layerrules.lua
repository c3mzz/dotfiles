--------------------
---- LAYERRULES ----
--------------------

-- Lucid logout dialog & pointer overlays
hl.layer_rule({
    name         = "blur-logout-dialog",
    match        = { namespace = "logout_dialog" },
    blur         = true,
    ignore_alpha = 0,
})

hl.layer_rule({
    name         = "lucid-pointer-no-anim",
    match        = { namespace = "lucid-pointer" },
    no_anim      = true,
})

-- HyDE Rofi visual theme/wallpaper/animation pickers
hl.layer_rule({
    name         = "hyde-rofi-blur",
    match        = { namespace = "rofi" },
    blur         = true,
    ignore_alpha = 0.2,
    dim_around   = true,
    animation    = "popin",
})
