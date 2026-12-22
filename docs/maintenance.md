# Maintenance guide

Routine operation, safe change procedures, troubleshooting and recovery for
this configuration. Evergreen. Read [`architecture.md`](architecture.md)
first for who owns what.

## 1. Routine update

```sh
cd ~/NixDotfiles
nix flake update                         # or: nix flake update <input>
git diff flake.lock                      # which inputs moved
nix flake check --no-build               # evaluates; seconds
nixos-rebuild build --flake .#nixos      # full build, no activation; leaves ./result
nix store diff-closures /run/current-system ./result   # what actually changes
sudo nixos-rebuild switch --flake .#nixos
```

- New files must be `git add`ed before building: flakes see only tracked files.
- Update inputs deliberately, not by habit. `dux-shell` and `dux-greeter` move
  fast. After bumping them, check the integration points in §6.
- `bedrock-on-linux` has its own nixpkgs (upstream targets nixos-unstable);
  bumping it pulls a new unstable snapshot.
- After a switch, **log out and back in** if anything in
  `~/.config/environment.d/` changed (Qt platform theme, `NIXOS_OZONE_WL`, plugin
  paths). The systemd user manager reads it only at startup, and a switch does
  not restart it.

## 2. Changing things safely

| I want to… | Edit | Notes |
|---|---|---|
| add a user app | `home.nix` → `home.packages` | Qt apps need nothing extra (qtengine is global) |
| add a system package/service | `configuration.nix` | |
| change a keybind | DMS keybind editor, or `extras/hyprland/dms/binds-user.lua` (fresh installs only) | the editor rewrites the live file wholesale, keeping only `hl.bind`/`hl.unbind` lines |
| any other Hyprland setting | `extras/hyprland/dms/user-config.lua` | Nix-managed symlink, loaded last, applies on switch + `hyprctl reload` |
| gaps, borders, displays, input, animations, window rules | DMS Settings | DMS owns those fragments |
| Qt widget style or fonts (Qt + GTK) | `modules/theming.nix`: the `fonts` binding / `qtengineConfig` | merged into `~/.config/qtengine/config.json` on every switch |
| colors, icon theme, cursor, wallpaper | DMS Settings | Nix only installs the packages |
| a session-wide environment variable | `systemd.user.sessionVariables` | not `home.sessionVariables` (shells only), not `hl.env` (Hyprland's children only) |
| a passwordless sudo rule | `security.sudo.extraRules` | read §5 first |

**Re-seeding a Hyprland fragment** (to take the repo's version of a seeded
file): delete the live copy (`~/.config/hypr/dms/<file>.lua`), then switch.
The seeding script copies only files that are absent.

## 3. Qt theming

Qt 6 apps use the **qtengine** platform theme. Its config file is shared:

```sh
cat ~/.config/qtengine/config.json
#  theme.colorScheme, theme.iconTheme    DMS (seeded by Nix if missing)
#  theme.style, theme.font, theme.fontFixed, misc.singleClickActivate    Nix
```

- In DMS, *Settings → Appearance → App theming → Matugen templates → qtengine* must be **on**. That lets DMS
  update the icon theme in this file. Colors come through
  `~/.local/share/color-schemes/DankMatugen.colors`, which qtengine watches,
  so running apps repaint on a wallpaper change.
- Check what a running app actually got:
  `tr '\0' '\n' < /proc/<pid>/environ | grep QT_QPA` and
  `grep qtengine /proc/<pid>/maps`.
- An app that looks unthemed is probably Qt 5 (qtengine is Qt 6 only in
  nixpkgs) or bundles its own Qt (Flatpak, AppImage, Steam).
  `bedrock-on-linux` brings its own Qt (6.12, like the system's now). Qt
  rejects plugins built with a newer minor version than its own, so check it
  first if the system's Qt moves ahead.
- Background and evidence:
  [`audits/2026-12-12-qt-theming-investigation.md`](audits/2026-12-12-qt-theming-investigation.md).

## 4. DMS / Hyprland integration points

| Integration | Where | Health check |
|---|---|---|
| DMS shell | `dms.service` (user) | `systemctl --user status dms`, `journalctl --user -u dms -b` |
| DMS self-check | — | `dms doctor`: expect `qtengine config: Uses DMS colors`; the XDG-menu warning is known (2026-12-12 O1) |
| Hyprland config chain | `hyprland.lua` → `dms/*.lua` → `dms/user-config.lua` | `grep -c 'require("dms.user-config")' ~/.config/hypr/hyprland.lua` → 1 |
| Login screen | `dms-greeter-sync.{path,service}` → `/var/lib/dms-greeter` | `systemctl status dms-greeter-sync.service` |
| Spotify colors | `dank-spicetify-sync.{path,service}` (user) | `systemctl --user status dank-spicetify-sync.service` |
| Portals | NixOS `xdg.portal` via `programs.hyprland` | `busctl --user introspect org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \| grep -E 'FileChooser\|Settings'` → both listed |

**If `dms setup` is ever run** it replaces `hyprland.lua` with DMS's stock
template and keeps a backup in `~/.config/hypr/.dms-backups/`. The stock
template does not load `user-config.lua`, so the polkit agent, the Qt override
and the workspace rules silently stop. Fix: append
`require("dms.user-config")` as the last line of `~/.config/hypr/hyprland.lua`,
or delete the file and switch to re-seed the repo's version.

## 5. sudo and polkit rules

Rules in `security.sudo.extraRules` are exact command lines. Before adding one:

1. **No argument wildcards.** `*` matches spaces and `/`, so
   `find /dir *` permits `find /dir -exec sh \;`.
2. **No bare commands.** A command with no arguments allows *any*
   arguments. Write `cmd ""` to allow only the no-argument form.
3. **Escape** `,` `:` `=` `\` in arguments with a backslash (`\\,` inside a Nix
   string).
4. **Foreign filesystems get `nosuid,nodev`.** With nix-ld as the system's
   FHS loader, a setuid binary on a foreign root fs is a root shell.
5. Think about every flag the command accepts: `-o`/`--output`, `-exec`,
   `-w`, config-file options.

Validate: the build runs `visudo -c` on the generated file. After the switch,
run `sudo -n -l`. To test that a rule does *not* allow more than intended, use
`sudo -n <command with harmless extra args>`; it must answer "a password is
required". `sudo -l <cmd>` is no use here, because wheel permits everything
with a password.

## 6. After bumping `dux-shell`

This configuration depends on these DMS behaviors (paths relative to the
dux-shell source):

| Behavior | Source |
|---|---|
| qtengine detection and config merge | `core/internal/matugen/qtengine.go`, `quickshell/Common/SettingsData.qml` |
| Qt color script | `quickshell/scripts/qt.sh` |
| Hyprland stock template (`DMS_STARTUP`, requires) | `core/internal/config/embedded/hyprland.lua` |
| Fragment writers | `quickshell/Services/HyprlandService.qml` |
| Greeter cache layout | the `dux-greeter` module's `greetd.preStart` (reused, not copied) |

Quick check after a bump: `dms doctor`, `cat ~/.config/qtengine/config.json`,
open a Qt app, change the wallpaper.

## 7. Troubleshooting

| Symptom | Likely cause | Check / fix |
|---|---|---|
| Qt apps light/unthemed | session started before the switch | log out and back in; `systemctl --user show-environment \| grep QT_QPA` → `qtengine` |
| Qt icons not following DMS icon theme | DMS qtengine toggle off | DMS → Settings → Appearance → App theming → Matugen templates → qtengine |
| `QT_QPA_PLATFORMTHEME` wrong in a terminal | stale shell | new terminal; fish re-sources `hm-session-vars.sh` |
| File chooser missing / dark mode ignored | GTK portal backend not found | §4 Portals check; `ls /run/current-system/sw/share/xdg-desktop-portal/portals` must list `gtk.portal` (found through `XDG_DATA_DIRS` since 26.11) |
| Login screen shows old wallpaper | greeter cache | `sudo systemctl start dms-greeter-sync.service`; `journalctl -u dms-greeter-sync -b` |
| Hyprland setting in `user-config.lua` ignored | `require` line missing, or a DMS fragment loaded later wins | §4 check; `hyprctl getoption <opt>` |
| `SUPER+R` (toggle split) does nothing | DMS wrote `preserve_split = false` to `dms/layout.lua`: it hasn't restarted since the drop-in arrived, or its switch was changed or reset by a profile import | `hyprctl getoption dwindle:preserve_split` must say `true`; `systemctl --user restart dms` re-reads `~/.config/dms/config.d/10-hyprland.json` |
| DMS says its settings are read-only | the *Preserve split* switch was changed in DMS, but the repo owns it | set it in `modules/hyprland.nix`; restarting DMS clears the notice |
| Spotify doesn't recolor | Spotify not running, or CDP port closed | `systemctl --user status dank-spicetify-sync.service` |
| Activation warns about qtengine config | malformed `~/.config/qtengine/config.json` | fix or delete it; the next switch recreates it |
| TPM2 unlock fails, asks for passphrase | firmware/Secure Boot state changed the PCRs | type the passphrase; re-enroll with `systemd-cryptenroll` once the change is intended |

```sh
systemctl --failed; systemctl --user --failed
journalctl -b -p warning
systemctl --user show-environment
tr '\0' '\n' < /proc/$(systemctl --user show -p MainPID --value dms.service)/environ
```

## 8. Recovery

- **Bad generation, system still boots**:
  `sudo nixos-rebuild switch --rollback`. Home Manager runs as a NixOS module,
  so its generation rolls back with the system's; there is no `home-manager`
  CLI and no separate generation list. The active one is
  `~/.local/state/home-manager/gcroots/current-home`.
- **Bad generation, doesn't boot / no session**: hold a key (Space) at
  power-on, *before* systemd-boot starts, to show the menu
  (`boot.loader.timeout = 0` hides it), then pick an older generation. From a
  broken graphical session, Ctrl+Alt+F2 gives a text console.
- **Lost Hyprland config**: `dms setup` backups are in
  `~/.config/hypr/.dms-backups/`. Otherwise delete the live files and switch to
  re-seed from `extras/hyprland/`.
- **Greeter broken**: log in on a TTY and roll back. The greeter cache's
  *contents* can be deleted (`sudo rm -rf /var/lib/dms-greeter/*`). The next
  `dms-greeter-sync` run or greetd start refills them. The directory itself
  comes from systemd-tmpfiles (`sudo systemd-tmpfiles --create` recreates it),
  and the sync unit needs it to exist.
- **Secure Boot / TPM**: keys live in `/var/lib/sbctl`. `sbctl status` and
  `sbctl verify` are passwordless. Enrolling, rotating or resetting keys, and
  TPM re-enrollment, are deliberate operations. Keep the LUKS recovery
  passphrase working before touching any of them.

## 9. Audits

`docs/audits/` holds dated delta audits. Before starting a new pass, read the
newest one and its findings register, and re-verify claims against the
running system instead of trusting earlier documents. The 2026-12-12 pass
found three earlier "confirmed" conclusions that were false.
