# Engineering report — 2026-12-12

Whole-repository engineering pass: audit of every file and import, root-cause
fixes, documentation rebuild. This is a delta against the
[2026-12-09 audit](2026-12-09-comprehensive-audit.md). Companion documents:

- [Findings register](2026-12-12-findings-register.md): every finding with
  evidence, impact, resolution and verification level.
- [Qt theming investigation](2026-12-12-qt-theming-investigation.md).
- Evergreen: [`../architecture.md`](../architecture.md),
  [`../maintenance.md`](../maintenance.md), and the [README](../../README.md).

**Nothing was activated, committed or rebooted.** All changes are in the
working tree, built and validated, and wait for approval.

## 1. Conclusions

1. **A passwordless root path existed (S3, High) and is closed.** The
   NOPASSWD rules mounting the CachyOS root didn't set `nosuid`, and this
   system's FHS loader (nix-ld 2.0.6) trusts `$NIX_LD` even for setuid
   programs. Together, any process running as `mc` could become root without
   a password. Fixed with `nosuid,nodev` on all four mount rules. A sibling
   problem (S4): the bare `efibootmgr` rule allowed *any* arguments, verified
   at runtime. Fixed with `""`.
2. **Qt theming never worked (Q1, High) and is fixed.** All Qt apps used Qt's
   stock light palette. DMS's colors are a KDE color scheme that plain qt6ct
   can't read, and the NUR overlay meant to fix that targeted the wrong
   attribute. Replaced by **qtengine** from nixpkgs. Offscreen render tests
   show the DMS palette, Breeze, Tela icons and matching fonts. The NUR input
   and the whole Qt 5 stack (−107 MiB) are gone.
3. **One environment-variable source per variable.** Qt's platform theme was
   set by four mechanisms with three values (Q3), and `NIXOS_OZONE_WL` by
   three (H2). Both are now declared once, in environment.d. Home Manager's
   Hyprland module was silently overriding the portal directory with one
   lacking the GTK backend (H1); it is removed.
4. **The greeter sync is sandboxed and no longer a copy (S2).** It reuses
   the upstream script verbatim. Root writes are confined to the greeter
   cache, `/home` is read-only, and the Secure Boot keys are hidden.
5. **One risk is accepted by the owner (S5):** the migration puts the Secure
   Boot private keys on the unencrypted CachyOS disk while the NixOS disk
   auto-unlocks through the TPM2. You decided to accept this (no one else has
   physical access); nothing is to change. The TPM2 PCR binding remains
   unread (needs root; T1 in the register).
6. **Architecture needed no restructuring.** The module split (system /
   session / theming / shell / app) is already by concern, and ownership
   boundaries were the real problem, not file layout. Nothing was moved.

## 2. Scope and method

- Every tracked file was read and every import followed (flake → 
  `configuration.nix` → `hardware-configuration.nix`, Helium module; Home
  Manager → `home.nix` → five modules → `extras/`). Upstream sources were read
  where behavior mattered: dux-shell (DMS), dux-greeter, Home Manager's `qt`,
  `hyprland` and `xdg.portal` modules, qtengine, nix-ld, sudo.
- Claims were checked against the running system (generation 410), not
  earlier documents. Three earlier "confirmed" conclusions were false
  (Dec 1 F6 "harmless"; the NUR overlay "in effect"; the `efibootmgr` rule
  "exact").
- Verification levels, as used throughout: **Verified** (measured on this
  machine), **Evaluated** (Nix evaluation/build output inspected), **Tested at
  runtime**, **Inspected, not tested**, **Unable to verify**, and
  **Pending** for items needing a switch.
- Constraints honored: no `switch`/`boot`/`test`, no reboot, no bootloader,
  Secure Boot, TPM or disk change, no commit. No credentials or key material
  were read or reproduced. The only privileged commands run were
  `sudo -n -l` (policy listing) and `sudo -n efibootmgr -V` (a version
  print); `sudo -n bootctl --version` was refused by sudo, as expected.

## 3. Results by area

| Area | Result |
|---|---|
| Flake (§3) | Inputs pinned and following `nixpkgs` except `bedrock-on-linux` (deliberate). `nur` removed (dead). No input updated by this pass; your uncommitted lock update is preserved node-for-node. |
| Architecture (§2, §12) | No restructuring needed; [`architecture.md`](../architecture.md) maps modules, boot/session chains, environment, ownership, units and privileges. |
| Hyprland (§4) | Config chain correct and seeded-once by design. HM module removed (H1); env vars unified (Q3, H2). No sleeps anywhere. `dms setup` hazard documented (H3). |
| DMS (§5) | Runs as `dms.service`. The eight DMS source files this setup depends on are byte-identical between the running and the pending dux-shell; maintenance §6 lists what to re-check after a bump. |
| Qt (§6) | Root-caused and fixed (Q1, Q2, Q4); report written. |
| GTK, icons, cursors, fonts (§7) | Visual identity kept (adw-gtk3-dark, Tela-dms, Bibata 24, DMS colors). Fonts declared once for GTK and Qt (Q4). |
| systemd (§8) | User and system units healthy (0 failed). Greeter sync hardened (S2). |
| Security (§9) | S3 and S4 fixed; S5 accepted risk; S2 hardened; everything else re-verified (S1r). |
| Applications (§10) | Package set unchanged. Discord comment corrected (D2). |
| Scripts (§11) | `hypr-ws-switch.sh` shellcheck-clean; all 11 Lua files parse; `sync-colors.py` parses. |
| Documentation (§13) | README rewritten; architecture and maintenance guides added; false claims corrected (D1, D3). |
| Durability (§14) | qtengine comes from nixpkgs/Hydra, replacing a NUR fork rebuilt locally. Greeter sync reuses upstream code. Font and theme values have one declaration site. |
| Performance (§15) | Closure −107 MiB (Qt 5) plus duplicate profile entries removed. Greeter sync measured at ~100 runs/h × ~110 KB, negligible. Nothing on the boot path changed. |

## 4. Change report

Every file touched by this pass. Nothing was deleted, moved or renamed.

### Modified

| File | Change | Why |
|---|---|---|
| `flake.nix` | Removed the `nur` input and its comment; dropped `nur` from `outputs` arguments and `specialArgs` | Q2: dead overlay |
| `flake.lock` | `nix flake lock` after the input removal: nodes `nur` and `flake-parts` (NUR's only dependency) and the root's `nur` reference removed | Q2. Every other node is byte-identical to your uncommitted lock (backup kept outside the repo during the pass and compared) |
| `configuration.nix` | Removed the `nur` argument and the qt6ct overlay | Q2 |
| | sudo: `efibootmgr` → `efibootmgr ""` | S4 |
| | sudo: four mount rules → `-o ro\,nosuid\,nodev` / `-o rw\,nosuid\,nodev` | S3 |
| | `programs.dms-greeter.configHome = config.users.users.mc.home` | no hardcoded path |
| | `dms-greeter-sync.service`: `script = config.systemd.services.greetd.preStart` + sandbox; `.path`: `PathChanged` derived from `programs.dms-greeter.configFiles` | S2 |
| `home.nix` | Discord comment | D2 |
| `modules/theming.nix` | `qt.platformTheme` → qtengine; removed `home.sessionVariables` (`QT_QPA_PLATFORMTHEME` mkForce, `_QT6`, `NIXOS_OZONE_WL`) and `fixQtStyle`; added `home.activation.qtengineConfig`, a `fonts` binding and the dconf font keys | Q1, Q3, Q4, H2 |
| `modules/hyprland.nix` | Removed `wayland.windowManager.hyprland`; added an explicit `hypr/.luarc.json`; `systemd.user.sessionVariables.NIXOS_OZONE_WL`; `@qtPlatformTheme@` substitution; `osConfig` argument | H1, H2, Q3 |
| `modules/spotify-theme.nix` | "Three things" → "Four things" | D3 |
| `extras/hyprland/dms/user-config.lua` | Replaced the qt5ct/qt6ct/`NIXOS_OZONE_WL` `hl.env` lines and the `set-environment` hook with two `hl.env` lines using `@qtPlatformTheme@` | Q3, H2 |
| `README.md` | Rewritten | D1, §13 |

### Created

`docs/architecture.md`, `docs/maintenance.md`, and the three
`docs/audits/2026-12-12-*.md` documents.

### Side effects outside the repo (all reverted)

- A `py_compile` check created `extras/spicetify/__pycache__/`. Deleted (and
  `__pycache__/` is gitignored).
- A `builtins.getFlake "path:…"` evaluation copied the working directory,
  including `.git` and `.claude/settings.local.json`, into the Nix store.
  It was scanned (no secrets; one permission-rule string contained
  "passwd") and deleted from the store.
- The greeter sandbox probe created two empty files in `~`; both deleted.
  A failed transient test unit was cleared with `reset-failed`.
- Build products for comparison (NUR qt6ct-kde, nix-ld source, and so on)
  are unrooted store paths; the next garbage collection removes them. The
  deployable system is rooted by an out-link in the session scratch
  directory until that is cleaned up.

## 5. Validation

| Check | Result | Level |
|---|---|---|
| `nix flake check --no-build` | all checks passed, no warnings | Evaluated |
| Baseline: committed HEAD evaluates to the running system | identical to generation 410 (`8xbndp2…`) | Evaluated |
| Build, changes on the committed lock | `ddh40hx6…`; closure diff vs running = only this pass's changes | Evaluated |
| Build, deployable (your lock + changes) | `8qdsslks29ix3bgdib21c93lgknjbkxd-nixos-system-nixos-26.05.20261211.d80303f`, exit 0 | Evaluated |
| Generated `sudoers` | `visudo -c`: parsed OK; changed rules exactly as intended | Evaluated |
| Generated environment.d / hm-session-vars / user-config.lua | `qtengine` everywhere; `NIXOS_OZONE_WL=1`; no portal override | Evaluated |
| Generated `.luarc.json` | byte-identical to the live file | Evaluated |
| Greeter units | script identical to `greetd.preStart`; `systemd-analyze verify` clean | Evaluated |
| Qt rendering (before/after) | DMS palette, Breeze, Tela icons, Noto Sans/Hack, double-click | Tested at runtime (offscreen) |
| qtengine activation merge, final build | 9/9 scenarios (fresh, idempotent, DMS keys, style enforced, unknown keys, malformed, wrong shape, empty, dry run); no temp leftovers | Tested at runtime |
| Greeter sync under the sandbox | identical cache; only the cache writable | Tested at runtime (user-level) |
| `efibootmgr` rule scope (before the fix) | `sudo -n efibootmgr -V` ran without a password | Tested at runtime |
| nix-ld setuid handling | no secure-exec check in 2.0.6 source | Inspected |
| shellcheck / `luac -p` (11 files) / Python parse | clean | Verified |
| Secret pattern scan; tracked file modes | none; all 644/755 | Verified |
| TPM2 PCR binding of the LUKS token | needs root | Unable to verify |

Closure diff, running system → deployable (your lock bump and this pass
combined): qt5ct, qt6ct and Qt 5.15 (`qtbase`, `qtdeclarative`,
`qtquickcontrols`, `qtsvg`, `qttools`, `qttranslations`, `qtwayland`) removed
(about −107 MiB). qtengine 0.2.1 added (198 KiB). Duplicate fish-completion
entries for hyprland, xdg-desktop-portal(-hyprland) and xwayland removed.
From the lock update: dms-shell 2026-12-11 → 2026-12-12, dux-qt-base 0.4.79 →
0.4.80, vscode 1.149.0 → 1.150.0, nss 3.133 → 3.135, apache-httpd 2.4.71 →
2.4.72.

## 6. Readiness assessment

**Ready to switch**, with your approval.

What a switch does:

- installs qtengine and removes qt5ct, qt6ct and Qt 5;
- writes `~/.config/qtengine/config.json`;
- rewrites environment.d;
- updates sudoers;
- restarts `dms-greeter-sync.path`.

The *running* session keeps its old environment, so **reboot** (or at least
log out and back in) afterwards. A reboot also boots kernel 7.3.8, which
generation 410 already carries (7.3.7 is running).

After the switch and reboot, run the checklist in the
[Qt report §8](2026-12-12-qt-theming-investigation.md#8-post-switch-verification-checklist),
plus:

```sh
sudo -n /run/current-system/sw/bin/efibootmgr -V   # expect: "a password is required"
sudo -n -l | grep -o nosuid | wc -l               # expect: 4
sudo systemctl start dms-greeter-sync.service && systemctl status dms-greeter-sync.service
```

Then, in DMS, enable *Settings → Appearance → App theming → Matugen templates → qtengine* (Q5).

**Rollback**: `sudo nixos-rebuild switch --rollback`, or pick generation 410
in the boot menu (hold Space at power-on).

**Residual risks**:

- qtengine is young (0.2.1). If it misbehaves, the alternative already
  measured is the qt6ct-kde fork (Qt report §4, option A).
- `bedrock-on-linux` runs Qt 6.12 against a 6.11 plugin (unchanged).
- The greeter sync's root-run path is tested only as a user-level unit
  until the switch.
- S5 is an accepted risk (owner decision); T1's PCR binding is unread.

**Not changed, deliberately**: `nixpkgs` registry reference (O5), nixfmt
(O11), the seeded `hyprland.lua`'s dead inline settings (O3), the XDG menu
(O1), the cursor-variable gap (O2), `/dev/sdX` names in sudo rules (O14), the
Secure Boot/TPM design (S5), and the `final-*` audit file names (the README
explains the order).

## 7. Close-out (post-activation, 2026-12-12)

Switched and rebooted into generation 411
(`8qdsslks…-nixos-system-nixos-26.05.20261211.d80303f`, kernel 7.3.8). The
working tree evaluates to exactly that system. Every item marked "pending"
was then checked on the live system. All passed; the table is in the
[findings register](2026-12-12-findings-register.md#post-activation-verification-2026-12-12-generation-411).

- **Passed**: nosuid/nodev mounts, sudo scope, Qt across all launch contexts,
  portals, Ozone, the greeter sync as root, 0 failed units, Secure Boot
  enabled.
- **Not verifiable without root**: the TPM2 token's PCR binding (T1), and
  the ownership of the files inside the greeter cache.
- **Accepted by the owner**: S5 (keys on the unencrypted CachyOS disk), O14
  (`/dev/sdX` names), and the Spotify CDP port.
- **Not changed, by instruction**: TPM2, LUKS, Secure Boot key storage and
  encryption.
- **Repository**: only this pass's changes are present. `flake.lock` differs
  from the owner's own update only by the NUR removal. No temp files remain.
  Nothing has been committed.
