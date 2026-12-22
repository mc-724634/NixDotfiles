{ config, lib, pkgs, inputs, ... }:

# Live, wallpaper-matched Spotify theming - the Caelestia-shell approach
# (matugen writes spicetify's color.ini, a persistent writable Spotify copy
# gets patched by the real `spicetify` CLI) ported onto DMS, which doesn't
# expose a matugen templating hook the way Caelestia's own CLI does.
#
# Four things learned the hard way getting this working (see
# docs/audits for the full session) that any future change here needs to
# respect:
#
# 1. `programs.spicetify` (spicetify-nix) patches Spotify at *Nix build
#    time*, producing a new immutable store path per rebuild - fine for a
#    static theme, useless for anything that needs to change without a
#    rebuild. This instead keeps its own persistent, writable copy of
#    Spotify outside the store and patches that at *activation time*, the
#    same way Caelestia's own CLI does.
#
# 2. nixpkgs' own `spotify` package wraps its binary with a generated
#    launcher script whose final line is `exec -a "$0"
#    "/nix/store/<hash>-spotify-.../share/spotify/.spotify-wrapped"` - an
#    ABSOLUTE path back to that exact build's own store output, not a
#    self-relative one. Copying `share/spotify/` anywhere else and running
#    the copied `spotify` launcher silently still execs the pristine,
#    unpatched original - confirmed via Chrome DevTools Protocol (the
#    rendered DOM had no colors.css/user.css/Spicetify.Config at all)
#    despite the copy's own Apps/xpui files being correctly patched on disk.
#    `refreshSpotifyWritableCopy` below rewrites that one exec line to point
#    at the writable copy's own `.spotify-wrapped` every time it resyncs.
#
# 3. A bare color.ini (spicetify's "replace_colors" hex-substitution with no
#    custom theme CSS) does not visibly recolor this Spotify version at all
#    - confirmed live, reverted to stock black/green. Only a real theme
#    whose CSS references `var(--spice-*)` (here: the same Catppuccin theme
#    spicetify-nix already vendors) actually works. The accent/background
#    *tones* are dynamic; the Catppuccin-shaped extra keys its CSS expects
#    (rosewater, mauve, etc.) are an approximation collapsed onto DMS's much
#    smaller real color set - see sync-colors.py's docstring.
#
# 4. Spotify doesn't re-read colors.css on its own, and Caelestia's own fix
#    for that (`spicetify watch -s`) turns out to force a full page reload on
#    every change (confirmed live - "Reloaded Spotify" in its log each time),
#    not a seamless update. sync-colors.py instead pushes the new values
#    directly into any already-open Spotify window as inline CSS custom
#    properties over the Chrome DevTools Protocol - instant, no reload - via
#    the fixed --remote-debugging-port the desktop entry below always adds.
#    That debug port only binds to 127.0.0.1, but it's a standing local
#    attack surface for as long as Spotify is running: any other local
#    process could attach to it and run arbitrary JS in Spotify's renderer.
#    Accepted knowingly for the instant-recolor win on a single-user machine.

let
  spicePkgs = inputs.spicetify-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  theme = spicePkgs.themes.catppuccin;

  writableSpotifyDir = "${config.home.homeDirectory}/.local/share/spotify-writable";

  # Arbitrary fixed port picked to avoid colliding with the common 9222
  # default other tools expect - must stay in sync with sync-colors.py's
  # SPOTIFY_CDP_PORT fallback (set explicitly below regardless).
  cdpPort = 36283;

  extensions = [
    spicePkgs.extensions.shuffle
    spicePkgs.extensions.beautifulLyrics
    spicePkgs.extensions.adblockify
    spicePkgs.extensions.volumePercentage
    spicePkgs.extensions.copyLyrics
  ];

  configXpui = pkgs.writeText "spicetify-config-xpui.ini" ''
    [Setting]
    current_theme          = dynamic
    inject_theme_js        = 1
    inject_css             = 1
    spotify_launch_flags   =
    always_enable_devtools = 0
    color_scheme           = dynamic
    replace_colors         = 1
    overwrite_assets       = 0
    check_spicetify_update = 0
    spotify_path           = ${writableSpotifyDir}/share/spotify
    prefs_path             = ${config.home.homeDirectory}/.config/spotify/prefs

    [Preprocesses]
    disable_sentry     = 1
    disable_ui_logging = 1
    remove_rtl_rule     = 1
    expose_apis        = 1

    [AdditionalOptions]
    extensions            = ${lib.concatMapStringsSep "|" (e: e.name) extensions}
    custom_apps           =
    sidebar_config        = 0
    home_config           = 1
    experimental_features = 1

    [Patch]
  '';
in
{
  xdg.configFile = {
    "spicetify/Themes/dynamic/user.css".source = "${theme.src}/user.css";
    "spicetify/Themes/dynamic/theme.js".source = "${theme.src}/theme.js";
    "spicetify/Themes/dynamic/assets".source = "${theme.src}/assets";
  } // lib.listToAttrs (map
    (e: {
      name = "spicetify/Extensions/${e.name}";
      value.source = "${e.src}/${e.name}";
    })
    extensions);

  home.packages = [
    pkgs.spotify # unpatched - only here for its desktop entry/icons
    pkgs.spicetify-cli
    pkgs.websocat
  ];

  xdg.desktopEntries.spotify = {
    name = "Spotify";
    genericName = "Music Player";
    exec = "${writableSpotifyDir}/share/spotify/spotify --remote-debugging-port=${toString cdpPort} %U";
    icon = "spotify-client";
    terminal = false;
    categories = [ "Audio" "Music" "Player" ];
    mimeType = [ "x-scheme-handler/spotify" ];
  };

  home.activation.refreshSpotifyWritableCopy =
    config.lib.dag.entryAfter [ "writeBoundary" ] ''
      run install -m 600 -D ${configXpui} "$HOME/.config/spicetify/config-xpui.ini"

      run mkdir -p "${writableSpotifyDir}/share"
      run ${pkgs.rsync}/bin/rsync -a --delete "${pkgs.spotify}/share/spotify" "${writableSpotifyDir}/share/"
      run chmod -R u+w "${writableSpotifyDir}/share/spotify"

      # See module header, point 2 - the generated wrapper execs an
      # absolute path back into the original package's own store output.
      run sed -i \
        's|exec -a "\$0" "/nix/store/[^"]*/share/spotify/\.spotify-wrapped"|exec -a "\$0" "${writableSpotifyDir}/share/spotify/.spotify-wrapped"|' \
        "${writableSpotifyDir}/share/spotify/spotify"

      run env SPOTIFY_CDP_PORT=${toString cdpPort} WEBSOCAT_BIN=${pkgs.websocat}/bin/websocat \
        ${pkgs.python3}/bin/python3 ${../extras/spicetify/sync-colors.py}

      # spicetify exits with an error, aborting the whole activation, if
      # Spotify's prefs file is missing - and Spotify only creates it on its
      # first start. An empty one gives the same result.
      if [ ! -e "$HOME/.config/spotify/prefs" ]; then
        run install -m 600 -D /dev/null "$HOME/.config/spotify/prefs"
      fi

      run rm -rf "$HOME/.local/state/spicetify"
      # -n: spicetify's commands restart/launch Spotify by default after
      # running - undesired here since this activation script runs on every
      # switch regardless of whether Spotify should be open right now.
      run ${pkgs.spicetify-cli}/bin/spicetify -n backup apply
    '';

  systemd.user.services.dank-spicetify-sync = {
    Unit.Description = "Regenerate Spotify's live color scheme from DMS's matugen output";
    Service = {
      Type = "oneshot";
      Environment = [
        "SPOTIFY_CDP_PORT=${toString cdpPort}"
        "WEBSOCAT_BIN=${pkgs.websocat}/bin/websocat"
      ];
      ExecStart = "${pkgs.python3}/bin/python3 ${../extras/spicetify/sync-colors.py}";
    };
  };

  systemd.user.paths.dank-spicetify-sync = {
    Unit.Description = "Watch DMS's GTK colors for Spotify color-scheme sync";
    Path.PathModified = "%h/.config/gtk-4.0/dank-colors.css";
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
