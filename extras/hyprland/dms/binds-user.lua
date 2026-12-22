-- Your keybinds. dms setup never overwrites this file.
-- Loaded after binds.lua: binding a stock key here replaces it, hl.unbind("SUPER + X") frees it.
-- Saving in the DMS keybind editor rewrites this file and keeps only hl.bind/hl.unbind lines.

hl.unbind("SUPER + CTRL + W")
hl.bind("SUPER + CTRL + W", hl.dsp.exec_cmd("helium --incognito"), { description = "New Helium Private Window" })
hl.unbind("SUPER + W")
hl.bind("SUPER + W", hl.dsp.exec_cmd("helium"), { description = "New Helium Window" })
hl.unbind("SUPER + ALT + space")
hl.bind("SUPER + ALT + space", hl.dsp.window.float({ action = "toggle" }), { description = "Float/unfloat window" })
hl.unbind("SUPER + CTRL + space")
hl.unbind("SUPER + SHIFT + T")
hl.unbind("SUPER + E")
hl.bind("SUPER + E", hl.dsp.exec_cmd("nautilus --new-window"), { description = "New Nautilus Window" })

-- ":e" is the trigger of DMS's emojiLauncher plugin, which a fresh install
-- has to add first (README, "DMS plugins").
hl.unbind("SUPER + Period")
hl.bind("SUPER + Period", hl.dsp.exec_cmd("dms ipc call launcher toggleQuery \":e \""), { description = "Emoji" })

-- Monitor-independent 1-10 workspaces: hypr-ws-switch resolves "N" to the
-- focused monitor's own workspace range (see user-config.lua). Full path
-- because ~/.local/bin isn't on Hyprland's own PATH (nothing in this repo
-- adds it there). Replaces the stock SUPER+1..9 binds (plain `workspace N`,
-- no monitor awareness) and adds SUPER+0 for 10, which the stock set never
-- bound at all.
hl.unbind("SUPER + 1")
hl.bind("SUPER + 1", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 1"))
hl.unbind("SUPER + 2")
hl.bind("SUPER + 2", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 2"))
hl.unbind("SUPER + 3")
hl.bind("SUPER + 3", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 3"))
hl.unbind("SUPER + 4")
hl.bind("SUPER + 4", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 4"))
hl.unbind("SUPER + 5")
hl.bind("SUPER + 5", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 5"))
hl.unbind("SUPER + 6")
hl.bind("SUPER + 6", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 6"))
hl.unbind("SUPER + 7")
hl.bind("SUPER + 7", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 7"))
hl.unbind("SUPER + 8")
hl.bind("SUPER + 8", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 8"))
hl.unbind("SUPER + 9")
hl.bind("SUPER + 9", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 9"))
hl.bind("SUPER + 0", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 10"))

hl.unbind("SUPER + SHIFT + 1")
hl.bind("SUPER + SHIFT + 1", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 1 move"))
hl.unbind("SUPER + SHIFT + 2")
hl.bind("SUPER + SHIFT + 2", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 2 move"))
hl.unbind("SUPER + SHIFT + 3")
hl.bind("SUPER + SHIFT + 3", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 3 move"))
hl.unbind("SUPER + SHIFT + 4")
hl.bind("SUPER + SHIFT + 4", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 4 move"))
hl.unbind("SUPER + SHIFT + 5")
hl.bind("SUPER + SHIFT + 5", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 5 move"))
hl.unbind("SUPER + SHIFT + 6")
hl.bind("SUPER + SHIFT + 6", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 6 move"))
hl.unbind("SUPER + SHIFT + 7")
hl.bind("SUPER + SHIFT + 7", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 7 move"))
hl.unbind("SUPER + SHIFT + 8")
hl.bind("SUPER + SHIFT + 8", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 8 move"))
hl.unbind("SUPER + SHIFT + 9")
hl.bind("SUPER + SHIFT + 9", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 9 move"))
hl.bind("SUPER + SHIFT + 0", hl.dsp.exec_cmd("/home/mc/.local/bin/hypr-ws-switch 10 move"))
