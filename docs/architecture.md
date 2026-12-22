# Architecture

How this configuration fits together: which file owns what, how the session
starts, how environment variables and colors propagate, and where the
privilege boundaries are. Evergreen — kept current with the code. Dated
history and evidence live in [`audits/`](audits/); the README is the short
version.

## 1. Flake and module map

```
flake.nix
 ├─ inputs (all follow this flake's nixpkgs unless noted)
 │   nixpkgs ............ nixpkgs/nixos-26.11 (registry ref, pinned by flake.lock)
 │   home-manager ....... release-26.11
 │   lanzaboote ......... v1.1.0           Secure Boot (signs systemd-boot + UKIs)
 │   nix-flatpak ........ v0.8.0           declarative Flatpak (no inputs of its own)
 │   helium-flake ....... Helium browser package + NixOS module + overlay
 │   spicetify-nix ...... Spotify extensions/themes (sources only; see spotify-theme.nix)
 │   dux-shell .......... Dux Shell (DMS) package + NixOS module
 │   dux-greeter ........ dms-greeter package + NixOS module
 │   bedrock-on-linux ... NOT following nixpkgs (targets unstable; own nixpkgs, Qt 6.12)
 └─ nixosConfigurations.nixos = nixosSystem {
      configuration.nix ─┬─ hardware-configuration.nix   (generated; never hand-edit)
                         └─ helium-flake.nixosModules.default
      home-manager.nixosModules.home-manager ── users.mc = home.nix
      lanzaboote / nix-flatpak / dux-shell / dux-greeter NixOS modules
    }

home.nix ─┬─ modules/hyprland.nix       session: Lua config seeding, user-config.lua,
          │                             LuaLS stubs, NIXOS_OZONE_WL, hypr-ws-switch
          ├─ modules/theming.nix        Qt (qtengine), GTK, fonts, icon/cursor/sound
          │                             packages
          ├─ modules/shell.nix          fish, Starship, Ghostty
          ├─ modules/fastfetch.nix      fastfetch + extras/fastfetch/config.jsonc
          └─ modules/spotify-theme.nix  writable Spotify + spicetify + live recolor
```

`specialArgs` passes `helium-flake` and `dux-greeter` to `configuration.nix`;
Home Manager modules get `inputs` (`extraSpecialArgs`) and `osConfig` (the
NixOS config, provided by the Home Manager NixOS module). `useGlobalPkgs`
means Home Manager uses the system's `pkgs` (same overlays, same nixpkgs).

**NixOS vs Home Manager**: system-level, hardware-adjacent or multi-user
things (boot, kernel, drivers, networking, system services, sudo/polkit, the
greeter, Hyprland/DMS *enablement*) live in `configuration.nix`. Everything
about `mc`'s own session lives in `home.nix` and `modules/`.

## 2. Boot and login chain

```
UEFI (Secure Boot, keys in /var/lib/sbctl) ─> systemd-boot, signed by Lanzaboote
  (loader.timeout = 0: menu hidden; hold Space at power-on to show it)
 └─> signed UKI ─> systemd initrd ─> LUKS unlock via TPM2 (passphrase fallback)
      └─> greetd ─> dms-greeter inside its own Hyprland (user "greeter")
            cache: /var/lib/dms-greeter  <── dms-greeter-sync (root, sandboxed)
           └─> login ─> UWSM ─> wayland-wm@hyprland.desktop.service ─> Hyprland
```

## 3. Session chain (after login)

```
systemd --user manager            env: PAM (/etc/pam/environment) + environment.d
 ├─ UWSM env preloader            exports /etc/profile's login env to the manager
 ├─ wayland-wm@hyprland.desktop.service ─ Hyprland
 │    ├─ hyprland.lua → require chain → dms/*.lua → dms/user-config.lua (last)
 │    ├─ hyprland.start: hyprpolkitagent
 │    └─ children: keybind launches, terminals   env: manager env + hl.env()
 ├─ graphical-session.target
 │    ├─ dms.service (Type=notify, Restart=on-failure) ─ Dux Shell (Quickshell, Qt 6)
 │    │    └─ apps launched from DMS's launcher       env: manager env
 │    ├─ xdg-desktop-portal{,-hyprland,-gtk}
 │    ├─ dank-spicetify-sync.path ─> .service (sync-colors.py)
 │    └─ gvfs, kdeconnect autostart, flatpak session helper
 └─ gnome-keyring (secrets for GVFS/smb)
```

Under UWSM, *everything graphical descends from the systemd user manager*.
That is why `~/.config/environment.d` (Home Manager's
`systemd.user.sessionVariables`) is the single right place for session-wide
variables.

## 4. Environment variables

| Variable | Declared in | Reaches |
|---|---|---|
| `QT_QPA_PLATFORMTHEME=qtengine` | `modules/theming.nix` (`qt.platformTheme`) | environment.d → manager → everything; `hm-session-vars` → shells |
| same, for Hyprland's children | `user-config.lua` `hl.env`, value substituted from the option above | overrides `hyprland.lua`'s `DMS_STARTUP` `gtk3` |
| `QT_QPA_PLATFORMTHEME_QT6` | `user-config.lua` only, same value | DMS's own checks only — Qt ignores it |
| `QT_PLUGIN_PATH`, `QML2_IMPORT_PATH` | Home Manager `qt` module | environment.d + shells |
| `NIXOS_OZONE_WL=1` | `modules/hyprland.nix` (`systemd.user.sessionVariables`) | environment.d → everything graphical |
| `XCURSOR_*`, `HYPRCURSOR_*` | DMS's cursor picker → `dms/cursor.lua` `hl.env` | Hyprland's children only (known gap, harmless — see audits) |
| `QT_QPA_PLATFORM`, `ELECTRON_OZONE_PLATFORM_HINT`, `TERMINAL` | seeded `hyprland.lua` `DMS_STARTUP` block | Hyprland's children only (harmless) |

Rules: a variable the whole graphical session needs goes in
`systemd.user.sessionVariables`. `home.sessionVariables` reaches only shells
(UWSM does not import `hm-session-vars.sh`). `hl.env` is for overriding the
seeded `hyprland.lua`, nothing else. `systemctl --user set-environment` hooks
are not used: they race the units they're meant to reach.

## 5. Configuration ownership

Three kinds of files land in `$HOME`:

1. **Nix-managed** (read-only symlinks into the store; repo edits apply on
   every switch): `~/.config/hypr/dms/user-config.lua`,
   `~/.config/hypr/.luarc.json`, `~/.local/bin/hypr-ws-switch`, fish/Starship/
   Ghostty/fastfetch config, environment.d, spicetify themes, the sound theme,
   `~/.config/dms/config.d/10-hyprland.json` (DMS merges it over its own
   `settings.json` when it starts).
2. **Seeded once** (`home.activation.seedHyprlandConfig` copies from
   `extras/hyprland/` only if absent; afterwards DMS/user-owned): `hyprland.lua`
   and `dms/*.lua` except `user-config.lua`. Editing the repo copy changes
   only *fresh* installs. Two empty placeholders are created the same way,
   because the first activation fails without them:
   `~/.config/ghostty/themes/dankcolors` (DMS fills it) and
   `~/.config/spotify/prefs` (Spotify does).
3. **Shared, merged in place** (both Nix and DMS write; Nix touches only its
   keys): `~/.config/qtengine/config.json` (jq merge),
   `~/.config/gtk-{3,4}.0/settings.ini` (cursor + `gtk-theme-name` lines),
   `~/.config/mimeapps.list` (`xdg-mime default` for scheme handlers only),
   dconf `org/gnome/desktop/interface` (Home Manager `dconf.settings`:
   `gtk-theme` and font keys only).

Hyprland fragments after the seed:

| File | Rewritten by |
|---|---|
| `dms/colors.lua` | DMS matugen, every wallpaper/theme change |
| `dms/layout.lua` | DMS Settings (compositor layout: gaps, borders, rounding, blur) |
| `dms/outputs.lua` | DMS Settings → Displays |
| `dms/cursor.lua` | DMS cursor-theme picker |
| `dms/input.lua` | DMS Settings → Input |
| `dms/animations.lua` | DMS compositor animation settings |
| `dms/windowrules.lua` | DMS window-rule UI |
| `dms/binds-user.lua` | DMS keybind editor — **rewritten wholesale on save; only `hl.bind`/`hl.unbind` lines survive** |
| `dms/binds.lua` | Nothing at runtime (`dms setup` only) |
| `hyprland.lua` | Nothing at runtime. `dms setup` would back it up to `.dms-backups/` and replace it with DMS's stock template, which lacks `require("dms.user-config")` (see the maintenance guide). DMS's settings pages can re-add a missing *DMS* `require` line ("repair", with a backup) |
| `dms/user-config.lua` | Nothing — Nix-managed symlink, required last so it wins |

So: keybinds go in `binds-user.lua` (via DMS's editor or the repo seed);
every other hand-written Hyprland setting goes in `user-config.lua`.

## 6. Theming pipeline

```
wallpaper ─> DMS matugen ─┬─ gtk ........... ~/.config/gtk-{3,4}.0/dank-colors.css ─> GTK3 (adw-gtk3-dark), GTK4
                          │                   └─ dank-spicetify-sync.path ─> sync-colors.py ─> Spotify (CDP, live)
                          ├─ kcolorscheme .. ~/.local/share/color-schemes/DankMatugen.colors
                          │                   └─ qtengine (Qt 6 apps + DMS itself; live repaint)
                          ├─ hyprland ...... ~/.config/hypr/dms/colors.lua (borders)
                          ├─ ghostty ....... ghostty theme "dankcolors"
                          ├─ vencord ....... dank-discord.css
                          ├─ vscode / ...    (per DMS Settings → Appearance → App theming → Matugen templates)
                          └─ dconf accent-color / color-scheme (libadwaita's fixed accent enum)
DMS icon theme ─> dux-icons-dms-<hash> (Dux Icons) ─> dconf icon-theme, GTK settings.ini, qtengine iconTheme*
DMS cursor theme ─> dms/cursor.lua (Hyprland) ; Nix pins GTK's cursor lines (settings.ini)
DMS session/settings ─> dms-greeter-sync ─> /var/lib/dms-greeter (login screen)
```

\* qtengine's `iconTheme` follows DMS only while DMS's *qtengine* template is
enabled (Settings → Appearance → App theming → Matugen templates); Nix seeds it at activation.

**Ownership rule**: DMS picks what is *active* (theme, icons, cursor, sound,
wallpaper, colors). Nix installs the packages and owns only the keys DMS
never writes: Qt widget style, fonts, single-click behavior, GTK base theme,
GTK cursor lines. Don't declare `home.pointerCursor`, `gtk.enable`,
`xdg.mimeApps` or `qt.qt6ctSettings`-style whole-file options — each would
replace a file DMS writes to.

## 7. Systemd units defined by this repo

| Unit | Scope | Purpose |
|---|---|---|
| `dms-greeter-sync.service` + `.path` | system | Re-run dux-greeter's own `greetd.preStart` when DMS settings/session/colors change. Root, sandboxed (writes only `/var/lib/dms-greeter`; `/home` read-only; `/var/lib/sbctl` hidden; no network) |
| `dank-spicetify-sync.service` + `.path` | user | Push DMS colors into a running Spotify when `dank-colors.css` changes |
| `dms.service` | user | From `programs.dank-material-shell.systemd.enable` (upstream module) |
| `home-manager-mc.service` | system | Home Manager activation at boot/switch (upstream) |

## 8. Privilege boundaries

- **sudo**: wheel needs a password. NOPASSWD rules (`security.sudo.extraRules`)
  are *exact, argument-complete command lines only*: Secure Boot and boot-entry
  inspection (`sbctl status/verify/list-*`, `bootctl status`, `efibootmgr`,
  `efibootmgr -v`, `openssl x509` on the public certificates), signing
  (`sbctl sign-all`, `generate-bundles`), `nosuid,nodev` mounts of the CachyOS
  ESP/root, and six exact `install` copies of the Secure Boot keys to the
  CachyOS root. Three sudoers traps, each of which has bitten this repo:
  - `*` in arguments matches spaces and `/`. The Dec 9 audit's S1 was a root
    shell through exactly that.
  - A command listed with *no* arguments allows *any* arguments; write `""` to
    mean none (2026-12-12 S4).
  - Mounting a foreign root filesystem without `nosuid` is a root shell when
    nix-ld is the FHS loader (2026-12-12 S3).
- **Boot chain at rest**: the NixOS root auto-unlocks through the TPM2. The
  Secure Boot private keys exist on the NixOS root (encrypted) and, via the
  migration's `install` rules, on the CachyOS root (unencrypted) — see
  2026-12-12 finding S5 (accepted risk: no one else has physical access).
- **polkit**: one rule — `efibootmgr --bootnext XXXX` (four hex digits) for
  `mc` (reboot-into-CachyOS).
- **Root over user data**: `dms-greeter-sync` (sandboxed, see §7) and
  `greetd`'s own `preStart` at boot (upstream, same script).
- **Local network surfaces**: Spotify's CDP debug port (127.0.0.1, while
  Spotify runs; accepted), KDE Connect (firewall opened by
  `programs.kdeconnect`), avahi, WiVRn (`openFirewall`, not autostarted).
