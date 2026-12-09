{ config, lib, pkgs, ... }:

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
  # Non-bind customization (polkit autostart, QT6 theming override, monitor/
  # workspace rules, follow_mouse) lives in user-config.lua, NOT
  # binds-user.lua - confirmed the DMS keybind editor rewrites binds-user.lua
  # wholesale on every save, keeping only hl.bind/hl.unbind lines and
  # silently dropping everything else that used to live there.
  userConfig = pkgs.runCommand "hypr-user-config.lua" { } ''
    substitute ${../extras/hyprland/dms/user-config.lua} $out \
      --replace-fail '@hyprpolkitagent@' '${pkgs.hyprpolkitagent}/libexec/hyprpolkitagent'
  '';
in
{
  wayland.windowManager.hyprland = {
    enable = true;
    # Fully hands off config generation - dms setup's vendored/seeded files
    # (below) are the only thing managing ~/.config/hypr/*. Leaving
    # systemd.enable at its home-manager default would make it also try to
    # own hyprland.lua itself (shouldGenerate triggers on systemd.enable
    # alone, even with empty settings), colliding with the seed.
    systemd.enable = false;
  };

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
  # backupFileExtension handles the one-time transition from the old
  # seeded regular file cleanly - not independently re-verified by an
  # actual switch, since that wasn't run this pass.)
  xdg.configFile."hypr/dms/user-config.lua".source = userConfig;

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
