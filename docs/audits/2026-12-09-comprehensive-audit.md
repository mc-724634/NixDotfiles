# 2026-12-09 comprehensive audit

Host `nixos`, user `mc`. This continues the established practice described in
`final-comprehensive-audit.md`'s own opening: a *delta* pass against the most
recent prior audit (`final-comprehensive-audit.md` / `final-setting-ledger.md`
/ `final-architecture-map.md` / `final-change-log.md`, all dated 2026-12-01),
re-verifying live state rather than trusting either the old documents or new
commits' own messages, plus genuine new-ground coverage this repo's audits
hadn't done yet (a whole-home-directory stale-file sweep, XDG portal
configuration, and — the most significant finding of this pass — a security
review of the `security.sudo.extraRules` block added since Dec 1).

Thirteen commits and one uncommitted file (`modules/spotify-theme.nix`) have
landed since the Dec 1 audit. Evidence labels match prior audits: **RUNTIME**
(checked live, this pass or a forked sub-investigation of this same pass),
**BUILD** (a real `nixos-rebuild build`, not just eval), **SOURCE** (module or
upstream source read directly), **DOC** (upstream documentation, cited), or
**UNRESOLVED**.

This pass used three parallel background sub-investigations (filesystem
stale-file sweep; theming runtime re-verification; systemd/portal/env-var/
hardware re-verification) alongside direct git forensics and a hands-on
security review performed by the main audit session itself. Findings below
are organized by topic, not by which sub-investigation found them.

---

## A. Git delta since `final-comprehensive-audit.md` (commit `5cbd995`, 2026-12-01)

| Commit(s) | What | Verdict |
|---|---|---|
| `01874e8` → `7c4abb7` | `eden` (emulator) pulled from a freshly-added `nixpkgs-unstable` input to fix a JIT segfault on boot, then fully removed 28 minutes later the same session | Clean add-then-revert. Repo-wide grep for `eden` (`.nix`/`.lua`/`.md`/`.lock`): zero hits. No residue. |
| `34d28f2` | AMD IOMMU passthrough: `boot.kernelParams` gains `amd_iommu=on iommu=pt` | Sound choice (`iommu=pt` avoids DMA-remap overhead for devices *not* being passed through, while still enabling IOMMU grouping for future VFIO work) — consistent with the already-enabled `virtualisation.libvirtd`. **RUNTIME-confirmed active**: `/sys/kernel/iommu_groups/` has 16 group directories (only populated on successful IOMMU init); `/proc/cmdline` shows both params. |
| `548aeb9` → `2bbf8bb` | Secure Boot/CachyOS-signing sudoers: scoped NOPASSWD rules added, then tightened (dropped arbitrary `-o`/`--output` `sbctl` rules) | The tightening pass's own reasoning was correct but incomplete — see **Finding S1** below, the most important finding of this audit. |
| `52a9af6` | `gnome-boxes` added; `bottles` swapped for a `pkgsUnstable.bottles.override {...}` (26.05's pinned Bottles 63.2 hardcoded a connectivity probe against a currently-down host, fixed upstream in 67.7) | Clean and well-reasoned at the time. Superseded three commits later — see next row. |
| `8473d32` | Passwordless `efibootmgr --bootnext XXXX` via a regex-anchored polkit rule | Correctly scoped — anchored `^...$`, exact 4-hex-digit format, and `efibootmgr --bootnext` takes a boot-entry ID, not a filesystem path, so there's no traversal surface here at all (unlike the sudoers issue below). No finding. |
| `443d1ca` | Spotify theming rebuilt from scratch: static build-time `spicetify-nix` theme → live writable-Spotify-copy + CDP push (mirrors Caelestia-shell's approach). Same commit also drops the now-unneeded `nixpkgs-unstable` input *and* the `bottles` package itself | The Spotify subsystem is **RUNTIME-confirmed fully working end-to-end** (see §C). The Bottles removal is unexplained — see **Finding Q1**. |
| `c561ada` | `smartmontools` added, for DMS's disk-health monitoring panel | Fine, matches its one stated consumer. |
| `0def35c` | Removed the now-orphaned `catppuccinVencordTheme` derivation | Clean follow-up: `443d1ca`'s restructure had already removed the only call site the day before, leaving the derivation itself dangling dead code for about a day. Fully clean now — confirmed neither the derivation nor its usage exists anywhere in current `home.nix`. |
| `53f20b6` | `gh` declared in `home.packages` | Matches the `[[gh_credential_helper_fragility]]` fix (GC-protection for a previously ad-hoc-installed binary). |
| `52d621d`, uncommitted diff | Spotify colors pushed live over CDP instead of relaunching Spotify; `spicetify -n backup apply` added to stop the activation script relaunching Spotify on every switch | Correct, well-reasoned, already in good shape — see module header comment. No change needed; the uncommitted diff is good as-is. |
| `85dc223` | Monitor-independent 1–10 workspace ranges (`hypr-ws-switch.sh`, `workspace_rule` loop, rebound `SUPER+1..9,0`/`SHIFT` variants) | Well-engineered, documents Hyprland 0.55's Lua-expression `hyprctl dispatch` syntax change in-line. No issues found on review. |

---

## B. Finding S1 (HIGH, FIXED THIS PASS) — sudoers wildcard-in-arguments privilege escalation

**The problem.** `configuration.nix`'s `security.sudo.extraRules` (added
`548aeb9`, partially tightened `2bbf8bb`) contained NOPASSWD rules of the
shape:

```
find /mnt/cachyos-root *
cat /mnt/cachyos-root/*
ls -la /mnt/cachyos-root/*
install -D -m 0400 /var/lib/sbctl/keys/db/db.key /mnt/cachyos-root/*
```

**Confirmed, not assumed**, via this system's actual installed sudo
(1.9.17p2)'s own `sudoers(5)` manual, the "Wildcards" section — **DOC**,
version-matched to what's actually installed:

> "When matching the command line arguments, however, a slash does get
> matched by wildcards since command line arguments may contain arbitrary
> strings and not just path names."

This is the opposite of what the trailing-`/*` shape looks like it does. A
wildcard in the command's own *path* can't cross a `/` (so `/usr/bin/*`
matches `who` but not `X11/xterm`) — but that restriction is specific to the
path portion. In argument position, `*` matches anything, including `/`,
`..`, and — per the same manual, `*` "matches any set of zero or more
characters (including white space)" — embedded spaces. Consequences,
confirmed by directly reading this system's rendered policy
(`sudo -n -l` matched the Nix source exactly):

- `cat /mnt/cachyos-root/*` and the `ls`/`install` rules are not scoped to
  that directory at all — `sudo cat '/mnt/cachyos-root/../../../../etc/shadow'`
  matches the pattern as a literal string.
- `find /mnt/cachyos-root *` is the textbook **sudo+find** local
  privilege-escalation pattern (widely documented, e.g. GTFOBins' `find`
  entry): because `*` also matches embedded spaces, the pattern matches
  `find /mnt/cachyos-root -exec /bin/sh \;` — a **NOPASSWD root shell**, no
  password, no cleverness beyond knowing how sudoers globbing works.
- The 3 `openssl x509 -in <fixed-path> -noout *` rules have the same shape
  for a much more benign reason (letting extra display flags like
  `-text`/`-dates` through), but the matching mechanism can't distinguish
  that from `-out /etc/cron.d/x` — lower severity (re-encodes already-public
  certificate data, no code-exec primitive) but the same class of defect.

Worth noting precisely: this file's own existing comment already reasoned
correctly about *exactly this risk class* for a different, not-added command
— "Deliberately no `tee /mnt/cachyos-root/*` rule - arbitrary-content write to
anywhere under CachyOS's root as root, no password." That instinct was
correct but stopped one command short: `find -exec` achieves something worse
(arbitrary code execution, not just arbitrary file content) through the exact
same wildcard-in-arguments mechanism the `cat`/`ls`/`install` rules it *did*
add already had.

**Severity, honestly scoped.** `mc` already has full, password-gated sudo via
`wheel` (confirmed: `sudo -n -l` shows `(ALL : ALL) SETENV: ALL` as the
baseline grant) — so this was never a path for `mc` *themselves* to gain new
power. The real threat model is a compromised process already running *as*
`mc` (a malicious dependency, a browser exploit, a supply-chain-compromised
CLI tool) using the NOPASSWD shortcut to reach root without ever needing to
capture `mc`'s password. That is a standard, real local-privilege-escalation
threat model, not a theoretical one, and it's exactly the scenario NOPASSWD
rules exist to be careful about — which this repo's own `tee`-rule comment
already shows awareness of.

**Fix applied** (configuration.nix): removed both `find` rules, both `cat`
rules, both `ls` rules, and all 6 `install ... *` rules — 12 lines, pure
subtraction. Tightened the 3 `openssl x509 ... -noout *` rules to exact,
argument-complete commands (dropped the trailing wildcard). Left untouched:
`mount`/`umount` (fully fixed device+mountpoint pairs, no wildcard anywhere in
them — nothing for a glob to escape through) and the pre-existing
`sbctl`/`bootctl`/`efibootmgr` rules (already correctly scoped, confirmed on
this same pass). Added an in-line comment explaining the mechanism (citing the
exact manual text above) so a future addition to this block doesn't
reintroduce the same class of bug.

**This removes zero real capability.** Removing a NOPASSWD rule only means
`mc` types a password for that exact command again — sudo access itself was
never gated by these rules, only the password prompt was. This is a strict,
no-tradeoff risk reduction.

**Validated**: `nix flake check --no-build` → all checks passed, both before
and after. A full `nixos-rebuild build --flake .#nixos` after the edit
rebuilt exactly the 5 derivations touched by a sudoers-policy change
(`sudoers-in.drv`, `sudoers.drv`, `etc.drv`, `activate.drv`, and the top-level
system derivation) and succeeded — confirms the edit is syntactically correct
and that nothing else in the system closure was perturbed.

**Not yet active on the running system.** This fix is build-validated but —
correctly, per this engagement's own standing rule against auto-switching —
**not yet switched in**. `/etc`'s live sudoers rendering still reflects the
old, vulnerable rules until `sudo nixos-rebuild switch --flake .#nixos` is
run. Given the nature of this specific finding, switching soon is worth
prioritizing over the documentation-only changes in this same pass.

**Follow-up (same day): the `install` rules were re-added, exact-path, after
verification — Finding Q2 resolved.** Rather than wait on the user to recall
the destination path from memory, it was found directly: mounted
`/mnt/cachyos-root` read-only (using the pre-existing, never-vulnerable mount
rule) and confirmed CachyOS's own `sbctl` state lives at the exact mirror of
this system's layout — `/var/lib/sbctl/keys/{db,PK,KEK}/{db,PK,KEK}.{key,pem}`
under the mount, already populated (Dec 3), i.e. this copy had already been
done manually at least once. Re-added as 6 rules with **both source and
destination now fully fixed strings** — no wildcard character anywhere, so
sudo's matching is a plain exact-string comparison with no glob semantics
to exploit.

Before finalizing, three things were verified directly rather than assumed,
per explicit instruction to check symlink handling, ownership, and abuse
potential:
1. **Destination-symlink substitution, tested empirically**: built a sandbox
   case where the destination path was a pre-existing symlink to a canary
   file, then ran the exact `install -D -m 0400 <src> <dst>` shape against
   it. Result: the canary was untouched; GNU `install` unlinked the symlink
   and created a fresh regular file in its place rather than writing through
   it. This is `install`'s actual behavior on this system's coreutils,
   confirmed by running it, not inferred from documentation.
2. **Ownership of both trees**: `/var/lib/sbctl/keys/*` (source, this
   system) and `/mnt/cachyos-root/var/lib/sbctl/keys/*` (destination,
   verified via the read-only mount) are both `root:root`, directories
   `0755`, private keys `0400`, certs `0444` — `mc` has no write access
   anywhere in either tree, confirmed with `test -w`. Even if `install` did
   follow destination symlinks (it doesn't), there'd be no way for a
   compromised `mc`-level process to plant one, in either the source or
   destination path.
3. **No existing symlinks** anywhere under
   `/mnt/cachyos-root/var/lib/sbctl` at verification time.

The `cat`/`ls`/`find` browsing rules were deliberately **not** re-added —
open-ended directory browsing has no fixed path to pin, which is exactly
what made the original wildcard versions unsafe. That capability still
exists via password-gated sudo (used for this exact investigation); only the
passwordless shortcut for an unbounded command was removed, permanently.

---

## C. Theming — drift since Dec 1, and the new Spotify subsystem

RUNTIME-reverified (forked sub-investigation, cross-checked against
`final-comprehensive-audit.md` §F):

**Unchanged, re-confirmed**: GTK3/4 `settings.ini` cursor/theme patches;
qt5ct/qt6ct `style=Breeze` patch (still no `cursor_theme` key in either file,
still no demonstrated impact); `adw-gtk3{,-dark}` still the read-only
Nix-store copies, still on the fallback `@import` path rather than DMS's
"preferred" writable-copy path (still no observed consequence); Finding F6
(`QT_QPA_PLATFORMTHEME` showing `qt5ct` in DMS's real process environment
despite the hook's intent, proven harmless since DMS's own source accepts the
QT6-suffixed variant alone) — unchanged; the `XCURSOR_THEME`/`SIZE`
systemd-user-environment gap — unchanged, still no affected app identified.

**Real drift**: DMS's active theme moved from the fixed Catppuccin Mocha
Mauve registry entry to fully dynamic, wallpaper-matched color
(`currentThemeName: "dynamic"` in `~/.config/dms/settings.json`). Live accent
is now `#d7b2fa`, not the old `#cba6f7`. This is a deliberate choice made
through DMS's own theme picker, not a defect — but it means any documentation
describing a fixed Catppuccin flavor as "the" active theme is now inaccurate
(the README has been rewritten accordingly — see §F).

**New subsystem, never previously audited — confirmed fully working
end-to-end**, by two independent checks: the writable Spotify copy's wrapper
script has its exec line correctly repointed at its own `.spotify-wrapped`
(not back into `/nix/store`, which was the documented failure mode this
module exists to avoid); `~/.config/spicetify/config-xpui.ini` matches the
Nix-generated content exactly; `~/.config/spicetify/Themes/dynamic/color.ini`
holds the *current* dynamic accent, not stale values; `dank-spicetify-sync.path`
is enabled, active, and its triggered `.service` has a real completed
successful run today (`status=0/SUCCESS`), fired by its own watch on
`dank-colors.css` — proof the whole pipeline fires on real color changes, not
just that it's declared.

---

## D. XDG desktop portals — new ground, not covered by any prior audit

RUNTIME-confirmed (forked sub-investigation): `xdg-desktop-portal` 1.20.4,
`xdg-desktop-portal-hyprland` 1.3.12, `xdg-desktop-portal-gtk` 1.15.3, and the
standard `xdg-document-portal` are all running and correctly split:
`xdg-desktop-portal-hyprland` claims `Screenshot;ScreenCast;GlobalShortcuts`
(its own `.portal` file's `UseIn=wlroots;Hyprland;sway;Wayfire;river`);
`xdg-desktop-portal-gtk` claims the rest (`FileChooser`, `Settings`,
`Notification`, etc.). A package-provided `hyprland-portals.conf` sets
`[preferred] default=hyprland;gtk`. Screen capture is **confirmed genuinely
functional, not just configured**: the Hyprland portal's own log shows
`zwlr_screencopy_manager_v1` bound and a live PipeWire connection.

**None of this is declared anywhere in this repository** — it works entirely
off upstream defaults shipped inside the `xdg-desktop-portal-hyprland`
package itself. This is correct and requires no change, but is worth
documenting (now in the README) since "how does screen share even work, there's
no portal config in this repo" is a fair question for a future reader or AI
assistant, and the honest answer is "it doesn't need to be configured here at
all." One cosmetic-only log entry — a recurring `Realtime error: Could not get
pidns for pid X` — is a known benign RealtimeKit-proxy race against
short-lived client PIDs; does not affect screenshot/cast function.

---

## E. Formatting (mission-prompted — evaluated, decided against)

No formatter is wired into this flake (no `formatter.<system>` output, no
devShell). Checked actual compliance, not just presence:
`nix run nixpkgs#nixfmt -- --check` (confirmed current: `nixfmt-rfc-style` is
now just a deprecated alias for plain `nixfmt`, per its own evaluation
warning) flags 6 of 8 `.nix` files as non-compliant with nixfmt's canonical
style (`configuration.nix`, `flake.nix`, `hardware-configuration.nix`,
`home.nix`, `modules/hyprland.nix`, `modules/spotify-theme.nix`); only
`modules/fastfetch.nix` and `modules/shell.nix` already comply.

**Tested the actual impact before recommending anything**: ran `nixfmt` on a
scratch copy of `configuration.nix`. It expands every single-line attrset
(every `security.sudo.extraRules` entry) into a 4-line block — 138 changed
lines in that one file alone, with the 20-entry sudoers list becoming roughly
4× taller. That list is genuinely *more* scannable as one dense line per rule
than as dozens of 4-line blocks — a concrete, observed readability regression
for this repo's actual content shape, not a hypothetical one.

**Decision: do not adopt nixfmt.** The existing hand-formatting is already
internally consistent (uniform 2-space indent, no inconsistency *between*
files), and for this repo's specific content — dense rule and package lists —
it is more readable than nixfmt's canonical output. Not adding a bare
`formatter` output either, since its only purpose would be inviting a future
`nix fmt` run that reproduces the exact regression just measured. Recorded
here, with the measured evidence, so a future pass doesn't "fix" this gap
without the same data.

---

## F. Repository structure

Re-confirmed excellent on a fresh full read of every hand-authored file. One
legitimate, size-justified observation, not a new opinion: `modules/hyprland.nix`
has grown to 255 lines / 7 distinct concerns (Hyprland HM glue + Lua
seeding/script deployment; GNOME-keyring; Qt theming + its activation patch;
GTK theming + its activation patch; sound theme). `final-comprehensive-audit.md`
§F0.1 already flagged this exact file as "the one place a future split would
be justified by actual size... OPTIMIZATION-tier, not urgent" at ~150 lines;
it has grown ~70% since. **Recommendation, not applied**: split into
`modules/hyprland.nix` (window-manager-proper) and `modules/theming.nix`
(Qt/GTK/icon/cursor/sound + keyring) — pure reorganization, zero behavior
change.

**Applied this pass, with approval.** Split executed exactly as described:
`modules/hyprland.nix` now holds only the Hyprland enable flag, the
`user-config.lua` symlink, the `hypr-ws-switch` script deployment, and
`seedHyprlandConfig`; `modules/theming.nix` (new) holds gnome-keyring, Qt
theming + its activation patch, GTK theming + its activation patch, and the
sound theme. `home.nix`'s `imports` updated to add the new module. **Build
evidence the split is truly behavior-preserving, not just visually similar**:
the resulting `system.build.toplevel` store path hash
(`4w3r8phrf2mn0q0bq3jab3nfq007zlja-nixos-system-...`) is byte-identical to
the pre-split build's hash — since Nix derivation paths are content-addressed
on the fully-evaluated configuration, an identical hash after moving code
between files is strong, not just plausible, evidence that nothing about the
actual deployed system changed, only where it's declared.

---

## G. Stale configuration / leftover files

Forked sub-investigation swept the live filesystem (`~/.config`,
`~/.local/{share,bin,state}`, `~/.cache`, relevant `/etc` paths) for
residue from the full DE history (GNOME → KDE → Hyprland+Caelestia →
Hyprland+Umbriel/Noctalia → COSMIC → stock KDE → Hyprland+DMS) and every
added-then-removed package. Everything below was re-verified to still
exist and match its stated evidence immediately before deletion.

**Removed this pass, with explicit approval**:

| Path | Size | Evidence |
|---|---|---|
| `~/.local/bin/hypr-ws-switch.backup` | 1.3K | `diff` against the live symlink target: byte-identical — home-manager's own `backupFileExtension` artifact from the Dec 8 regular-file→symlink transition |
| `~/.config/{kdeglobals,kwinrc,kwinoutputconfig.json,plasma-org.kde.plasma.desktop-appletsrc,plasmashellrc,plasma-localerc,plasmanotifyrc,kded5rc,kdedefaults,plasma-workspace,kwalletrc}` | small | mtime Nov 22-25 (the brief stock-KDE window between the two migrations); zero `kwin`/`plasmashell`/`sddm` processes running; Plasma6 absent from current `configuration.nix` |
| `~/.local/share/kwalletd/` (3 files) | small | Same window; wallet holds only default-init content (`First Use=false`), no real secrets |
| `~/.cache/{kwin,plasmashell,plasma_theme_default.kcache,kcrash-metadata}` | ~18MB | Cache — safe by definition, zero regeneration need since the owning packages aren't installed |
| `~/.config/cosmic/` (3 near-empty subdirs) | trivial | mtime Nov 22; the abandoned COSMIC experiment |
| `~/.local/state/edenstaterc` | 61B | Predates the Dec 2 flake-based `eden` experiment (itself zero-residue, confirmed by repo-wide grep) by ~5 weeks — an earlier, unrelated, separate `eden` usage |

**Explicitly excluded** despite matching "KDE" on the surface:
`~/.config/kdeconnect*` — `programs.kdeconnect.enable = true` is still
live, its systemd autostart unit confirmed actively running.

**DMS-owned, not this repo's to fix, but worth knowing**:
`~/.local/share/icons/Tela-dms-46dad677/` is a confirmed-orphaned previous
accent-hash icon folder (the live theme is a different hash,
`Tela-dms-7430de85`, per `dconf`). DMS regenerates one of these per accent
change without garbage-collecting the last one — will keep accumulating.
Not Nix's/home-manager's to manage per the established DMS theme-ownership
boundary (see README).

**Verified current/correct, not stale**: `~/.config/Vencord/themes/dank-discord.css`
(live, matugen-regenerated), everything under `~/.config/spicetify`/
`~/.local/state/spicetify` (matches §C's Spotify subsystem exactly),
`adw-gtk3{,-dark}` under `~/.local/share/themes`. Bottles: zero residue
anywhere regardless of the open Q1 question above.

**Noted, not actionable from a read-only user-level sweep**: root-owned
`/etc/gdm`, `/etc/gnome-remote-desktop`, `/etc/plasmalogin.conf(.d)`, and
an empty `/etc/sddm.conf.d` are very likely GNOME/KDE-era residue, but
removing root-owned `/etc` paths is a different risk class than
home-directory cleanup and wasn't attempted. A large set of
apparently-"broken" symlinks under `~/.local/share/Steam`,
`~/.local/share/umu`, and `~/.local/share/bedrock-on-linux/umu` are
**false positives** — normal Proton/umu sandbox bind-mount stubs that only
resolve while that game's session is running. `~/.config/openxr/1/active_runtime.json`
is genuinely broken but is a VR-runtime selector, unrelated to DE history.

---

## H. Findings requiring your input

- **Q1 — Bottles removed without explanation. RESOLVED.** Confirmed
  intentional — not wanted, not re-added. Leaving this as the permanent
  record of the decision (the removal commit itself still doesn't explain
  it, which is why this question existed).
- **Q2 — Sudoers convenience rules. RESOLVED, applied.** See Finding S1's
  follow-up above — the 6 `install` rules are back with the destination
  path confirmed by direct inspection (not recalled from memory), fully
  exact-string (no wildcard), and verified against symlink substitution,
  ownership, and abuse potential before being written.
- **Q3 — Split `modules/hyprland.nix`? RESOLVED, applied.** See §F.

---

## I. Validation performed this pass

| Check | Result |
|---|---|
| `nix flake check --no-build` (before the sudoers edit) | PASS |
| `nix flake check --no-build` (after the sudoers edit) | PASS |
| `sudo nixos-rebuild build --flake .#nixos` (full closure, after the edit) | Succeeded — rebuilt exactly the 5 sudoers-affected derivations, nothing else |
| `systemctl --failed` / `--user --failed` | Both clean |
| `nix-gc.timer`/`nix-optimise.timer` | Both fired on schedule 2026-12-07, next 2026-12-14 |
| `sbctl status` | Enabled, enrolled, Setup Mode disabled, custom keys now present (progress since Dec 1) |
| `flatpak list --app` | `org.vinegarhq.Sober` only, confirmed installed |
| `git ls-files .claude/` | Empty — confirmed not tracked despite existing on disk (`.claude/` is correctly gitignored) |
| Repo-wide grep for `eden` | Zero hits — clean revert |
| `ls -la` on the Nix-store-resolved `hypr-ws-switch` | `-r-xr-xr-x` — confirmed `home.file.<>.executable = true` does force the bit despite the repo source being `644` |
| nixfmt impact test | Measured (138-line diff on configuration.nix alone) — informed the formatting decision in §E, not applied |
| `nix flake check --no-build` (after the `hyprland.nix`/`theming.nix` split) | PASS (required `git add modules/theming.nix` first — flakes only see tracked/staged files, the exact gotcha this repo's own README warns about) |
| `sudo nixos-rebuild build --flake .#nixos` (after the split) | Succeeded, **identical store-path hash to the pre-split build** — strong evidence the split is behavior-preserving, not just visually equivalent |
| Stale-file re-verification immediately before deletion | All six categories in §G re-confirmed present and matching their stated evidence (exact paths, mtimes, zero owning processes) before any `rm` ran |
| `nix flake check --no-build` (after stale-file deletion) | PASS (expected — none of the deleted paths were Nix-managed) |
| CachyOS mount/inspect/unmount (read-only) | Used the pre-existing, never-vulnerable mount rule to confirm the real `sbctl` key layout on CachyOS's root rather than guessing; unmounted cleanly afterward, re-confirmed via `mount \| grep cachyos` returning nothing |
| `install -D` destination-symlink behavior | Tested directly in a scratch sandbox (see Finding Q2 follow-up) — confirmed unlink-and-recreate, not follow-through-symlink |
| Source/destination tree ownership (`stat`, `test -w`) | Both confirmed `root:root`, not writable by `mc`, no existing symlinks |
| `nix flake check --no-build` (after re-adding the 6 exact `install` rules) | PASS |
| `nixos-rebuild build --flake .#nixos` (after re-adding the rules, run in foreground, exit code + log content both checked directly) | Succeeded — rebuilt only the sudoers-chain derivations (`sudoers-in`, `sudoers`, `etc`, `activate`, top-level), new store path `kxj9gm9j2y7cyg3pmi85xdchxjh6wi7z-...` |

**Not run this pass, deliberately**: `nixos-rebuild switch`/`boot` (would
activate a new generation — not requested, and the standing rule against
auto-switching applies especially to a security-relevant change like this
one); any reboot or logout/login cycle; any change to boot loader, LUKS,
TPM2, or Secure Boot enrollment state itself (only the *sudoers policy*
around Secure Boot tooling was touched, never Secure Boot/boot configuration
itself).

---

## J. Summary

No CRITICAL findings in the sense of "this is actively breaking something
today" — the sudoers issue (S1) is the most severe finding across every audit
pass this repo has had, but it's a latent local-privilege-escalation
vulnerability, not an active incident, and it's now fixed in source (pending
the user's own switch). Everything else this pass found is either positive
(Spotify subsystem working, portals working, Secure Boot migration
progressing, IOMMU active) or a judgment call, all three now resolved
(Q1: Bottles stays removed; Q3: the `hyprland.nix`/`theming.nix` split was
applied and build-validated identical; Q2: the 6 `install` rules came back
exact-path, verified against symlink substitution and tree ownership before
being written, not just pinned and hoped). The stale-file findings (§G) were
deleted this pass with approval, after re-verification immediately
beforehand. **None of the sudoers changes (the original fix or the Q2
follow-up) are active on the running system yet** — both are build-validated
only, pending the user's own `nixos-rebuild switch`. Consistent with
every prior pass: this configuration is in genuinely good shape, and what a
careful audit turns up is refinement — except, this time, for one finding
that justified the depth of review this engagement asked for.
