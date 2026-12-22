{ config, lib, pkgs, osConfig, ... }:

let
  # dms setup headless --compositor hyprland --terminal ghostty --no-systemd
  # generates a complete, version-matched Lua config (binds, window/layer
  # rules, animations, layout, colors, etc.) - far more correct and complete
  # than hand-authoring hyprlang/Lua ourselves (confirmed the hard way: both
  # the hyprlang comma-syntax and a hand-rolled Lua exec-once call were
  # invalid against this Hyprland version's actual config engine). Vendored
  # verbatim from a live `dms setup` run into extras/hyprland/, seeded once
  # below rather than continuously enforced - these files are meant to be
  # live-edited (binds-user.lua explicitly, colors.lua by DMS's own matugen
  # wallpaper hook, the DMS keybind editor rewrites binds-user.lua directly),
  # same lesson learned from the KDE panel config fights earlier.
  #
  # Non-bind customization (polkit autostart, Qt platform-theme override,
  # monitor/workspace rules) lives in user-config.lua, NOT binds-user.lua -
  # confirmed the DMS keybind editor rewrites binds-user.lua wholesale on
  # every save, keeping only hl.bind/hl.unbind lines and silently dropping
  # everything else that used to live there.
  #
  # @qtPlatformTheme@ comes from the value home-manager's qt module
  # (modules/theming.nix) exports, so Hyprland's direct children can never
  # disagree with the systemd user environment about it.
  userConfig = pkgs.runCommand "hypr-user-config.lua" { } ''
    substitute ${../extras/hyprland/dms/user-config.lua} $out \
      --replace-fail '@hyprpolkitagent@' '${pkgs.hyprpolkitagent}/libexec/hyprpolkitagent' \
      --replace-fail '@qtPlatformTheme@' '${config.home.sessionVariables.QT_QPA_PLATFORMTHEME}'
  '';
in
{
  # No wayland.windowManager.hyprland here. The NixOS module
  # (programs.hyprland in configuration.nix) already installs Hyprland and
  # its portal, and this repo never lets home-manager generate hyprland.lua.
  # Enabling the home-manager module anyway only duplicated both packages in
  # the user profile and, worse, switched on home-manager's own xdg.portal,
  # which wrote NIX_XDG_DESKTOP_PORTAL_DIR into environment.d pointing at a
  # portal directory holding only hyprland.portal - no GTK backend (file
  # chooser, Settings/dark-mode). It only lost to the system's correct value
  # because UWSM re-exports /etc/profile's copy at login. (26.11's portal
  # ignores that variable and searches XDG_DATA_DIRS instead.)
  #
  # Its one useful side effect, kept explicitly: LuaLS editor support (the
  # `hl` global plus Hyprland's API stubs) for the Lua files in ~/.config/hypr.
  xdg.configFile."hypr/.luarc.json".text = builtins.toJSON {
    workspace.library = [ "${osConfig.programs.hyprland.package}/share/hypr/stubs" ];
    diagnostics.globals = [ "hl" ];
  };

  # Without NIXOS_OZONE_WL, nixpkgs' Chromium/Electron wrappers (Helium,
  # Discord, VS Code, ...) never add --ozone-platform-hint=auto and run as
  # XWayland clients. Hyprland's XWayland<->native-Wayland drag-and-drop
  # bridging is unreliable, so drags from an XWayland browser onto a native
  # window (e.g. Ghostty) silently fail - confirmed live via hyprctl clients
  # (xwayland=false on the target) and Helium's flake gating the flag on this
  # variable. environment.d is the systemd user manager's own environment,
  # which every graphical launch context descends from under UWSM: Hyprland
  # and its children, DMS and everything it launches, user services.
  systemd.user.sessionVariables.NIXOS_OZONE_WL = "1";

  # user-config.lua is the one seeded file nothing else ever writes to -
  # confirmed by grepping dux-shell's entire source tree (Go backend, QML
  # frontend, plugin docs) for this exact filename: zero references,
  # anywhere. Unlike its siblings in seedHyprlandConfig below (DMS's keybind
  # editor rewrites binds-user.lua wholesale, matugen rewrites colors.lua,
  # the settings UI rewrites input.lua, etc. - all of which genuinely need
  # to stay regular, writable, seed-once files so DMS's own tooling can keep
  # live-editing them), this one is safe to manage as an ordinary
  # home-manager symlink straight into the Nix store: always exactly
  # matches the repo on every switch, no "edited the repo but forgot to
  # delete the stale live copy before rebuilding" gap possible, and no
  # custom activation logic needed for it specifically. (home-manager's
  # backupFileExtension handled the one-time transition from the old seeded
  # regular file: the switch left it behind as user-config.lua.backup.)
  xdg.configFile."hypr/dms/user-config.lua".source = userConfig;

  # SUPER+R (togglesplit) only sticks while Hyprland's preserve_split is on,
  # and DMS's Dwindle layout writes it as off by default. DMS merges
  # config.d/*.json over its own settings.json, so this declares that one
  # setting and leaves the rest to DMS. The file is a read-only store link:
  # flipping the switch in DMS's settings lasts only until DMS restarts.
  xdg.configFile."dms/config.d/10-hyprland.json".text = builtins.toJSON {
    hyprlandDwindlePreserveSplit = true;
  };

  # Same "always symlinked, nothing else ever writes here" reasoning as
  # user-config.lua above - this is what binds-user.lua's SUPER+N binds
  # shell out to for monitor-independent 1-10 workspace ranges per monitor.
  home.file.".local/bin/hypr-ws-switch" = {
    source = ../extras/hyprland/scripts/hypr-ws-switch.sh;
    executable = true;
  };

  home.activation.seedHyprlandConfig =
    let
      seeds = [
        { dest = "hypr/hyprland.lua"; src = ../extras/hyprland/hyprland.lua; }
        { dest = "hypr/dms/binds.lua"; src = ../extras/hyprland/dms/binds.lua; }
        { dest = "hypr/dms/binds-user.lua"; src = ../extras/hyprland/dms/binds-user.lua; }
        { dest = "hypr/dms/windowrules.lua"; src = ../extras/hyprland/dms/windowrules.lua; }
        { dest = "hypr/dms/colors.lua"; src = ../extras/hyprland/dms/colors.lua; }
        { dest = "hypr/dms/layout.lua"; src = ../extras/hyprland/dms/layout.lua; }
        { dest = "hypr/dms/outputs.lua"; src = ../extras/hyprland/dms/outputs.lua; }
        { dest = "hypr/dms/cursor.lua"; src = ../extras/hyprland/dms/cursor.lua; }
        { dest = "hypr/dms/animations.lua"; src = ../extras/hyprland/dms/animations.lua; }
        { dest = "hypr/dms/input.lua"; src = ../extras/hyprland/dms/input.lua; }
      ];
      seedOne = { dest, src }: ''
        mkdir -p "$(dirname "$HOME/.config/${dest}")"
        if [ ! -e "$HOME/.config/${dest}" ]; then
          run install -m 600 ${src} "$HOME/.config/${dest}"
        fi
      '';
    in
    config.lib.dag.entryAfter [ "writeBoundary" ] (
      lib.concatStringsSep "\n" (map seedOne seeds)
    );
}
