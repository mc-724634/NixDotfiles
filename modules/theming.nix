{ config, lib, pkgs, ... }:

let
  # One font identity for GTK and Qt: the two families configuration.nix
  # installs on purpose (fonts.packages), at the size GTK apps already
  # rendered with. Feeds both dconf (GTK, below) and qtengine (Qt, below).
  fonts = {
    ui = { family = "Noto Sans"; size = 10; };
    mono = { family = "Hack"; size = 10; };
  };
  fontName = f: "${f.family} ${toString f.size}";
in
{
  # "Communication with the local password server failed" on smb:// (and
  # any other GVFS network-location) connections - GVFS needs a running
  # org.freedesktop.secrets provider to store/retrieve the login, and
  # nothing on this system ever provided one (no GNOME session/GDM, no
  # PAM-triggered keyring start elsewhere). Confirmed live: no
  # gnome-keyring/kwalletd process, nothing registered on the session D-Bus
  # for secrets/keyring/wallet at all. This starts gnome-keyring's daemon as
  # a systemd user service and registers it for the secrets D-Bus name.
  services.gnome-keyring.enable = true;

  # ── Qt ──────────────────────────────────────────────────────────────────
  # Platform theme: qtengine. Full investigation and evidence:
  # docs/audits/2026-12-12-qt-theming-investigation.md
  #
  # DMS publishes its Qt colors as a KDE color scheme,
  # ~/.local/share/color-schemes/DankMatugen.colors (its "kcolorscheme"
  # matugen template, regenerated on every wallpaper/theme change). Only a
  # KDE-aware platform theme can read that format. The previous setup
  # (home-manager's "qtct" = plain upstream qt5ct/qt6ct) can't, and every Qt
  # app silently fell back to Qt's stock light palette. The NUR qt6ct-kde
  # overlay meant to fix that replaced kdePackages.qt6ct, but home-manager
  # installs qt6Packages.qt6ct, so the fix never reached the system.
  #
  # qtengine reads the KDE scheme natively (KColorScheme), is packaged in
  # nixpkgs (Hydra-cached), is a first-class DMS target (`dms matugen
  # qtengine`, `dms doctor`), and repaints running apps when DMS rewrites the
  # scheme file. It is Qt6-only; every Qt GUI app on this system is Qt6.
  #
  # The qt module puts QT_QPA_PLATFORMTHEME=qtengine in BOTH login-shell
  # variables and ~/.config/environment.d (the systemd user manager: DMS,
  # portals, everything DMS launches), and the plugin on QT_PLUGIN_PATH.
  # Processes Hyprland spawns directly get the same value from
  # user-config.lua, substituted from this option by modules/hyprland.nix.
  qt = {
    enable = true;
    platformTheme = {
      name = "qtengine";
      package = pkgs.qtengine;
    };
  };

  # tela-icon-theme and bibata-cursors are just the packages - makes them
  # discoverable in DMS's icon/cursor-theme pickers, same as any other
  # package on XDG_DATA_DIRS. Nothing here sets either one as active.
  #
  # adw-gtk3 is different - it's not something DMS picks for you, it's load-
  # bearing infrastructure for DMS's own theming to work at all (see below).
  #
  # kdePackages.breeze is the same class of thing for Qt apps: it provides
  # the Breeze widget-style plugin that qtengine's theme.style (below) names.
  # Without it qtengine falls back to Qt's built-in Fusion style.
  home.packages = [ pkgs.tela-icon-theme pkgs.bibata-cursors pkgs.adw-gtk3 pkgs.kdePackages.breeze ];

  # qtengine's config, ~/.config/qtengine/config.json, is shared with DMS:
  # when its "qtengine" template is enabled (DMS Settings > Appearance >
  # App theming > Matugen templates), DMS rewrites theme.colorScheme and
  # theme.iconTheme atomically and keeps every other key. So the file can't
  # be a read-only home-manager symlink.
  # Instead, every activation merges in the keys Nix owns, and seeds DMS's
  # two keys only when they're missing. Seeding matters beyond Qt apps: DMS
  # (a Qt app itself) resolves its own launcher/taskbar icons through this
  # plugin, so an empty iconTheme would drop it to bare hicolor icons.
  home.activation.qtengineConfig =
    let
      jq = lib.getExe pkgs.jq;
      dconf = lib.getExe pkgs.dconf;
      # Nix-owned keys, enforced on every activation (DMS never writes them).
      nixOwned = builtins.toJSON {
        theme = {
          style = "Breeze";
          font = fonts.ui;
          fontFixed = fonts.mono;
        };
        # qtengine defaults to KDE-style single-click activation; Qt apps
        # here have always used double-click.
        misc.singleClickActivate = false;
      };
    in
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      qtengineCfg=${lib.escapeShellArg "${config.xdg.configHome}/qtengine/config.json"}
      # The exact path DMS writes, so its own merge leaves this key alone.
      qtengineScheme=${lib.escapeShellArg "${config.xdg.dataHome}/color-schemes/DankMatugen.colors"}
      # DMS keeps the active icon theme (its recolored Tela-dms-<hash>
      # overlay) in dconf; seed Qt with the same one.
      qtengineIcons=$(${dconf} read /org/gnome/desktop/interface/icon-theme 2>/dev/null | tr -d "'") \
        || qtengineIcons=""

      # A malformed or unexpectedly shaped file warns and is left alone
      # instead of failing: activation runs under `set -eu -o pipefail`, and
      # a bad user file must never abort the rest of the home-manager
      # switch. (Real I/O errors while writing still fail it, like any other
      # home-manager write.)
      qtengineOld='{}'
      if [ -s "$qtengineCfg" ]; then qtengineOld=$(<"$qtengineCfg"); fi
      if ! qtengineNew=$(${jq} --argjson nix ${lib.escapeShellArg nixOwned} \
          --arg scheme "$qtengineScheme" --arg icons "$qtengineIcons" '
            if type == "object"
              and ((.theme // {}) | type) == "object"
              and ((.misc // {}) | type) == "object"
            then
              . * $nix
              | .theme.colorScheme //= $scheme
              | if $icons != "" then .theme.iconTheme //= $icons else . end
            else error("unexpected structure") end
          ' <<<"$qtengineOld" 2>/dev/null); then
        warnEcho "$qtengineCfg is not a valid qtengine config; left untouched (Qt apps stay unthemed until it is fixed or deleted)"
      elif [ "$(${jq} -S . <<<"$qtengineNew")" != "$(${jq} -S . <<<"$qtengineOld")" ]; then
        if [[ -v DRY_RUN ]]; then
          echo "Would update $qtengineCfg"
        else
          mkdir -p "$(dirname "$qtengineCfg")"
          # Same atomic temp-file + rename DMS uses, so qtengine's file
          # watcher in running apps never sees a half-written file.
          qtengineTmp=$(mktemp "$qtengineCfg.XXXXXX")
          printf '%s\n' "$qtengineNew" >"$qtengineTmp"
          chmod 644 "$qtengineTmp"
          mv -f "$qtengineTmp" "$qtengineCfg"
        fi
      fi
    '';

  # ── GTK ─────────────────────────────────────────────────────────────────
  # gtk-theme: confirmed live (Thunar): dconf had org.gnome.desktop.interface
  # gtk-theme explicitly set to an *empty string* - once GTK3's GSettings-
  # backed settings source is active, that empty value wins over
  # gtk-theme-name in settings.ini entirely (not "ini isn't read", GSettings
  # already owns the property). Setting this is what actually makes
  # gtk-theme-name below take effect - without it, settings.ini's value is
  # silently shadowed.
  #
  # Fonts: these values were already in dconf, in KDE's double-space form
  # ('Noto Sans  10', 'Hack  10' - left there by the old Plasma session's GTK
  # sync), and are what GTK/libadwaita apps render with; declaring them keeps
  # GTK and Qt on the same `fonts` above instead of an undeclared leftover.
  # DMS only ever reads font keys, never writes them.
  dconf.settings."org/gnome/desktop/interface" = {
    gtk-theme = "adw-gtk3-dark";
    font-name = fontName fonts.ui;
    document-font-name = fontName fonts.ui;
    monospace-font-name = fontName fonts.mono;
  };

  # Cursor and icon theme are deliberately NOT declared via
  # home.pointerCursor/gtk.enable - DMS's own settings app and
  # `dms cursor-theme install` / `dms icon-theme install` own this end to
  # end, copying theme files into the icon directory itself. Letting
  # gtk.enable manage the whole settings.ini would fight that on every
  # switch, same class of conflict already hit with the Hyprland config and
  # Qt plugin path. Pick Bibata Modern Classic and Tela through DMS's
  # settings app.
  #
  # Two confirmed gaps, patched narrowly below rather than handing the whole
  # file to gtk.enable (which would fight whatever else DMS writes there):
  #
  # 1. The cursor picker writes the Hyprland-level env vars (dms/cursor.lua)
  #    but never writes gtk-cursor-theme-name into settings.ini. Apps that
  #    resolve their cursor via GTK settings rather than XCURSOR_THEME
  #    (confirmed with Spotify and Steam, both XWayland clients) fell back
  #    to a generic cursor as a result.
  #
  # 2. gtk-theme-name was never set at all (empty), by anyone - DMS only
  #    ever injects color *overrides* (dank-colors.css, @define-color), it
  #    doesn't pick a base theme. With no theme set, GTK3 falls back to its
  #    own built-in Adwaita, which uses the *legacy* color variable names
  #    (@theme_bg_color etc.) - DMS's overrides target the *libadwaita*
  #    names (window_bg_color, headerbar_bg_color, etc.), which that
  #    fallback theme never reads. Confirmed live in Thunar: icons/cursor
  #    themed fine (separate mechanism), but no color changes took effect
  #    at all. adw-gtk3 is a GTK3 theme purpose-built to use the libadwaita
  #    variable set (confirmed by grepping its own CSS) - setting it as the
  #    active theme is what makes DMS's overrides land on anything.
  home.activation.fixGtkTheme =
    let
      settings = {
        gtk-cursor-theme-name = "Bibata-Modern-Classic";
        gtk-cursor-theme-size = "24";
        gtk-theme-name = "adw-gtk3-dark";
      };
      patchKey = key: value: ''
        if command grep -q "^${key}=" "$f"; then
          run sed -i "s/^${key}=.*/${key}=${value}/" "$f"
        else
          run sed -i "/^\[Settings\]/a ${key}=${value}" "$f"
        fi
      '';
      patchFile = file: ''
        f="$HOME/.config/${file}"
        mkdir -p "$(dirname "$f")"
        if [ ! -e "$f" ]; then
          run bash -c 'printf "[Settings]\n" > "'"$f"'"'
        fi
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList patchKey settings)}
      '';
    in
    config.lib.dag.entryAfter [ "writeBoundary" ] (
      lib.concatStringsSep "\n" (map patchFile [ "gtk-3.0/settings.ini" "gtk-4.0/settings.ini" ])
    );

  # Same deal for sounds - just installed to the standard XDG sound-theme
  # path (~/.local/share/sounds/), nothing here sets it as active. Pick it
  # through DMS's settings app.
  xdg.dataFile."sounds/modern-minimal-ui-sounds-v1.2".source =
    ../extras/sounds/modern-minimal-ui-sounds-v1.2;
}
