# Findings register — 2026-12-12

Every finding of the 2026-12-12 pass, most severe first. Delta against
[`2026-12-09-comprehensive-audit.md`](2026-12-09-comprehensive-audit.md):
findings that pass already closed are not repeated unless re-verified here.
Whole pass: [`2026-12-12-engineering-report.md`](2026-12-12-engineering-report.md).

Severity: **Critical** (remote compromise, data loss, unbootable system),
**High** (core function broken, or the local password boundary bypassable),
**Medium** (latent failure, security weakness or maintainability hazard with
a concrete trigger), **Low** (minor defect or misleading documentation),
**Info** (observation; no action, or accepted as-is).

Verification: **V** verified on this machine · **E** Nix evaluation/build
inspected · **R** tested at runtime · **I** inspected, not tested ·
**U** unable to verify · **P** pending (needs switch and re-login, which
need approval).

## Summary

| ID | Sev. | Title | Status |
|---|---|---|---|
| S3 | High | Passwordless root: NOPASSWD CachyOS mounts honor setuid, and nix-ld trusts `$NIX_LD` | Fixed; verified live 2026-12-12 (R) |
| Q1 | High | Qt apps render Qt's stock light palette, not DMS colors | Fixed; confirmed live (R) |
| S4 | Medium | Bare `efibootmgr` NOPASSWD rule accepts any arguments | Fixed; verified live (R) |
| S5 | Medium | Secure Boot private keys are copied to an unencrypted disk; TPM2 unlock binding unknown | **Accepted risk** (owner decision 2026-12-12); PCR binding U |
| Q2 | Medium | NUR qt6ct-kde overlay was dead code; a whole flake input for nothing | Fixed (V, E) |
| Q3 | Medium | `QT_QPA_PLATFORMTHEME` set by four mechanisms with three values | Fixed; verified live (R) |
| H1 | Medium | Home Manager's Hyprland module overrode the portal directory (no GTK backend) | Fixed; verified live (R) |
| S2 | Medium | Greeter sync: unsandboxed root job over user-controlled paths, duplicated upstream code | Fixed; root runs verified live (R) |
| Q4 | Low | Qt and GTK fonts incoherent; Qt "fixed" font was proportional | Fixed (R, E) |
| H2 | Low | `NIXOS_OZONE_WL` delivered three ways, one of them timing-dependent | Fixed; verified live (R) |
| H3 | Low | `dms setup` would silently stop `user-config.lua` from loading | Documented |
| D1 | Low | README and comments asserted things that are false | Fixed (V, I) |
| D2 | Low | `home.nix` Discord comment contradicted confirmed behavior | Fixed |
| Q5 | Low | DMS's own qtengine template toggle is off | Resolved (toggle on, V) |
| O1 | Low | `XDG_MENU_PREFIX=hyprland-` with no menu file (`dms doctor` warning) | Accepted, documented |
| D3 | Info | Spotify module header miscounted its own points | Fixed |
| S1r | Info | Other security re-checks | No change needed (V) |
| O2–O15 | Info | Observations | No change (see below) |

## Post-activation verification (2026-12-12, generation 411)

Run after the switch and reboot. The running and booted system is
`8qdsslks…-nixos-system-nixos-26.05.20261211.d80303f`, which is exactly what
the working tree evaluates to. Kernel 7.3.8. All checks were read-only except
one read-only mount of the CachyOS root, which was unmounted right away.
These results supersede the "P" markers below.

| Finding | Live check | Result |
|---|---|---|
| S3 | `sudo -n mount -o ro,nosuid,nodev /dev/sda2 /mnt/cachyos-root` → `findmnt` | `ro,nosuid,nodev,relatime`; unmounted afterwards |
| S3 | old form `sudo -n mount -o ro /dev/sda2 …` | "a password is required"; nothing mounted |
| S3 | setuid-root binaries on the CachyOS root | 16 in `/usr/bin`, interpreter `/lib64/ld-linux-x86-64.so.2`, which confirms the path was real |
| S4 | `sudo -n efibootmgr -V` / bare `efibootmgr` / `efibootmgr -v` | password required / allowed / allowed |
| S1r | live NOPASSWD list | 27 exact rules, 0 containing `*`; no option-less mount rules |
| Q1, Q3 | systemd user manager, `dms.service`, Hyprland children (polkit agent, Xwayland, Ghostty) | `QT_QPA_PLATFORMTHEME=qtengine` everywhere; DMS's Qt process maps qtengine and not qt6ct |
| Q5 | `~/.config/dms/settings.json` | `matugenTemplateQtengine: true`; config holds DMS's and Nix's keys |
| H1 | manager and `xdg-desktop-portal` env; portal interfaces | `/run/current-system/...` portal dir; FileChooser, Settings (color-scheme = dark), Screenshot, ScreenCast, OpenURI answer; 3 portal units active |
| H2 | `NIXOS_OZONE_WL` | in manager, DMS and Hyprland children; Helium and Ghostty are native Wayland (`xwayland=False`) |
| S2 | `dms-greeter-sync` | ~59 root runs this boot, all `Result=success`, 0 errors; sandbox properties live; exposure 8.3. The runs came in a burst during login (DMS writing its startup state), then stopped |
| — | failed units | 0 system, 0 user |
| — | Secure Boot | `sbctl status`: enabled, setup mode disabled |

Not verifiable without root (no password used):

- the ownership of the files *inside* `/var/lib/dms-greeter` (mode 0750,
  greeter-owned);
- the LUKS2 TPM2 token's PCR binding (T1).

### T1 — TPM2/LUKS configuration as found (Info, no change by owner decision)

- `configuration.nix`: systemd initrd, `crypttab` option `tpm2-device=auto`
  on `luks-bf6cf5c5-…`. No PCR list is declared in Nix; the binding lives in
  the LUKS2 token and was set at enrollment.
- Boot log: the volume unlocked in the initrd without a passphrase. The TPM is
  2.0 (`systemd-analyze has-tpm2`: firmware, driver, system, subsystem and
  libraries all supported).
- The PCR binding could not be read: the header needs root (device
  `root:disk 0660`). To record it, run as yourself:
  `sudo cryptsetup luksDump /dev/disk/by-uuid/bf6cf5c5-2572-48ec-ac11-70b12ae93142`
  and look at the `systemd-tpm2` token's `tpm2-pcrs`. This is read-only.
- Owner decision: no changes to TPM2 enrollment, PCRs or LUKS.

## S3 — Passwordless root via the CachyOS mount rules (High)

- **Evidence**:
  - `configuration.nix` grants `mc` NOPASSWD
    `mount -o ro /dev/sda2 /mnt/cachyos-root` (and `-o rw`). Neither
    sets `nosuid`, and `/etc/fstab` has no entry that would add it (V).
  - `/dev/sda2` is a plain ext4 filesystem (no encryption), 231 GB, the
    CachyOS root (V: `lsblk`). An Arch-based root normally contains
    setuid-root binaries (`su`, `passwd`, `mount`, …) whose ELF interpreter
    is `/lib64/ld-linux-x86-64.so.2`. This was inferred, not checked: the
    disk was not mounted.
  - On this system that path is nix-ld 2.0.6 (`programs.nix-ld.enable`,
    V: `readlink`). nix-ld reads `NIX_LD` / `NIX_LD_x86_64_linux` from the
    environment and loads that file as the real loader. It never checks
    `AT_SECURE`, so it doesn't distinguish setuid execution (I: `src/main.rs`,
    `src/auxv.rs` — no secure-exec handling anywhere in `src/`). glibc's own
    loader ignores such variables for setuid programs; nix-ld doesn't.
- **Impact**: any process running as `mc` could run `sudo mount -o ro
  /dev/sda2 /mnt/cachyos-root` (no password), then
  `NIX_LD=<its own file> /mnt/cachyos-root/usr/bin/<setuid binary>`. The
  kernel honors the setuid bit and starts nix-ld with root's privileges, and
  nix-ld runs that file. The result is a root shell without a password, the
  same impact class as the Dec 9 audit's S1 (`find` wildcard). The
  exploit was **not** executed.
- **Resolution**: all four mount rules now read `-o ro,nosuid,nodev` /
  `-o rw,nosuid,nodev`, escaped as `\,` in sudoers. With `nosuid` the kernel
  ignores setuid bits and file capabilities on that mount. The old
  option-less commands still work, with a password.
- **Verification**: E (build's `visudo` check: "parsed OK"; generated rules
  inspected). After switch: `sudo -n -l` lists the new strings. An
  offline test of rule matching in a user namespace didn't work (sudo
  insists on switching to uid 1), so matching rests on sudoers(5) (I).
- **Scope check** (V): the other paths through nix-ld were checked. All 18
  NixOS setuid wrappers are static (no interpreter), and the only
  filesystems mounted with setuid allowed are NixOS's own (`/`, `/nix`,
  `/home`, `/boot`). udisks mounts removable media with `nosuid` by default.

## Q1 — Qt apps render Qt's stock light palette (High)

- **Evidence**: `qtdiag` and an offscreen PySide6 render with the deployed
  setup give `Window #efefef`, `Text #000000`, `Highlight #308cc6`, Qt's
  built-in palette. `DankMatugen.colors` says `#100d11` / `#f6eff5` /
  `#d7b2fa`. Full trace: [Qt investigation](2026-12-12-qt-theming-investigation.md).
- **Location**: `modules/theming.nix` (`qt.platformTheme.name = "qtct"`).
- **Root cause**: DMS points qt5ct/qt6ct at a KDE-format color scheme. Plain
  upstream qt6ct can't read it and silently falls back.
- **Impact**: all 11 Qt GUI apps (and Qt dialogs DMS opens) render light
  Breeze with a blue accent inside a dark, wallpaper-matched desktop. The
  Qt half of the theming pipeline never worked, probably since the
  Nov 22 migration (every DMS build since then writes the same config).
- **Resolution**: qtengine (nixpkgs) is the platform theme. Activation merges
  the Nix-owned style/font/behavior keys into its config, which DMS also
  writes, and seeds the DMS-owned keys if they are missing.
- **Verification**: R (both candidate fixes produce the exact DMS palette;
  the rendered sample shows Breeze, the DMS palette and Tela icons), E
  (closure diff, generated files, activation block tested in 9 scenarios).
  Live apps: P.

## S4 — Bare `efibootmgr` NOPASSWD rule (Medium)

- **Evidence**: the rule `/run/current-system/sw/bin/efibootmgr` has no
  arguments. sudoers(5) on this system: "If no command line arguments are
  specified, the user may run the command with any arguments they choose."
  R: `sudo -n efibootmgr -V` ran as root without a password. As a control,
  `sudo -n bootctl --version` asked for one (its rule is the exact
  `bootctl status`). Earlier audits recorded this rule as exact.
- **Impact**: code running as `mc` could create, delete and reorder UEFI
  boot entries, set BootNext, or write a disk signature (`-w`), all without a
  password. That covers making the machine boot nothing, or boot another
  signed binary with chosen load options. The comment above the rules
  says "pinned to exact … efibootmgr invocations".
- **Resolution**: `efibootmgr ""` (sudoers: no arguments allowed);
  `efibootmgr -v` stays. Setting BootNext remains the polkit rule's job
  (the DMS reboot-target widget uses `pkexec`).
- **Verification**: R (before), E (generated rule `efibootmgr ""`; `visudo`
  OK). After switch, P: `sudo -n /run/current-system/sw/bin/efibootmgr -V`
  must answer "a password is required" while plain `sudo -n efibootmgr`
  still lists.

## S5 — Secure Boot private keys copied to an unencrypted disk; TPM2 binding unknown (Medium, accepted risk)

**Decision (owner, 2026-12-12)**: risk accepted — nobody else has physical
access to the drives. No encryption, TPM PIN, key migration or re-enrollment
is to be made for this. The existing restrictive permissions stay (verified
live: on the CachyOS root, key directories `root:root 0755`, private keys
`root:root 0400`, certificates `0444`). The analysis below is kept for the
record; the options are not planned work.

- **Evidence**:
  - Six NOPASSWD `install` rules copy `db.key`, `KEK.key` and `PK.key`
    (plus certificates) to `/mnt/cachyos-root/var/lib/sbctl/keys/`, which
    is the CachyOS root, unencrypted ext4 (V). That is the "shared Secure
    Boot" migration's design.
  - The NixOS root unlocks without a passphrase through the TPM2
    (`tpm2-device=auto`, V).
  - This systemd's `systemd-cryptenroll` binds to **no PCRs** unless
    `--tpm2-pcrs` was given at enrollment (V: man page).
  - The binding actually stored in this disk's token was not read, because
    that needs root (U).
- **Impact**: with brief physical access (removing the SATA disk, or turning
  Secure Boot off in firmware setup if it has no password), someone can read
  the private keys off sda, then sign and boot their own binary with Secure
  Boot on. If the token is bound to PCR 7 only (the usual choice), that boot
  measures the same PCR 7 (same keys, same signing authority), and the TPM
  releases the NixOS disk key. If it is bound to no PCRs, anything that boots
  releases it, keys or not. In both cases the disk encryption protects a
  stolen *disk*, not a stolen or briefly borrowed *machine*. Whether that
  matters is a threat-model call, so nothing was changed.
- **Read-only check** (needs your password):
  `sudo cryptsetup luksDump /dev/disk/by-uuid/bf6cf5c5-2572-48ec-ac11-70b12ae93142`
  → the `systemd-tpm2` token's `tpm2-pcrs` line.
- **Options**:
  - (a) Re-enroll the TPM2 slot with a PIN
    (`systemd-cryptenroll --tpm2-with-pin=yes`, plus the PCRs you want).
    This closes both paths, at the cost of typing a short PIN at boot.
  - (b) Keep the private keys only on encrypted storage, either by
    encrypting the CachyOS root or by signing CachyOS's kernels from NixOS.
  - (c) Accept the risk for a home desktop.
  - Re-enrolling or wiping key slots is a disk-encryption change: do it
    deliberately, with a recovery passphrase verified first.

## Q2 — Dead NUR overlay (Medium)

- **Evidence**: the overlay replaced `kdePackages.qt6ct` (`da77q8…`). Home
  Manager's `qtct` installs `qt6Packages.qt6ct` (`y6ragdx…`). The running
  closure held only `y6ragdx`, and `da77q8` didn't exist until this pass
  built it. The overlay's deprecated `prev.system` never warned because
  nothing forced it.
- **Location**: `flake.nix` (`nur` input), `configuration.nix` (overlay).
- **Impact**: the fix the comments and README described as in place wasn't.
  A whole flake input (plus `flake-parts`) was evaluated and updated for no
  effect.
- **Resolution**: input, `specialArgs`, overlay and comments removed.
  `flake.lock` was re-locked: only the `nur` and `flake-parts` nodes went
  away, and every other node, including the uncommitted bumps, is
  byte-identical.
- **Verification**: V, E.

## Q3 — Qt platform theme set four ways (Medium)

- **Evidence** (V):
  - The systemd manager had `qt5ct` from environment.d and `_QT6=qt6ct` from
    the hook.
  - Hyprland's children had `qt5ct`/`qt6ct` from `hl.env`.
  - Terminal shells had `qt6ct` from `hm-session-vars` (`mkForce`).
  - The hook's `QT_QPA_PLATFORMTHEME=qt6ct` did not stick in the manager,
    and nothing in Qt or nixpkgs reads `QT_QPA_PLATFORMTHEME_QT6`.
- **Impact**: harmless *for plugin selection* (both the qt5ct and qt6ct
  values load the same plugin). That is why the Dec 1 audit (F6) called it
  harmless, but that check stopped at environment variables and never looked
  at the rendered palette (Q1). Either way it was unmaintainable: four places
  to change one value.
- **Resolution**: one declaration (Home Manager's `qt` module) feeds login
  shells and environment.d. Hyprland's children get the same value,
  substituted from that option into `user-config.lua`. That override is
  still needed because the seeded `hyprland.lua` `DMS_STARTUP` block sets
  `gtk3`. Removed: the `mkForce`, the `_QT6` session variable, the
  `set-environment` hook and the `fixQtStyle` sed patch.
- **Verification**: E (generated `environment.d`, `hm-session-vars.sh` and
  `user-config.lua` all say `qtengine`); live: R (see post-activation section).

## H1 — Home Manager Hyprland module overrode the portal directory (Medium)

- **Evidence** (V):
  - `~/.config/environment.d/10-home-manager.conf` set
    `NIX_XDG_DESKTOP_PORTAL_DIR=/etc/profiles/per-user/mc/share/xdg-desktop-portal/portals`,
    which holds only `hyprland.portal`.
  - The system value (PAM env and `/etc/set-environment`) points at
    `/run/current-system/sw/…/portals` (`gtk.portal` + `hyprland.portal`).
  - The running `xdg-desktop-portal` had the system value only because
    UWSM's preloader re-exported it at login
    ("`NIX_XDG_DESKTOP_PORTAL_DIR (updating)`").
- **Location**: `modules/hyprland.nix`. `wayland.windowManager.hyprland.enable
  = true` turns on Home Manager's `xdg.portal` whenever `portalPackage` is
  non-null, which is the default.
- **Impact**: latent. If the portal ever starts before UWSM's export (a
  D-Bus activation race), or the session starts without UWSM, the GTK
  portals vanish: the file chooser, and the Settings portal that gives
  libadwaita/Electron apps dark mode. The module also put duplicate copies
  of Hyprland, its portal, xdg-desktop-portal and Xwayland in the user
  profile.
- **Resolution**: module removed. It generated no config (`hyprland.lua` is
  seeded and `systemd.enable` was already off). Its one useful output, the
  LuaLS `.luarc.json` with Hyprland's API stubs, is now written explicitly
  from `osConfig.programs.hyprland.package` (byte-identical to before).
- **Verification**: E (new `environment.d` has no portal override; the
  closure diff shows only the duplicate profile entries gone). Live P.

## S2 — Greeter sync: unsandboxed root job over user-controlled paths (Medium)

- **Evidence**:
  - `dms-greeter-sync.service` (added Dec 9, after the last audit) runs as
    root. It copies three user-owned files, plus every path *named inside*
    them (wallpapers, custom theme), into `/var/lib/dms-greeter`, then runs
    `chown greeter: *`.
  - Its `.path` unit lets `mc` trigger it at will (476 runs this boot, V).
  - No sandboxing.
  - The 60-line script was a verbatim copy of the dux-greeter module's
    `greetd.preStart` (E: byte-identical except three legacy paths), with
    `/home/mc` hardcoded.
- **Impact**:
  - (a) Arbitrary read: any root-readable file can be copied into the
    greeter cache, with its mode preserved and greeter ownership. `mc` can't
    read that directory, so this isn't directly exploitable, and the same
    primitive exists upstream in `greetd.preStart` at every boot.
  - (b) If the cache directory were ever writable by an attacker (a
    compromised greeter), root's `cp`/`>`/`chown` would follow planted
    symlinks anywhere.
  - (c) The copy would drift from upstream fixes.
- **Resolution**:
  - `script = config.systemd.services.greetd.preStart`: reuse instead of a
    copy.
  - `PathChanged` is derived from `programs.dms-greeter.configFiles`, and
    `configHome` from `users.users.mc.home`.
  - Sandbox: `ProtectSystem=strict`, `ProtectHome=read-only`,
    `ReadWritePaths=/var/lib/dms-greeter`,
    `InaccessiblePaths=-/var/lib/sbctl`, `PrivateNetwork`, `PrivateTmp`,
    `NoNewPrivileges`.
  - Residual (a) remains by upstream design, but can no longer reach the
    Secure Boot keys.
- **Verification**:
  - E: unit files; script identical to `greetd.preStart`;
    `systemd-analyze verify` clean; offline exposure score 9.4 → 8.4
    (measured before `ProtectHome` was added).
  - R: the same script under the same sandbox, run as a user-level transient
    unit, produced the identical cache (byte-identical wallpaper). Probes
    confirmed `/home`, `/etc` and everything else read-only, with only the
    cache writable. The `ProtectHome` line exists because the first probe
    showed that `ProtectSystem=strict` alone leaves `/home` writable.
  - Running as root (`chown greeter`): P.

## Q4 — Qt/GTK font incoherence (Low)

- **Evidence** (R): Qt resolved DejaVu Sans 12 for both the UI and the
  *fixed-width* font, which was therefore proportional. GTK used dconf's
  `Noto Sans 10` / `Hack 10`. Those values have KDE's double-space signature:
  the Plasma session left them behind and nothing declared them.
- **Resolution**: one `fonts` binding in `modules/theming.nix` feeds both dconf
  (GTK) and qtengine (Qt). GTK is unchanged. Qt UI text gets smaller (12 → 10
  pt) and gains a real monospace font. The one-line revert is documented.
- **Verification**: R (probe resolved Noto Sans 10 / Hack 10), E.

## H2 — `NIXOS_OZONE_WL` delivered three ways (Low)

- **Evidence**: it was set three ways:
  - `home.sessionVariables` reached shells only.
  - `hl.env` reached Hyprland's children.
  - A `systemctl --user set-environment` hook reached systemd services, but
    only those started after the hook fired; graphical-session units could
    race it.
- **Resolution**: `systemd.user.sessionVariables.NIXOS_OZONE_WL = "1"`. It
  goes into environment.d, which every graphical context inherits under UWSM.
- **Verification**: E; live: R (see post-activation section).

## H3 — `dms setup` would drop `user-config.lua` (Low, documented)

`dms setup` backs up `hyprland.lua` to `~/.config/hypr/.dms-backups/<time>/`
and writes DMS's stock template in its place. That template requires the DMS
fragments but not `dms.user-config` (I: `core/internal/config/deployer.go`,
`embedded/hyprland.lua`). The polkit agent, the Qt platform-theme override and
the workspace rules would silently stop loading. Nothing runs `dms setup` on
this system; the maintenance guide says how to restore the line. DMS's
settings pages can re-add missing *DMS* includes ("repair", which backs the
file up first), but not this one.

## D1 — Documentation asserted false things (Low)

- README, `flake.nix` and `configuration.nix` said "`kdePackages.qt6ct` is
  overlaid to NUR's patched fork" (Q2) and called F6 "confirmed harmless" (Q3).
- The README's Hyprland table said `layout`, `outputs`, `cursor`,
  `animations`, `windowrules` and `binds` are written by "Nobody, currently".
  - Live files: DMS has rewritten `layout.lua`, `outputs.lua` and
    `cursor.lua`. `animations.lua`, `windowrules.lua`, `binds.lua` and
    `hyprland.lua` are still identical to their seeds (V: byte comparison).
  - Source: DMS writes `outputs`/`layout`/`cursor`/`input`/`animations`
    from its settings pages (`Services/HyprlandService.qml`) and
    `windowrules` from its window-rule editor; `binds.lua` is written only
    by `dms setup` (I).
- "`dms/cursor.lua` is empty": it now carries DMS's
  `XCURSOR_*`/`HYPRCURSOR_*` lines.
- "`dms deploy` regenerates its DMS_STARTUP block": no `deploy` command
  exists. `dms setup` replaces the whole file (H3).
- **Resolution**: README rewritten; comments corrected.

## D2 — Discord comment (Low)

`home.nix` said stock Discord lacks portal system-audio capture for screen
share, which was its reason for not using Vesktop. Screen-share audio was
confirmed working after the switch. Comment corrected.

## Q5 — DMS's qtengine template is off (Low, open)

`~/.config/dms/settings.json` has `matugenTemplateQtengine: false` (default
`true`), set while qtengine showed "Not detected". While it is off, DMS won't
update qtengine's `iconTheme` when the icon theme or accent changes; colors
are unaffected. The activation seeds a correct value, so nothing breaks at
switch. **Action**: after switching and logging in again, enable *Settings →
Appearance → App theming → Matugen templates → qtengine* in DMS. Nix doesn't do it because `settings.json` is
DMS-owned.

## O1 — XDG menu file missing (Low, accepted)

The session sets `XDG_MENU_PREFIX=hyprland-`, but no
`hyprland-applications.menu` exists, so KDE Frameworks "Open with" dialogs
list nothing. No installed workflow uses them (the file manager is Nautilus).
If one ever does, ship a menu file at `/etc/xdg/menus/hyprland-applications.menu`.

## D3 — Spotify header (Info)

The header said "Three things learned…" and then listed four numbered points.
Fixed.

## S1r — Other security re-checks (Info, no change)

- Apart from S3/S4, every NOPASSWD rule is argument-complete and
  wildcard-free (the Dec 9 S1 fix is live, V: `sudo -n -l`).
- The polkit rule is anchored to `efibootmgr --bootnext [0-9A-Fa-f]{4}`.
- No secrets in tracked files (pattern scan). Tracked file modes are all
  644/755.
- Spotify's local CDP port: accepted risk, unchanged (README).

## Observations (Info, no change)

- **O2** `XCURSOR_THEME`/`XCURSOR_SIZE` are absent from the systemd user
  environment (Nov 25 Finding 3). Unchanged; DMS's `cursor.lua` now sets
  them for Hyprland's children.
- **O3** `hyprland.lua`'s inline gaps/rounding/`follow_mouse` are overridden
  by later DMS fragments, and its layer rules duplicate `layout.lua`'s.
  Seeded, user-owned file; harmless; left.
- **O4** DMS's default UI fonts *Google Sans Flex* and *DM Serif Display*
  aren't visible to fontconfig (`fc-match` → DejaVu Sans), yet `dms doctor`
  reports them OK. Nothing to change without a visible problem.
- **O5** `nixpkgs.url = "nixpkgs/nixos-26.05"` is an indirect (registry)
  reference; the lock pins it exactly. Changing it would re-resolve nixpkgs
  and collide with the pending lock update. Left.
- **O6** `bedrock-on-linux` deliberately doesn't follow nixpkgs, which puts a
  second nixpkgs and Qt 6.12 in the closure (Qt plugin version skew; see the
  Qt report §7).
- **O7** `hypr-ws-switch.sh` doesn't validate its argument, but it is only
  ever called with the literals 1–10 from `binds-user.lua`. shellcheck clean.
- **O8** `binds-user.lua` calls the script by absolute `/home/mc/...` path.
  DMS rewrites that seeded file, so it was left.
- **O9** Stale live leftovers, all inert:
  - `~/.config/hypr/hyprland.conf` (Hyprland's autogenerated stub, ignored
    while `hyprland.lua` exists);
  - `~/.config/hypr/dms/user-config.lua.backup` (backup from the symlink
    transition);
  - after the switch, `~/.config/qt5ct` and `~/.config/qt6ct`.
  - `~/.config/qtengine/caelestia.colors` (Nov 21, from the earlier
    Caelestia experiment; not referenced by `config.json`).

  Cleanup is optional.
- **O10** Greeter sync cost: about 110 KB per run. Steady state is about
  100 runs/hour at peak, with a burst of about 57 runs during login (DMS
  writing its startup state). Negligible; no debounce added.
- **O11** No `formatter`/`checks` outputs. The Dec 9 decision not to adopt
  nixfmt (measured) still stands.
- **O12** The repo-root `result` symlink (gitignored) points at generation 408.
- **O13** `hyprland.lua`'s `DMS_STARTUP` also sets `QT_QPA_PLATFORM`,
  `ELECTRON_OZONE_PLATFORM_HINT` and `TERMINAL` for Hyprland's children
  only. Harmless: Qt 6 picks Wayland by itself, and `NIXOS_OZONE_WL` covers
  nixpkgs' Electron wrappers everywhere.
- **O14** The sudo mount rules name `/dev/sda1`/`/dev/sda2`, which are
  enumeration-order names. If disk order ever changes, they would mount
  the wrong disk. Since S3 this is reliability only, not security (the
  options are `nosuid,nodev`). `/dev/disk/by-uuid/…` would be stable but
  changes the commands again; left.
- **O15** nix-ld's missing secure-exec handling (S3) is an upstream issue and
  worth reporting to nix-ld. After S3, nothing on this system runs a setuid
  binary through it (V).
