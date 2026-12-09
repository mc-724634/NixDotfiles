-- Non-keybind user config. Unlike binds-user.lua, the DMS keybind editor
-- never touches this file - it only round-trips hl.bind/hl.unbind lines in
-- binds-user.lua, rewriting it wholesale on every save and silently
-- dropping anything else that used to live there (confirmed the hard way:
-- this is exactly what happened to the polkit-agent/QT6 lines originally
-- placed in binds-user.lua).

-- Hyprland has no built-in polkit auth agent (unlike Plasma) - without one,
-- anything needing authentication just silently fails. @hyprpolkitagent@ is
-- substituted with the real Nix store path by modules/hyprland.nix.
hl.on("hyprland.start", function()
	hl.exec_cmd("@hyprpolkitagent@")
end)

-- hyprland.lua's own DMS_STARTUP block sets both of these to "gtk3" -
-- home-manager's qt.platformTheme sets QT_QPA_PLATFORMTHEME=qt5ct as a
-- session variable, but that's set before Hyprland starts; hl.env() in
-- hyprland.lua's startup block runs afterward and overwrites it for every
-- process Hyprland spawns, same for the Qt6-specific var which home-manager
-- has no equivalent option for at all. Confirmed live: ghostty/dms processes
-- spawned by Hyprland had QT_QPA_PLATFORMTHEME=gtk3 despite the session
-- variable being set correctly - these calls are what actually reach child
-- processes. Plain top-level calls, not inside the startup hook, so they
-- re-apply on every reload rather than just once per Hyprland process
-- lifetime.
hl.env("QT_QPA_PLATFORMTHEME", "qt5ct")
hl.env("QT_QPA_PLATFORMTHEME_QT6", "qt6ct")
hl.env("NIXOS_OZONE_WL", "1")

-- Neither of the above, nor home-manager's own home.sessionVariables,
-- actually reach DMS: it runs as a systemd user service now
-- (programs.dank-material-shell.systemd.enable), and systemd services
-- inherit systemd's OWN user-manager environment block - a completely
-- separate thing from login-shell environment (`/etc/profile.d/hm-session-
-- vars.sh`, which only shells source) or Hyprland's own per-child env.
-- Confirmed live: `systemctl --user show-environment` had
-- QT_QPA_PLATFORMTHEME=qt5ct even though a login shell correctly saw
-- qt6ct and DMS kept rejecting its own QT_QPA_PLATFORMTHEME check
-- (warnIfMissingQtTheme in its own WallpaperColorsTab.qml) as a result.
-- This is the one thing that actually reaches systemd user services.
hl.on("hyprland.start", function()
	hl.exec_cmd("systemctl --user set-environment QT_QPA_PLATFORMTHEME=qt6ct QT_QPA_PLATFORMTHEME_QT6=qt6ct NIXOS_OZONE_WL=1")
end)

-- Hyprland workspaces are global IDs, not per-monitor slots - "1" is one
-- workspace that belongs to whichever monitor last claimed it. To get
-- independent, switchable 1-10 ranges per monitor (rather than a single
-- shared 1-9 range plus HDMI-A-1 permanently spilling over onto 10), DP-1
-- (primary) owns workspaces 1-10 and HDMI-A-1 owns 11-20 as the real global
-- IDs. The SUPER+N binds in binds-user.lua shell out to
-- ~/.local/bin/hypr-ws-switch, which adds the +10 offset whenever HDMI-A-1
-- is focused, so both monitors present as their own "1-10" at the keybind
-- level. Monitor names confirmed live via `hyprctl monitors`.
--
-- `persistent` is deliberately only on workspace 1 and 11 (one per
-- monitor), not the whole range - it keeps a workspace alive and visible in
-- DMS's workspace indicator even while empty, which is correct for the one
-- each monitor always has, but applying it to all 20 made every unused
-- slot permanently appear in the indicator too (confirmed live: all 10 per
-- monitor showed up immediately after this rule went in, versus only the
-- ones actually in use before). Workspaces 2-10/12-20 fall back to
-- Hyprland's normal behavior - created on first visit, destroyed once
-- empty and left - same as how 2-9 already behaved on DP-1 before this
-- change; the `monitor` binding alone is still enough to pin which screen
-- each one opens on when it's created.
--
-- `default = true` on 1 and 11 is what makes each monitor actually open on
-- its own workspace 1 at session start, instead of Hyprland's separate
-- built-in "assign the next free global workspace at connect time" logic
-- (confirmed live via `hyprctl workspacerules` showing `default: <unset>`
-- handing out whatever was next in the global sequence otherwise).
for i = 1, 10 do
	hl.workspace_rule({ workspace = tostring(i), monitor = "DP-1", persistent = (i == 1), default = (i == 1) })
	hl.workspace_rule({ workspace = tostring(i + 10), monitor = "HDMI-A-1", persistent = (i == 1), default = (i == 1) })
end

-- follow_mouse used to be hardcoded here (= 1, strict focus-follows-mouse),
-- but DMS's own Settings > Input > Mouse & Touchpad page has a "Focus
-- follows mouse" toggle that writes straight into dms/input.lua, which loads
-- *before* this file - hardcoding it here meant toggling that switch off in
-- DMS's UI would get silently overridden back on at the next Hyprland
-- reload. Removed so that page is the only thing that controls it.
