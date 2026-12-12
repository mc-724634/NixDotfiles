# Qt theming investigation — 2026-12-12

Root-cause investigation of Qt application theming under Hyprland + Dux Shell
(DMS). Part of the 2026-12-12 engineering pass; see
[`2026-12-12-engineering-report.md`](2026-12-12-engineering-report.md) for the
whole pass and [`2026-12-12-findings-register.md`](2026-12-12-findings-register.md)
(Q1–Q5) for the register entries.

Verification vocabulary used below (same as the rest of this pass):
**Verified** (measured on this machine), **Evaluated** (Nix evaluation/build
output inspected), **Tested at runtime** (a real Qt process was run),
**Inspected, not tested** (source read only), **Unable to verify**.

## 1. Conclusion

**Every Qt application on this system has been rendering with Qt's stock light
palette, not DMS's colors — most likely since the November migration.** Icons
(Tela-dms) and the Breeze widget style were correct; the palette was not.

Root cause: DMS publishes its Qt colors as a **KDE color scheme**
(`~/.local/share/color-schemes/DankMatugen.colors`) and points qt5ct/qt6ct at
it. Reading that format requires a KDE-aware platform theme. The system ran
**plain upstream qt6ct**, which cannot parse it and silently falls back to the
default palette. The NUR `qt6ct-kde` overlay that was meant to fix exactly this
never took effect: it replaced `kdePackages.qt6ct`, but Home Manager installs
`qt6Packages.qt6ct`.

Fix (implemented, built, render-tested offscreen; **live session not yet
verified** — needs a switch and re-login): replace qt5ct/qt6ct with
**qtengine** (nixpkgs), a Qt6 platform theme that reads KDE color schemes
natively and that DMS supports first-class.

## 2. Environment as measured (before the fix) — Verified

| Context | `QT_QPA_PLATFORMTHEME` | `QT_QPA_PLATFORMTHEME_QT6` | Source of the value |
|---|---|---|---|
| systemd user manager → DMS, portals, apps DMS launches | `qt5ct` | `qt6ct` | `environment.d` (HM `qt` module: `qt5ct`) + the `systemctl --user set-environment` hook in `user-config.lua` (`_QT6`, `NIXOS_OZONE_WL`) |
| Hyprland's direct children (keybind launches, terminals) | `qt5ct` | `qt6ct` | `hl.env()` in `user-config.lua`, overriding `hyprland.lua`'s `DMS_STARTUP` block (`gtk3`) |
| Shells inside those terminals | `qt6ct` | `qt6ct` | fish re-sources `hm-session-vars.sh` (`lib.mkForce "qt6ct"`) |

Four mechanisms, three different values. Not visible in practice only
because of fact 2 below. UWSM's env preloader does **not** import
`hm-session-vars.sh` (its export list at login contains no `QT_*` variable;
`/etc/profile` doesn't source it). And the hook's `QT_QPA_PLATFORMTHEME=qt6ct`
did not stick: the manager held environment.d's `qt5ct` next to the hook's
`_QT6=qt6ct` and `NIXOS_OZONE_WL=1` (which nothing else sets) — the "four
non-unified mechanisms" were genuinely fighting. (Exactly which step re-applied
`qt5ct` — the 22:42 switch is the likely candidate — was not isolated; the
redesign makes it moot.)

`KDE_SESSION_VERSION`, `QT_STYLE_OVERRIDE`, `GTK_THEME` and `QT_QPA_PLATFORM`
(outside Hyprland's children) were unset everywhere; `XDG_CURRENT_DESKTOP=Hyprland`,
`XDG_SESSION_TYPE=wayland`.

## 3. Facts established

1. **`QT_QPA_PLATFORMTHEME_QT6` is a no-op for Qt.** Qt 6.11.3's `libQt6Gui`
   reads only `QT_QPA_PLATFORMTHEME`; nothing in nixpkgs maps the `_QT6`
   variant. Only DMS's own checks (`dms doctor`, `WallpaperColorsTab.qml`,
   `SettingsData.qtengineActive`) read it. — Verified (strings on the
   library, grep of nixpkgs) + Inspected (DMS source).
2. **`qt5ct` vs `qt6ct` as the value made no difference.** Both plugins
   register both keys; `qtdiag` (Qt 6) with either value loads the qt6ct
   plugin. — Tested at runtime.
3. **Every installed Qt GUI application is Qt 6** (11 on Qt 6.11.3:
   Telegram, EasyEffects, RetroArch, Krita, FreeCAD, Azahar, Dolphin,
   PrismLauncher, KDE Connect, OpenRGB, WiVRn; plus DMS itself). The only Qt5
   package was qt5ct; the one Qt 6.12 app is `bedrock-on-linux`, which
   deliberately follows its own (unstable) nixpkgs. — Verified (closure
   analysis).
4. **The NUR overlay was dead code.** It overrode `kdePackages.qt6ct`
   (`/nix/store/da77q8…-qt6ct-0.11`); Home Manager's `qtct` mode installs
   `qt6Packages.qt6ct` (`/nix/store/y6ragdx…-qt6ct-0.11`). The running closure
   contained only `y6ragdx`; the profile's `libqt6ct.so` was that file; `da77q8`
   did not exist in the store before this pass built it. Its `prev.system`
   deprecation warning never appeared in normal evaluation because nothing
   ever forced the attribute. — Verified.
5. **Plain qt6ct cannot use DMS's palette.** DMS's `scripts/qt.sh` (every DMS
   build since the migration) sets `color_scheme_path=…/DankMatugen.colors`
   + `custom_palette=true` in qt5ct.conf/qt6ct.conf. That file is KDE
   ColorScheme format; plain qt6ct reads only its own qtct format and falls
   back to the default palette. DMS's own UI says so: "only qt6ct requires
   qt6ct-kde". — Tested at runtime (palette below) + Inspected (DMS source).
6. **DMS itself resolves its launcher/taskbar icons through the platform
   theme.** The running `quickshell` process (Qt 6.11.3) had `libqt6ct.so`
   and `libqt6ct-style.so` mapped; DMS sets no `QS_ICON_THEME`. Whatever
   platform theme replaces qt6ct must therefore carry the icon theme from the
   first login on. — Verified (`/proc/<pid>/maps`, environ).

Measured palettes (`qtdiag`, Qt 6.11.3, same machine, same DMS colors):

| Role | Deployed (plain qt6ct) | NUR qt6ct-kde | qtengine | `DankMatugen.colors` |
|---|---|---|---|---|
| Window | `#efefef` | `#100d11` | `#100d11` | `16,13,17` = `#100d11` |
| WindowText / Text | `#000000` | `#f6eff5` | `#f6eff5` | `#f6eff5` |
| Base | `#ffffff` | `#100d11` | `#100d11` | `#100d11` |
| Highlight / Accent | `#308cc6` | `#d7b2fa` | `#d7b2fa` | `215,178,250` = `#d7b2fa` |

The deployed column is Qt's built-in default palette.

## 4. Options considered

| Option | Result | Decision |
|---|---|---|
| **A. Fix the overlay** (target `qt6Packages.qt6ct` / set `qt.platformTheme.package` to NUR qt6ct-kde) | Correct palette (measured above). DMS's qt6ct path is always on, so no DMS toggle needed. | Rejected: keeps a whole flake input (NUR) for one patched fork, local rebuild on every nixpkgs bump (not on cache.nixos.org), keeps qt5ct + the Qt5 stack, keeps sed-patching of a DMS-owned INI file for `style=`, no live repaint when DMS regenerates colors. |
| **B. qtengine** (nixpkgs `qtengine` 0.2.1) | Correct palette, Breeze style, icons, fonts (measured). | **Chosen.** See §5. |
| C. Point qt6ct at DMS's qtct-format `qt6ct/colors/matugen.conf` | Would work with plain qt6ct | Rejected: DMS's `qt.sh` rewrites `color_scheme_path` back to the KDE file whenever its "apply Qt colors" runs — a permanent write fight with DMS. |
| D. `gtk3` platform theme (DMS's non-systemd default) | Doesn't follow DMS colors (repo history: tried first, Nov 2026) | Rejected. |
| E. `kde` (plasma-integration) | Would read the KDE scheme | Rejected: pulls Plasma integration/KIO/systemsettings into a non-Plasma session for no gain over B. |

## 5. Design implemented

**Platform theme**: `qt.platformTheme = { name = "qtengine"; package = pkgs.qtengine; }`
(`modules/theming.nix`). Home Manager's qt module then:

- exports `QT_QPA_PLATFORMTHEME=qtengine` to login shells **and** to
  `~/.config/environment.d/10-home-manager.conf` (systemd user manager —
  DMS, portals, everything DMS launches);
- puts the profile's Qt plugin directories on `QT_PLUGIN_PATH`;
- installs qtengine instead of qt5ct/qt6ct (its `platformTheme.package`
  replaces the default package set).

**Hyprland's direct children**: `user-config.lua` sets
`QT_QPA_PLATFORMTHEME` (and the DMS-only `_QT6`) to `@qtPlatformTheme@`,
which `modules/hyprland.nix` substitutes from
`config.home.sessionVariables.QT_QPA_PLATFORMTHEME` — the same option, so the
value cannot diverge. This override is still required because the seeded
`hyprland.lua`'s `DMS_STARTUP` block sets `gtk3`, and that file is DMS/user-owned
after seeding (not changed by Nix).

Removed: the NUR input and overlay, `home.sessionVariables` `QT_QPA_PLATFORMTHEME
= mkForce "qt6ct"` and `QT_QPA_PLATFORMTHEME_QT6`, the `systemctl --user
set-environment` hook, the `fixQtStyle` sed patch.

**qtengine configuration** (`~/.config/qtengine/config.json`) is shared:

| Key | Owner | How |
|---|---|---|
| `theme.style` = `Breeze`, `theme.font` = Noto Sans 10, `theme.fontFixed` = Hack 10, `misc.singleClickActivate` = `false` | **Nix** | Merged on every activation (`home.activation.qtengineConfig`); DMS never writes these |
| `theme.colorScheme` | **DMS** (Nix seeds if missing) | DMS merges `$XDG_DATA_HOME/color-schemes/DankMatugen.colors`; the seed uses that exact path |
| `theme.iconTheme` | **DMS** (Nix seeds if missing) | DMS merges its active icon theme (`Tela-dms-<hash>`); the seed reads the same value from dconf |
| anything else | user | preserved |

The file cannot be a Home Manager symlink because DMS rewrites it atomically
(temp file + rename, mode 0644, other keys preserved —
`core/internal/matugen/qtengine.go`). The activation merge uses the same
atomic pattern and degrades to a warning, never an activation failure, on a
malformed file.

Why these Nix-owned values:

- **`singleClickActivate = false`**: qtengine defaults to `true`; the probe
  showed qt6ct's effective behavior here was double-click. Pinned to preserve it.
- **Fonts**: qt6ct had been resolving to DejaVu Sans 12 for *both* the UI and
  the fixed-width font (a proportional "monospace"). GTK/libadwaita apps render
  with dconf's `Noto Sans 10` / `Hack 10` — values left by the Plasma session's
  GTK sync, never declared. Both families are the ones `configuration.nix`
  installs on purpose. The pass declares them once (`fonts` in
  `modules/theming.nix`) and feeds both dconf and qtengine, so the toolkits
  match. **Visible change**: Qt UI text goes from DejaVu Sans 12 to Noto Sans
  10. One-line revert: change `fonts.ui` in `modules/theming.nix`.

**Live updates**: qtengine watches both the config file and the color-scheme
file (inotify + a single-instance D-Bus watcher fanning out to every Qt
process), so running Qt apps repaint when DMS regenerates
`DankMatugen.colors` — qt6ct never did this. — Inspected, not tested.

## 6. Verification

Tested at runtime, offscreen. A PySide6 probe (same Qt 6.11.3 as the apps)
loaded each platform theme exactly as an app would, printed what Qt resolved,
and rendered a widget sample with `QWidget.grab()`. Nothing was shown on screen.

| | Before (deployed) | After (qtengine config as generated) |
|---|---|---|
| Style | `qt6ct-style` proxy → Breeze | `qtengine` proxy → Breeze |
| Palette | stock light (`#efefef`/`#000000`/`#308cc6`) | DMS (`#100d11`/`#f6eff5`/`#d7b2fa`) |
| Icon theme | `Tela-dms-7430de85` (all probes found) | same (all probes found) |
| UI / fixed font | DejaVu Sans 12 / DejaVu Sans 12 | Noto Sans 10 / Hack 10 |
| Single-click activate | off | off |
| Selected row (focused) | white on blue | `#4c2e6c` on `#d7b2fa`, icon legible |

Also Evaluated / Tested:

- Built `nixosConfigurations.nixos` against the committed lock and diffed the
  closure against the running system: only qt5ct, qt6ct and the Qt 5.15 stack
  removed (−107 MiB), qtengine added (198 KiB). Generated
  `environment.d`, `hm-session-vars.sh` and `user-config.lua` all carry
  `qtengine`; `NIX_XDG_DESKTOP_PORTAL_DIR` is gone from `environment.d`
  (finding H1).
- The generated activation block, run under `set -euo pipefail` against nine
  scenarios (fresh, idempotent re-run, DMS-written keys, user-edited style,
  unknown keys, malformed JSON, wrong structure, empty file, dry run): all
  correct, no temp files left.

**Not yet verified (requires switch + re-login, which needs approval)**: the
live session environment, real apps, DMS's own icons under qtengine, and
live repaint on a wallpaper change. Checklist in §8.

## 7. Known limits

- **Qt5 apps** (none installed) would get no platform theme: nixpkgs builds
  qtengine with `BUILD_QT5=OFF`. If one is added, build qtengine with Qt5
  support or add a Qt5 theme for that app.
- **`bedrock-on-linux`** uses Qt 6.12 from its own nixpkgs; the qtengine
  plugin is built against 6.11.3. Mixing minor versions across a private-API
  plugin is a pre-existing risk (identical with qt6ct before) — check this app
  first if anything Qt misbehaves.
- **DMS's qtengine template is currently disabled** in DMS's own settings
  (`matugenTemplateQtengine: false` in `~/.config/dms/settings.json`, set
  while qtengine was "Not detected"). Until it is enabled, DMS won't update
  `theme.iconTheme` when the icon theme or accent changes; the seeded value
  keeps working (the old `Tela-dms-*` overlays remain on disk and inherit
  `Tela`). Colors are unaffected: DMS's `kcolorscheme` template rewrites
  the scheme file qtengine watches.
- DMS's `qt.sh` will report "Neither qt5ct nor qt6ct found" when its
  "apply Qt colors" button runs; with qtengine active it also runs
  `dms matugen qtengine`, and its toast reports success if that succeeds.
  Stale `~/.config/qt5ct`/`qt6ct` files remain (DMS's icon-theme updater
  rewrites their `icon_theme` regardless); they are inert.

## 8. Post-switch verification checklist

```sh
systemctl --user show-environment | grep -E '^QT_QPA|^NIX_XDG_DESKTOP_PORTAL_DIR|^NIXOS_OZONE'
#   expect QT_QPA_PLATFORMTHEME=qtengine, NIXOS_OZONE_WL=1, the /run/current-system portal dir
tr '\0' '\n' < /proc/$(systemctl --user show -p MainPID --value dms.service)/environ | grep QT_QPA
cat ~/.config/qtengine/config.json
dms doctor | grep -iE 'qt|warn'
# DMS: Settings > Appearance > App theming > Matugen templates > enable "qtengine" (should now read as detected)
# Open a Qt app (PrismLauncher, Krita): dark DMS palette, Breeze, Tela icons.
# Change the wallpaper with that app open: it should repaint without a restart.
```
