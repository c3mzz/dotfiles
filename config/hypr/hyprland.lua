------------------
---- MONITORS ----
------------------
require("modules.monitors")
-------------------
---- AUTOSTART ----
-------------------
require("modules.autostart")
-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------
require("modules.env")
-- what Settings > Startup sets: variables, apps opened at login, XDG autostart
require("modules.startup")
----------------
----  MISC  ----
----------------
require("modules.misc")
---------------
---- INPUT ----
---------------
require("modules.input")
require("modules.layout")
require("modules.gestures")
---------------------
---- KEYBINDINGS ----
---------------------
require("modules.binds")
--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------
require("modules.windowrules")
require("modules.layerrules")
-- lumen's file dialogs: the variable gtk 3 needs to ask for them, and their rule
require("modules.lumen")
require("modules.glass")
-- plugin options; each block only applies while its plugin is loaded
require("modules.plugins")
-------------------------------
---- SETTINGS FROM LUCID   ----
-------------------------------
-- Input, cursor plugin, pinned windows (visual keys decoupled for HyDE)
require("modules.settings")
----------------------------------
---- HYDE LOOK AND FEEL (WINS) ---
----------------------------------
-- Loaded after Lucid Settings so HyDE visuals and animations always take precedence
require("modules.decorations")
require("modules.animations")
