{ config, lib, pkgs, inputs, ... }:

{
  imports = [
    ./modules/fastfetch.nix
    ./modules/shell.nix   # fish, starship, ghostty
    ./modules/hyprland.nix
    ./modules/theming.nix
    ./modules/spotify-theme.nix
  ];

  home.username = "mc";
  home.homeDirectory = "/home/mc";
  home.stateVersion = "26.05";

  home.packages = with pkgs; [
    # Development
    git
    gh
    gcc
    wget
    python3
    vscode
    claude-code

    # Chat
    # Official Discord client with Vencord injected at build time by nixpkgs
    # (what Vencord's own installer does, just reproducible), not Vesktop.
    # Screen sharing with system audio works with this client on this setup
    # (confirmed in use after switching), so Vesktop's own portal-based
    # screen-share stack buys nothing here. Theme: DMS's matugen-generated
    # dank-discord.css (its "vencord" template), not Nix-managed.
    (discord.override { withVencord = true; })
    telegram-desktop

    # Phone integration - runs alongside kdeconnect-kde (configuration.nix's
    # programs.kdeconnect), reusing the same firewall ports (TCP+UDP
    # 1714-1764) that option already opens, no extra networking changes
    # needed. Both implement the same KDE Connect protocol though, so if
    # they're both advertising/listening at once, only one is likely to
    # actually hold the discovery port at a time - not a conflict Nix can
    # resolve, just something to be aware of if pairing acts up.
    valent

    # Desktop utilities - no DE-provided file manager/camera app now that
    # KDE Plasma's gone; DMS doesn't ship one itself.
    #
    # Nautilus (GNOME), not Dolphin/Ark/Thunar - after Thunar's archive
    # extraction turned out unreliable here, Dolphin fixed that (KIO handles
    # file associations/archives independently of GTK/GIO) but needed a
    # dedicated QT_QPA_PLATFORMTHEME=kde wrapper plus kded/plasma-integration/
    # a kdeglobals patch just to render its own icon-view labels correctly,
    # since it was the only KDE Frameworks app in an otherwise GTK-first
    # setup. Nautilus is GTK4/libadwaita, so it follows the dark-mode/
    # accent-color portal signal this setup already had working correctly
    # for every other GTK4 app, and its archive extraction (gnome-autoar) is
    # built directly into the file manager itself - no separate backend
    # package or MIME-default resolution to go wrong at all.
    nautilus

    # GNOME's VM/box manager - a GTK4/libadwaita frontend over libvirt,
    # same toolkit reasoning as Nautilus above. virtualisation.libvirtd is
    # already enabled in configuration.nix (it's what backs virt-manager
    # too), so this only needed the frontend package.
    gnome-boxes

    # snapshot, not kamoso/webcamoid - GNOME's actively-maintained camera
    # app (Cheese's replacement), GTK4, same reasoning as Nautilus: stays in
    # the one consistent toolkit this setup is actually built around.
    snapshot

    # Image viewer, text editor, PDF reader, video player, music player -
    # swapped from the XFCE/X-apps picks (ristretto/mousepad/xreader/
    # celluloid) to GNOME's own GTK4/libadwaita apps, matching the Nautilus
    # switch instead of just being "any GTK3 app that themes fine":
    #
    # - loupe replaces ristretto (GNOME's current image viewer, Eye of
    #   GNOME's GTK4 successor).
    # - gnome-text-editor replaces mousepad (GNOME's current default editor).
    # - papers replaces xreader (GNOME's current document viewer, the
    #   libadwaita fork that's replacing Evince).
    # - showtime replaces celluloid for video. One real trade-off: Showtime
    #   is GStreamer-backed (same as old Totem), not mpv - mpv/celluloid has
    #   broader out-of-the-box codec/subtitle support. If a video format
    #   misbehaves, that's why; swap back to celluloid if it's a problem.
    # - amberol is new (nothing handled single-file audio playback before) -
    #   GNOME's minimal single-track player, not a library manager like
    #   gnome-music, matching the "double-click a file" role the others play.
    loupe
    gnome-text-editor
    papers
    showtime
    amberol
    gnome-calculator

    # Games & emulation
    prismlauncher
    heroic
    cemu
    dolphin-emu
    azahar
    steam-rom-manager
    inputs.bedrock-on-linux.packages.${pkgs.stdenv.hostPlatform.system}.default
    (retroarch.withCores (cores: with cores; [
       bsnes
       mesen
       sameboy
     ]))

    # Creative, 3D & printing
    krita
    blender-rocm
    godot
    freecad
    orca-slicer
    printrun

    # Audio
    easyeffects
    open-scq30

    # System & fun
    hyfetch
  ];

  # ── default applications (Settings → Apps → Default Apps) ──────────────
  # Used to be xdg.mimeApps.defaultApplications, which turned out to still
  # clobber DMS's own Default Apps page on every switch even after dropping
  # the browser/mail/archive-manager entries that directly duplicated it:
  # xdg.mimeApps manages ~/.config/mimeapps.list as a single symlinked file
  # with no merge behavior, so declaring *any* entry there means the whole
  # file gets replaced with only what Nix declares on every
  # `nixos-rebuild switch` - wiping out every pick DMS had written in the
  # meantime (browser, PDF reader, image viewer, etc.), not just the ones
  # that actually overlapped. Confirmed live: the deployed file had DMS's
  # own Helium/Papers/Loupe entries sitting right next to these 5, proof
  # it's a plain mutable file DMS edits in place, not something that can
  # coexist with a declarative symlink.
  #
  # Scheme handlers DMS has no picker for at all still need to be set
  # somehow, so this calls the same `xdg-mime default` DMS itself uses -
  # it edits the file in place instead of replacing it, so it coexists
  # with whatever DMS has written instead of overwriting it.
  home.activation.setSchemeHandlerDefaults =
    let
      handlers = {
        "x-scheme-handler/discord" = "discord.desktop";
        "x-scheme-handler/heroic" = "com.heroicgameslauncher.hgl.desktop";
        "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
        "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
        "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
      };
      setOne = mime: desktop: ''
        run ${pkgs.xdg-utils}/bin/xdg-mime default ${desktop} ${mime}
      '';
    in
    config.lib.dag.entryAfter [ "writeBoundary" ] (
      lib.concatStringsSep "\n" (lib.mapAttrsToList setOne handlers)
    );
}
