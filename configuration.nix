{ pkgs, lib, config, helium-flake, dux-greeter, ... }:

{
  imports = [
    ./hardware-configuration.nix
    helium-flake.nixosModules.default
  ];

  nixpkgs.config.allowUnfree = true;

  nixpkgs.overlays = [
    helium-flake.overlays.default
    (final: prev: {
      # Blender built with ROCm (AMD GPU) support.
      blender-rocm = prev.symlinkJoin {
        name = "blender-rocm";
        paths = [ prev.pkgsRocm.blender ];
        nativeBuildInputs = [ prev.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/blender --set LD_PRELOAD "${prev.rocmPackages.rocm-comgr}/lib/libamd_comgr.so.3"
        '';
      };
    })
  ];

  # ── Boot ────────────────────────────────────────────────────────────────
  boot.kernelPackages = pkgs.linuxPackages_zen;
  boot.kernelParams = [
    "quiet"
    "splash"
    # Stock LACT-required featuremask (GFXOFF left enabled). Previously ran
    # with bit 0x8000 (PP_GFXOFF_MASK) cleared (0xffff7fff) to force GFXOFF
    # off, since this RX 6600 XT's SMU fails to disable it on its own and
    # spams "Failed to disable gfxoff!" in dmesg - reverted back to the
    # default mask at the user's request.
    "amdgpu.ppfeaturemask=0xffffffff"
    "amd_iommu=on"
    "iommu=pt"
  ];
  boot.kernel.sysctl."vm.swappiness" = 100;

  boot.plymouth = {
    enable = true;
    # Stock theme: motherboard/OEM logo from the firmware's BGRT table, with
    # the normal spinner overlaid (bundled with plymouth itself, no extra
    # themePackages needed).
    theme = "bgrt";
  };

  # The systemd initrd is required for TPM2 unlocking of the LUKS volume.
  boot.initrd.systemd.enable = true;
  boot.initrd.luks.devices."luks-bf6cf5c5-2572-48ec-ac11-70b12ae93142".crypttabExtraOpts = [
    "tpm2-device=auto"
  ];

  boot.loader.timeout = 0;
  boot.loader.efi.canTouchEfiVariables = true;
  # Lanzaboote (Secure Boot) replaces systemd-boot's own enable.
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";
  };

  # Passwordless sudo for read-only Secure Boot inspection and routine
  # re-signing, pinned to exact sbctl/bootctl/efibootmgr invocations (NixOS+
  # CachyOS shared Secure Boot migration needs to run these constantly).
  # Key enrollment/reset/rotation/creation are deliberately left off this
  # list - those still prompt for a password, on top of requiring explicit
  # approval as part of that migration's own safety rules.
  security.sudo.extraRules = [
    {
      users = [ "mc" ];
      commands = [
        { command = "/run/current-system/sw/bin/sbctl status"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/sbctl list-enrolled-keys"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/sbctl list-files"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/sbctl list-bundles"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/sbctl verify"; options = [ "NOPASSWD" ]; }
        # sbctl sign/bundle/export-enrolled-keys take an attacker-controllable
        # -o/--output path - a sudoers wildcard here would let anything
        # running as mc write arbitrary root-owned files. Left off NOPASSWD
        # deliberately; sign-all/generate-bundles have no such flag so they
        # stay safe to leave passwordless.
        { command = "/run/current-system/sw/bin/sbctl sign-all"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/sbctl generate-bundles"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/bootctl status"; options = [ "NOPASSWD" ]; }
        # The `""` means "no arguments". A sudoers command listed WITHOUT
        # arguments may be run with ANY arguments (sudoers(5), "If no
        # command line arguments are specified, the user may run the command
        # with any arguments they choose") - so a bare efibootmgr here meant
        # passwordless -c/-B/-o/-n: creating, deleting and reordering UEFI
        # boot entries, not just the listing it was added for. Confirmed
        # before the fix: `sudo -n efibootmgr -V` ran as root, while
        # `sudo -n bootctl --version` (exact rule "bootctl status") asked for
        # a password. BootNext is the polkit rule's job (below).
        { command = ''/run/current-system/sw/bin/efibootmgr ""''; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/efibootmgr -v"; options = [ "NOPASSWD" ]; }
        # sudo matches wildcards in command ARGUMENTS against the literal
        # string the caller supplies, and a slash is not special there (only
        # a wildcard in the command's own path is blocked from crossing "/" -
        # confirmed against this system's actual sudo (1.9.17p2) sudoers(5)
        # manual, "Wildcards" section: "When matching the command line
        # arguments... a slash does get matched by wildcards"). A trailing
        # "/mnt/cachyos-root/*" is therefore not scoped to that directory at
        # all - it matches "/mnt/cachyos-root/../../etc/shadow" just as
        # readily. For `find` specifically this is the textbook sudo+find
        # privilege-escalation pattern (GTFOBins): "*" also matches embedded
        # spaces, so "find /mnt/cachyos-root *" matches
        # "find /mnt/cachyos-root -exec /bin/sh \;" - a NOPASSWD root shell.
        # The three openssl rules below had the same trailing-wildcard shape
        # for a harmless reason (letting extra display flags like
        # -text/-dates through), but the matching mechanism can't tell
        # "harmless flag" from "-out /etc/cron.d/x" - tightened to exact,
        # argument-complete commands instead.
        #
        # None of this removes any capability: mc already has full sudo via
        # wheel (password-gated by default - see the plain sudoers entry,
        # not just this extraRules block). Removing a NOPASSWD rule only
        # means typing a password for that exact command again; it was never
        # the only way to run it. The cat/ls/find/install wildcard rules that
        # used to live here (reading/writing anywhere under the CachyOS
        # mounts) are removed outright rather than re-pinned to exact paths,
        # since this file can't know which exact paths the migration still
        # needs - ask before re-adding any of them.
        { command = "/run/current-system/sw/bin/openssl x509 -in /var/lib/sbctl/keys/PK/PK.pem -noout"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/openssl x509 -in /var/lib/sbctl/keys/KEK/KEK.pem -noout"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/openssl x509 -in /var/lib/sbctl/keys/db/db.pem -noout"; options = [ "NOPASSWD" ]; }
        # CachyOS lives on a separate physical disk (sda) with its own ESP -
        # these let the Secure Boot migration mount/unmount it without a
        # password each time. Still pinned to the two known CachyOS
        # partitions/mountpoints only, and - unlike the rules removed above -
        # take no wildcard arguments at all, so there's nothing for a glob to
        # escape through.
        #
        # nosuid,nodev are load-bearing, not hygiene. sda2 is a whole foreign
        # Linux root (ext4, unencrypted), which normally contains setuid-root
        # binaries, and this system's /lib64/ld-linux-x86-64.so.2 is nix-ld
        # (programs.nix-ld below). nix-ld takes the real loader from $NIX_LD
        # with no secure-exec (AT_SECURE) check - unlike glibc's own loader;
        # confirmed in nix-ld 2.0.6's source. With setuid honored on that
        # mount, `NIX_LD=<any file> /mnt/cachyos-root/usr/bin/<setuid binary>`
        # would run that file as root: a passwordless root shell through
        # these rules. nosuid makes the kernel ignore setuid bits and file
        # capabilities there. The ESP (vfat) can't carry setuid bits at all;
        # same options for consistency. The old option-less commands still
        # work, with a password (wheel). `\\,` here becomes `\,` in sudoers,
        # which requires commas in arguments to be escaped (a bare comma
        # separates commands); the command typed is plain
        # `sudo mount -o ro,nosuid,nodev /dev/sda2 /mnt/cachyos-root`.
        { command = "/run/current-system/sw/bin/mount -o ro\\,nosuid\\,nodev /dev/sda1 /mnt/cachyos-esp"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/mount -o ro\\,nosuid\\,nodev /dev/sda2 /mnt/cachyos-root"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/mount -o rw\\,nosuid\\,nodev /dev/sda1 /mnt/cachyos-esp"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/mount -o rw\\,nosuid\\,nodev /dev/sda2 /mnt/cachyos-root"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/umount /mnt/cachyos-esp"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/umount /mnt/cachyos-root"; options = [ "NOPASSWD" ]; }
        # Re-added with the destination pinned exact (no trailing wildcard,
        # unlike the versions removed above) once the real path was
        # confirmed by mounting read-only and looking: CachyOS's own sbctl
        # state mirrors this system's /var/lib/sbctl/keys layout exactly.
        # Both source and destination are now fixed strings, so sudo's
        # command match is an exact-string comparison with no glob
        # semantics at all - nothing for a wildcard to exploit, because
        # there isn't one.
        #
        # Verified safe beyond "no wildcard" alone, not just assumed:
        # - Destination-symlink substitution: tested directly (`install -D
        #   -m 0400` against a destination that was a pre-existing symlink)
        #   - GNU install unlinks the symlink and creates a fresh regular
        #   file in its place rather than writing through it. Confirmed
        #   empirically on this system's actual coreutils, not read from a
        #   man page.
        # - Even if that weren't true: both the source
        #   (/var/lib/sbctl/keys/*) and destination
        #   (/mnt/cachyos-root/var/lib/sbctl/keys/*) trees are root:root,
        #   mode 0755 directories / 0400-0444 files, confirmed not
        #   writable by mc - no permission to stage a malicious symlink in
        #   either tree in the first place, regardless of install's own
        #   behavior.
        # - No existing symlinks found anywhere under
        #   /mnt/cachyos-root/var/lib/sbctl at the time this was verified.
        { command = "/run/current-system/sw/bin/install -D -m 0400 /var/lib/sbctl/keys/db/db.key /mnt/cachyos-root/var/lib/sbctl/keys/db/db.key"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/install -D -m 0444 /var/lib/sbctl/keys/db/db.pem /mnt/cachyos-root/var/lib/sbctl/keys/db/db.pem"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/install -D -m 0400 /var/lib/sbctl/keys/PK/PK.key /mnt/cachyos-root/var/lib/sbctl/keys/PK/PK.key"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/install -D -m 0444 /var/lib/sbctl/keys/PK/PK.pem /mnt/cachyos-root/var/lib/sbctl/keys/PK/PK.pem"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/install -D -m 0400 /var/lib/sbctl/keys/KEK/KEK.key /mnt/cachyos-root/var/lib/sbctl/keys/KEK/KEK.key"; options = [ "NOPASSWD" ]; }
        { command = "/run/current-system/sw/bin/install -D -m 0444 /var/lib/sbctl/keys/KEK/KEK.pem /mnt/cachyos-root/var/lib/sbctl/keys/KEK/KEK.pem"; options = [ "NOPASSWD" ]; }
      ];
    }
  ];

  systemd.tmpfiles.rules = [
    "d /mnt/cachyos-esp 0755 root root -"
    "d /mnt/cachyos-root 0755 root root -"
  ];

  # The DMS reboot-targets widget calls efibootmgr via pkexec, not sudo, so
  # it hits polkit instead of the sudoers rules above. Scoped to just
  # --bootnext (the one-shot boot override the widget needs) - same
  # read/write split as sudo's efibootmgr NOPASSWD rules: rename/delete/
  # create still prompt.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.policykit.exec" &&
          subject.user == "mc" &&
          /^\/run\/current-system\/sw\/bin\/efibootmgr --bootnext [0-9A-Fa-f]{4}$/.test(action.lookup("command_line"))) {
        return polkit.Result.YES;
      }
    });
  '';

  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 100;
    memoryMax = 8 * 1024 * 1024 * 1024; # 8 GiB
  };

  # ── Hardware ────────────────────────────────────────────────────────────
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  hardware.amdgpu = {
    # Load amdgpu in the initrd (early KMS) so Plymouth's DRM renderer is in
    # control from the start. Without this, Plymouth starts on the generic
    # EFI framebuffer and amdgpu takes over mid-boot, resetting the display
    # and killing the spinner animation (the static BGRT logo survives the
    # handoff, but the throbber's render loop doesn't).
    initrd.enable = true;
    opencl.enable = true;
  };

  hardware.bluetooth.enable = true;

  # DDC/CI access for the monitor brightness sliders (loads i2c-dev, adds the udev rule).
  hardware.i2c.enable = true;

  services.lact.enable = true;
  systemd.services.lactd.path = [ "/run/wrappers" ];

  services.hardware.openrgb = {
    enable = true;
    package = pkgs.openrgb-with-all-plugins;
    motherboard = "amd";
  };

  # ── Networking ──────────────────────────────────────────────────────────
  networking.hostName = "nixos";
  networking.networkmanager.enable = true;

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    publish = {
      enable = true;
      userServices = true;
    };
  };

  # KDE Connect protocol/pairing - required by a DMS plugin. DE-agnostic (not
  # Plasma-specific): opens the needed firewall ports and installs the
  # kdeconnect-kde package itself.
  programs.kdeconnect.enable = true;

  # ── Locale ──────────────────────────────────────────────────────────────
  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";

  # ── Desktop (Hyprland + Dux Shell) ───────────────────────────────────────
  # Migrated off KDE Plasma (2026-11-22) - KDE is gone for good, not kept
  # around for a revert.
  #
  # Login screen is DMS's own dms-greeter (greetd-backed), not SDDM - it
  # renders in the same Hyprland compositor the rest of the session uses and
  # picks up the logged-in user's DMS wallpaper/colors, instead of a generic
  # greeter theme that has nothing to do with the rest of this setup.
  programs.dms-greeter = {
    enable = true;
    compositor.name = "hyprland";
    # The login screen is its own Hyprland instance. dms-greeter's built-in
    # config for it turns off the logo but not the splash text (the random
    # quote at the bottom of the screen); the session's hyprland.lua doesn't
    # apply here. A custom config replaces the built-in one rather than
    # adding to it, so this restates upstream's example
    # (assets/examples/dms-hypr.lua) plus the splash line, the monitor layout
    # and the focus fix below. The module's file has no .lua extension;
    # dms-greeter detects Lua from the `hl.` calls.
    #
    # Monitor layout: DMS's display settings write it to
    # ~/.config/hypr/dms/outputs.lua, which the greeter user can't read (home
    # is 0700); without it the greeter auto-places HDMI-A-1 to the right of
    # DP-1 instead of the left. configFiles below copies it into the greeter
    # cache, and dms-greeter-sync re-copies it whenever DMS rewrites it, so
    # layout changes reach the login screen at its next start. It's loaded
    # with only hl.monitor in scope: the file is user-writable and this Lua
    # runs as the greeter user with the full standard library, so anything
    # else in it errors out instead of running. A missing or broken file logs
    # to `journalctl -t dms-greeter/hyprland` and leaves Hyprland's automatic
    # layout. Whatever the layout, the cursor starts on DP-1: Hyprland moves
    # it to the middle of the first monitor it detects, after positioning it
    # (Compositor.cpp checkDefaultCursorWarp), and that is also the monitor
    # the greeter puts the password field on (Quickshell.screens[0]).
    #
    # Focus fix: the greeter maps one exclusive-keyboard layer per monitor,
    # and Hyprland gives keyboard focus to each as it maps (LayerSurface.cpp
    # onMap), so the last one to map wins - HDMI-A-1's - while the cursor and
    # the password field are on DP-1. Any pointer motion re-picks the
    # exclusive layer under the cursor (InputManager mouseMoveUnified), which
    # is why wiggling the mouse fixed it. The handler does that same motion,
    # in place, whenever a layer maps on a monitor other than the cursor's.
    compositor.customConfig = ''
      hl.env("DMS_RUN_GREETER", "1")

      hl.config({
        misc = {
          disable_hyprland_logo = true,
          disable_splash_rendering = true,
        },
      })

      local layout, err = loadfile("/var/lib/dms-greeter/outputs.lua", "t", { hl = { monitor = hl.monitor } })
      if layout then
        local ok, runErr = pcall(layout)
        if not ok then err = runErr end
      end
      if err then
        io.stderr:write("monitor layout not applied: " .. tostring(err) .. "\n")
      end

      hl.on("layer.opened", function(layer)
        local here = hl.get_monitor_at_cursor()
        if layer.monitor and here and layer.monitor.name ~= here.name then
          local pos = hl.get_cursor_pos()
          hl.dispatch(hl.dsp.cursor.move({ x = pos.x, y = pos.y }))
        end
      end)
    '';
    configHome = config.users.users.mc.home;
    # Merges with the module's own list (DMS settings/session/colors).
    configFiles = [ "${config.users.users.mc.home}/.config/hypr/dms/outputs.lua" ];
    # dms-greeter's own package wrapper only puts qtsvg + qtdeclarative on
    # QT_PLUGIN_PATH, unlike dux-shell's own "dms" binary which also carries
    # qtimageformats - so the greeter's Qt has no WebP decoder at all. Any
    # .webp wallpaper (the default dux-shell wallpapers are .webp) silently
    # fails to load and falls back to a blank/default background, even
    # though the synced cache file (confirmed correct via checksum) is
    # perfectly readable. Setting this as an env var on the greetd unit
    # didn't survive into the actual greeter process (greetd/PAM constructs
    # a fresh session environment for the "greeter" user rather than
    # inheriting the unit's), so it has to be baked directly into the
    # binary's own wrapper the same way qtsvg/qtdeclarative already are.
    package = pkgs.symlinkJoin {
      name = "dms-greeter-with-webp";
      paths = [
        (dux-greeter.packages.${pkgs.stdenv.hostPlatform.system}.dms-greeter.override {
          duxQtRuntime = config.programs.dms-greeter.duxQtRuntime.package;
        })
      ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/dms-greeter \
          --prefix QT_PLUGIN_PATH : "${pkgs.qt6.qtimageformats}/lib/qt-6/plugins" \
          --prefix NIXPKGS_QT6_QML_IMPORT_PATH : "${pkgs.qt6.qtimageformats}/lib/qt-6/qml"
      '';
    };
  };
  # dms-greeter's own sync (the module's systemd.services.greetd.preStart)
  # only runs once, when the greetd unit itself starts - it does NOT re-run
  # on every logout, so a wallpaper changed mid-session stays stale on the
  # login screen until the next reboot/service-restart, even though the
  # lock screen (rendered live inside the running Dux Shell session) always
  # matches. This re-runs that same script whenever the live config files
  # change, so the greeter's cache in /var/lib/dms-greeter stays current
  # without needing a restart. It reuses the module's preStart verbatim
  # rather than carrying a copy, so it can never drift from upstream.
  #
  # Hardening: the script runs as root over files user mc controls (the
  # config files themselves, and wallpaper/theme paths read *out of* them),
  # and the .path unit below lets mc trigger it at will. The sandbox
  # confines every write to the greeter cache (so a planted symlink can't
  # turn root's cp/mv/chown into a write anywhere else on the system), hides
  # the Secure Boot signing keys outright, and drops the network.
  # ProtectHome is needed on top of ProtectSystem=strict: "strict" leaves
  # /home, /root and /run/user writable on purpose (verified with a sandbox
  # probe) - the script only ever reads from /home.
  systemd.services.dms-greeter-sync = {
    description = "Re-sync Dux Shell wallpaper/theme into the dms-greeter cache";
    # session.json gets rewritten constantly during normal use (idle-inhibit
    # toggles, brightness, media-player state - not just wallpaper changes),
    # so this fires far more often than systemd's default 5-starts/10s limit
    # allows. Without disabling it, a burst of unrelated writes permanently
    # fails both this service and the watching .path unit until someone runs
    # `systemctl reset-failed` - defeating the point of an automatic watch.
    # (Measured: ~100 runs/hour at peak, ~110 KB copied per run - cheap.)
    startLimitIntervalSec = 0;
    script = config.systemd.services.greetd.preStart;
    serviceConfig = {
      Type = "oneshot";
      ProtectSystem = "strict";
      ProtectHome = "read-only";
      ReadWritePaths = [ "/var/lib/dms-greeter" ];
      InaccessiblePaths = [ "-/var/lib/sbctl" ];
      PrivateNetwork = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };
  systemd.paths.dms-greeter-sync = {
    description = "Watch Dux Shell config for changes to re-sync the dms-greeter cache";
    wantedBy = [ "multi-user.target" ];
    startLimitIntervalSec = 0;
    # The module's own list, minus its pre-2.0 "DankMaterialShell" paths
    # (kept upstream for old installs; never present here) - watching those
    # would only add inotify watches on ~/.config, ~/.cache and ~/.local/state.
    pathConfig.PathChanged = lib.filter (f: !lib.hasInfix "/DankMaterialShell/" f)
      config.programs.dms-greeter.configFiles;
  };
  programs.hyprland.enable = true;
  # Hyprland's own packaged session launcher (start-hyprland) invokes UWSM
  # unconditionally now, regardless of this flag - but leaving it at the
  # module's default (false) means NixOS never wires UWSM's systemd user
  # units into the session's unit search path, so the launcher's own
  # internal "systemctl --user start wayland-session-bindpid@<pid>.service"
  # call fails with "unit not found" and the whole session tears down ~10s
  # after login. Matching this to true is what actually makes the package's
  # own launcher behavior work.
  programs.hyprland.withUWSM = true;

  programs.dank-material-shell = {
    enable = true;
    # Clipboard and brightness control are built into DMS now (no toggle
    # needed - the module rejects enableClipboard/enableBrightnessControl as
    # dead options). This just backs Super+M (process list).
    enableClipboardPaste = true;
    enableSystemMonitoring = true;
    # DMS's own systemd user service (Type=notify, Restart=on-failure,
    # ordered before tray.target) instead of the bare exec Hyprland's own
    # generated startup block used to do. Gets auto-restart-on-crash and
    # auto-restart-on-package-update for free, and tray icon apps no longer
    # risk starting before DMS's tray host is actually ready. The matching
    # exec hook was removed from extras/hyprland/hyprland.lua - leaving both
    # active would race two processes for the same D-Bus name
    # (org.freedesktop.Notifications) and one would lose.
    systemd.enable = true;
  };

  fonts.packages = with pkgs; [
    hack-font # monospace font (Ghostty)
    noto-fonts
  ];

  # Makes system fonts visible to Flatpak apps.
  fonts.fontDir.enable = true;

  # ── Audio ───────────────────────────────────────────────────────────────
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;

    # module-x11-bell (redirects the old X11 system bell through libcanberra)
    # crashes the whole PipeWire server on an X11/XWayland I/O error, taking
    # every other audio client in the session down with it too. It's only
    # the legacy bell beep, so just disable it.
    extraConfig.pipewire."10-disable-x11-bell" = {
      "context.properties" = {
        "module.x11.bell" = false;
      };
    };
  };

  # ── Services & programs ─────────────────────────────────────────────────
  # Declarative flatpaks (nix-flatpak): apps installed/removed to match this
  # list on every rebuild, so nothing lingers from a manual `flatpak install`.
  services.flatpak = {
    enable = true;
    uninstallUnmanaged = true;
    remotes = [
      { name = "flathub"; location = "https://flathub.org/repo/flathub.flatpakrepo"; }
    ];
    packages = [
      "org.vinegarhq.Sober" # Roblox client
    ];
  };
  services.printing.enable = true;
  virtualisation.libvirtd.enable = true;
  # The libvirtd module always puts cloud-hypervisor on virtchd's PATH (for
  # libvirt's ch:/// driver), and nixpkgs 26.05.16066 marks it insecure
  # (GHSA-v7p5-939x-236r), which fails evaluation. VMs here run on QEMU and
  # the CH driver was never active, so drop it rather than permit the CVE.
  systemd.services.virtchd.path = lib.mkForce [ ];

  # GVFS - never installed at all on this system (nothing needed it before
  # switching to Nautilus). Without it, `gio list network:///` returns
  # "Operation not supported" - confirmed live - and Nautilus's "Network"
  # sidebar entry can't load anything. Provides gvfsd itself plus the
  # network/dnssd/smb/trash backends GTK/GNOME apps expect to just exist.
  services.gvfs.enable = true;

  # GNOME Keyring: the org.freedesktop.secrets provider GVFS saves smb://
  # logins into. "Remember forever" writes to the default collection, which
  # is the on-disk "login" keyring.
  #
  # This used to be home-manager's services.gnome-keyring (a bare user
  # service). That fixed "Communication with the local password server
  # failed", but it was only half a setup. Nothing unlocked the login keyring
  # at sign-in, so it stayed locked all session. Writing to a locked keyring
  # needs an unlock prompt, and gcr's prompter (org.gnome.keyring.SystemPrompter)
  # was never on D-Bus. Every save failed with "couldn't create system prompt:
  # ... The name is not activatable" in the daemon's journal. GVFS still used
  # the password for the live mount, so it looked remembered until logout.
  #
  # The system module puts gnome-keyring and gcr (the prompter) on D-Bus, so
  # the daemon starts on first use. It also adds the cap_ipc_lock wrapper
  # that the package's own D-Bus files Exec, and hooks PAM for TTY "login".
  services.gnome.gnome-keyring.enable = true;
  # greetd (dms-greeter) is its own PAM service, which the module doesn't
  # cover. This captures the login password and unlocks the login keyring
  # with it.
  security.pam.services.greetd.enableGnomeKeyring = true;

  services.wivrn = {
    enable = true;
    openFirewall = true;
    autoStart = false;
  };

  programs.helium.enable = true;
  # ExtensionInstallForcelist (tried for the Catppuccin Mocha Chrome theme)
  # doesn't actually work here: chrome://policy reports it as accepted, but
  # the extension never appears in the profile's extensions.settings and
  # never installs - confirmed by inspecting Preferences directly, not just
  # a timing issue. Likely deliberate: Helium's whole premise is resisting
  # exactly this kind of silent policy-forced install (the same mechanism
  # browser hijackers/corporate spyware abuse), so it validates the policy
  # schema but doesn't act on it. Install Chrome Web Store items by hand
  # instead (visit the store page in Helium, click install) - not something
  # to fight further here.
  programs.steam = {
    enable = true;
    # Steam's client UI runs inside its own FHS-compliant sandbox (bubblewrap),
    # built only from this package list - NOT from home.packages or
    # environment.systemPackages. That sandbox has its own isolated
    # filesystem image, so Bibata (installed everywhere else on this system)
    # was never actually reachable from inside it: every fix that targeted
    # the real filesystem (GTK settings.ini, XCURSOR_PATH, a shadowed
    # "Adwaita" cursor theme under ~/.local/share/icons) had zero effect
    # because Steam's sandboxed cursor lookup never saw any of it. Confirmed
    # via https://github.com/NixOS/nixpkgs/issues/437281 - this is the
    # documented, correct fix, not a guess.
    extraPackages = [ pkgs.bibata-cursors ];
  };
  programs.gamemode.enable = true;
  programs.nix-ld.enable = true;

  # fish is the login shell (programs.fish.enable also registers it in /etc/shells).
  programs.fish.enable = true;
  users.defaultUserShell = pkgs.fish;

  # ── User ────────────────────────────────────────────────────────────────
  users.users.mc = {
    isNormalUser = true;
    description = "mc";
    # "input" is what DMS's own evdev manager needs for raw input device
    # access - confirmed via its own startup warning ("Failed to initialize
    # evdev manager: insufficient permissions... Add your user to the
    # 'input' group"), logged on every single startup in the journal
    # (`journalctl --user -u dms`) without it.
    extraGroups = [ "networkmanager" "wheel" "libvirtd" "dialout" "i2c" "input" ];
  };

  # ── System packages ─────────────────────────────────────────────────────
  environment.systemPackages = with pkgs; [
    # dms-greeter's own cursor-sync logic (core/internal/launcher/cursor.go
    # in the dux-greeter source) reads cursorSettings.theme out of the
    # user's synced settings.json and sets XCURSOR_THEME/XCURSOR_PATH for
    # the login screen automatically - but only if it can find that theme
    # under one of its search dirs, which always includes
    # /run/current-system/sw/share/icons (this list). bibata-cursors is
    # already in modules/hyprland.nix's home.packages for the user session,
    # but that only reaches the user's own profile, never the system one
    # the greeter (running as a separate "greeter" user) can see.
    bibata-cursors
    wayvr
    xrizer
    sbctl
    efibootmgr # NVRAM boot-entry inspection (Secure Boot / dual-boot work)
    openssl # certificate inspection (Secure Boot key fingerprints)
    unrar
    arduino-ide
    ddcutil # DDC/CI monitor brightness control
    smartmontools # smartctl - disk health/SMART data for DMS's monitoring app
  ];

  # ── Nix ─────────────────────────────────────────────────────────────────
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Dux Labs' binary cache, the same one dux-shell's and dux-greeter's own
  # flake.nix nixConfig declare (Nix ignores flake nixConfig unless told to
  # trust it, so it has to be set here). Without it every flake update
  # rebuilds dms-shell, dux-qt-runtime and dms-greeter locally. Verified
  # 2026-12-19: all three of this config's exact store paths were cache
  # hits, even with both inputs following this flake's nixpkgs.
  nix.settings.extra-substituters = [ "https://nix-cache.duxlabs.dev" ];
  nix.settings.extra-trusted-public-keys = [ "dux-1:lrBykuzHKu9F6WsCbK83C9/uOrfqUY1kflRZtrUcMF0=" ];

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  nix.optimise = {
    automatic = true;
    dates = [ "weekly" ];
  };

  system.stateVersion = "26.05";
}
