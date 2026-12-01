# Final comprehensive audit — 2026-12-01

Host `nixos`, user `mc`. This is **not** a from-scratch re-audit. It is a
forensic *delta* pass against `2026-11-25-phase4-audit.md` and its companion
ledger, which were written minutes before the GNOME→Hyprland+Dux Shell
migration commit (`07d9765`) landed and already did a thorough, runtime-
verified pass over that freshly-migrated system. Six commits and two
uncommitted files have landed since. This document's job is to find every
place those changes invalidated a prior claim, re-verify live state rather
than trust either document, and surface what's new. Where the Nov 25 audit's
conclusion still holds, it is referenced, not re-derived — re-typing ~1100
lines of already-correct analysis would serve nobody.

Same evidence labels as the prior audit: **RUNTIME** (checked live this
pass), **BUILD** (a real `nixos-rebuild build`/`nix build`, not just eval),
**SOURCE** (module/upstream source read directly), **DOC** (upstream docs,
with the actual URL/page cited), **GENERATED** (checked against a file
Nix/DMS actually wrote), or **UNRESOLVED** where that's the honest label.

---

## A. What changed since 2026-11-25 (git forensics)

Read in full via `git show` for every commit between the audit and `HEAD`,
plus the working tree's uncommitted diff:

| Commit/state | Date | What | Ledger impact |
|---|---|---|---|
| `6da03f6` | 11-25 14:20 | Revert GFXOFF fix (`ppfeaturemask` back to `0xffffffff`, **at the user's request** — not a bug-driven revert); trim `xdg.mimeApps` to drop browser/mail/archive entries; swap ristretto/mousepad/xreader/celluloid → loupe/gnome-text-editor/papers/showtime/amberol | Invalidates ledger's GFXOFF entry and part of the mimeApps entry |
| `9b50da1`→`d7488ab`→`723690e` | 11-28 13:35–14:02 | Add gamescope for HDR → fix it being unreachable inside Steam's FHS sandbox → remove entirely once EDID decode showed neither monitor is a real HDR10/PQ display | Net zero diff; clean experiment-and-revert, see §C |
| `89ef326`→`29e9577` | 11-28 14:19–14:35 | Add MangoHud (+ same FHS-sandbox fix pattern) → remove | Net zero diff; see §C (one gap: no rationale given for the removal) |
| `32319a3` | 11-29 01:12 | Remove the hardcoded `follow_mouse = 1` from `user-config.lua` — DMS's own Settings UI toggle writes to `dms/input.lua`, which loads *before* `user-config.lua`, so the hardcode was silently re-asserting itself over the toggle on every reload | **Directly invalidates** the ledger's `follow_mouse` entry ("Keep") and the architecture map's gaps/rounding-style override note |
| `c6c6ac1` | 11-29 01:20 | Replace `xdg.mimeApps.defaultApplications` entirely with `home.activation.setSchemeHandlerDefaults` (`xdg-mime default` calls) — even the trimmed `xdg.mimeApps` from `6da03f6` still replaced the whole `mimeapps.list` file on every switch, wiping DMS's own picks | **Fully supersedes** the ledger's `xdg.mimeApps` section |
| *(uncommitted)* | mtime 11-30 23:4x | Add `NIXOS_OZONE_WL = "1"` to `home.sessionVariables` (`modules/hyprland.nix`) and to `user-config.lua`'s `hl.env`/`systemctl --user set-environment` calls — fixes Helium (Ozone/Electron) drag-and-drop onto native-Wayland windows, which silently fails without it because Hyprland's XWayland↔native-Wayland DnD bridging is weak | Addition, not a contradiction; **confirmed already live** in the running generation, see §B |

Full diffs were read for all eight; none left stray references elsewhere in
the repo (`grep -r "gamescope\|mangohud"` across `.nix`/`.lua`/`.md` → zero
hits — the gamescope/MangoHud reverts are completely clean).

---

## B. Live re-verification (integration + runtime, not just static)

Static validation (`nix flake check --no-build`) passing was already true at
Nov 25 and is **re-confirmed** true now, including with the dirty tree. That
only proves the config *evaluates* — the point of this section is checking
what's actually *active*, per the brief's static/integration/runtime
distinction.

- **Current generation**: 370, built 2026-11-30 23:47:52 (`nixos-rebuild
  list-generations`, confirmed `Current: True`, cross-checked against
  `readlink -f /run/current-system` matching `/nix/var/nix/profiles/system`
  exactly). Generations 362–369 were all built within a **4-minute window**
  the night before (01:13–01:17) — strong circumstantial evidence of rapid
  iterative rebuild cycles while debugging the OZONE_WL fix (see Finding
  F7 for why that cycle was probably more painful than it needed to be).
- **GFXOFF revert is live**, not just declared: `/proc/cmdline` shows
  `amdgpu.ppfeaturemask=0xffffffff` — RUNTIME, matches the reverted value
  exactly, confirms `6da03f6` actually reached the booted kernel.
- **`follow_mouse` removal works as intended**: `hyprctl getoption
  input:follow_mouse` → `1`, and the live `~/.config/hypr/dms/input.lua`
  (DMS's own auto-generated file) shows `follow_mouse = 1` written by DMS
  itself. The refactor achieved its goal — DMS's UI is now the sole owner —
  without regressing the actual behavior. RUNTIME-confirmed, not just
  code-read.
- **`setSchemeHandlerDefaults` activation script works as intended**: live
  `~/.config/mimeapps.list` has the 5 Nix-declared scheme handlers
  (`claude-cli`, `discord`, `heroic`, `tg`, `tonsite`) in
  `[Default Applications]`, sitting alongside DMS's own extensive
  `[Added Associations]`/`[Default Applications]` entries (Helium, Papers,
  Loupe, Nautilus, dms-open) with **no overlap and no contradiction** between
  the two writers. The `[Default Applications]`/`[Added Associations]`
  duplication for DMS's own entries is normal `mimeapps.list` convention
  (many desktop tools write both), not a sign of clobbering. RUNTIME-read
  the live file directly.
- **The uncommitted `NIXOS_OZONE_WL` fix is already live**, despite not being
  committed: DMS's actual process environment (`/proc/<MainPID>/environ`,
  the same ground-truth method the Nov 25 audit established as correct over
  `systemctl show -p Environment`) shows `NIXOS_OZONE_WL=1`. The live
  `~/.config/hypr/dms/user-config.lua` matches the repo's current (uncommitted)
  source exactly — it was evidently manually deleted and re-seeded very
  recently (mtime 2026-12-01 00:01, newest of any file under
  `~/.config/hypr/`), consistent with the rapid-rebuild cluster above.
- **Secure Boot** (`sbctl status`, UNRESOLVED twice in the Nov 25 audit,
  explicitly flagged both times as "not even queried, only run if asked"):
  queried this pass since it's read-only and non-destructive.
  `Installed: ✓`, `Setup Mode: ✓ Disabled`, `Secure Boot: ✓ Enabled`,
  `Vendor Keys: microsoft`. **Resolved, positive.**
- **`nix-gc.timer`/`nix-optimise.timer`** (NOT TESTED in the Nov 25 audit):
  `systemctl list-timers` shows both fired successfully at
  `2026-11-30 01:13:44`, next run correctly scheduled for 12-07. **Resolved,
  positive — the timers are not just declared, they're working.**
- **`org.vinegarhq.Sober` flatpak** (NOT TESTED in the Nov 25 audit):
  `flatpak list --app` confirms it's actually installed, system-scope,
  v1.8.0. **Resolved, positive.**

---

## C. The churned features (gamescope, MangoHud) — read in full, no residue

Both were textbook clean experiments: added, found to not help (gamescope:
"[drm] decoded both monitors' EDIDs, neither has an HDR10/PQ metadata block,
confirmed no visible in-game effect" — a real, hardware-level investigation,
not a guess), and fully reverted in the same session. `723690e`'s commit
message is a model of what this kind of revert should document.

The one gap: `29e9577` ("Remove MangoHud") gives **no rationale at all**,
unlike every other revert in this history. Not a functional problem — just
inconsistent with this repo's otherwise strong commit-message discipline.
Flagged as F8 below; nothing to actually fix (there's no reason recorded to
restore).

---

## D. New findings this pass

### F5 — `vencord` overlay was fully redundant (FIXED this pass)

**Location**: `configuration.nix`, inside the shared `blender-rocm`/`vencord`
overlay (was lines 24–47).

**Claim in the overlay's own comment**: "26.05's pinned Vencord (1.15.13)
predates Discord's Nov 2026 rspack switch... already on nixpkgs master, not
yet backported to 26.05... Drop this once the 26.05 branch picks up
≥1.15.16."

**Evidence it was time to drop it**: evaluated the flake's own pinned
`nixpkgs` input directly (bypassing this repo's overlay chain entirely —
`inputs.nixpkgs.legacyPackages.x86_64-linux.vencord`), at the revision this
flake has had locked since at least `6da03f6` (`0dc498bfe49b...`, dated
2026-11-22):

- Version: `1.15.16` — already matches.
- Source: `refs/tags/v1.15.16`, hash `sha256-aUJubLJpyLAZWiOezqFxPY6oVPgWVPQpajFqrJvrO9U=`
  — **byte-for-byte identical** to the hash the overlay hand-pins. Not just
  the same version number; the same artifact.
- **BUILD**: `nix build` of the vanilla-nixpkgs package substituted
  successfully straight from `cache.nixos.org` — it's a real, Hydra-built,
  cached package, not a theoretical match.

**Action taken**: removed the `vencord` override entirely (kept
`blender-rocm`, which shares the same overlay function). **Validated**:
`nix flake check --no-build` → all checks passed; a full `nixos-rebuild
build` (not `switch` — no generation was activated) completed end-to-end,
rebuilding `discord-1.0.159.drv` against the now-unpatched nixpkgs vencord
with no errors.

**Risk**: none identified — this deletes dead code that was producing an
output identical to nixpkgs' own, confirmed by hash, not inferred from a
version string.

### F6 — `QT_QPA_PLATFORMTHEME` (bare variant) doesn't reach DMS as the hook intends

**UPDATE (same-day follow-up pass): RESOLVED — root cause fully traced to source, necessity question definitively answered. No code change required; the comment in `modules/hyprland.nix` was rewritten to state this correctly (it previously claimed success it wasn't achieving).**

Root cause, traced through actual source rather than inferred: home-manager's
`qt.nix` module (`modules/misc/qt.nix` in the `home-manager` flake input,
read directly at the exact pinned revision) sets
`systemd.user.sessionVariables.QT_QPA_PLATFORMTHEME = "qt5ct"` as an
automatic side effect of `qt.platformTheme.name = "qtct"`. **This is a
completely separate NixOS/home-manager option from `home.sessionVariables`**
— confirmed by reading `modules/systemd.nix`, which shows
`systemd.user.sessionVariables` compiles directly to
`~/.config/environment.d/10-home-manager.conf`, read once by systemd --user
at its own startup. `lib.mkForce` on `home.sessionVariables.
QT_QPA_PLATFORMTHEME` only resolves conflicts *within that option's own
merge* (and does so correctly — login shells/fish get `qt6ct` as intended,
reconfirmed this pass). It has no effect on the separate option `qt.nix`
itself populates, so `environment.d`'s `qt5ct` is uncontested there — not a
timing race at all, a structural conflict between two non-communicating
options that a single `mkForce` cannot bridge. This supersedes the previous
"startup-ordering race" hypothesis, which was a reasonable guess given the
evidence available at the time but is not the actual mechanism.

**Necessity, confirmed via DMS's own source** (`quickshell/Modules/Settings/
WallpaperColorsTab.qml` in the pinned `dux-shell` flake input, read
directly): the actual check is
```js
if (Quickshell.env("QT_QPA_PLATFORMTHEME") === "gtk3" ||
    Quickshell.env("QT_QPA_PLATFORMTHEME") === "qt6ct" ||
    Quickshell.env("QT_QPA_PLATFORMTHEME_QT6") === "qt6ct" ||
    SettingsData.qtengineActive ||
    Quickshell.env("QT_QPA_PLATFORMTHEME") === "kde")
```
an OR across multiple acceptable states. Since `QT_QPA_PLATFORMTHEME_QT6 ==
"qt6ct"` is independently true (confirmed live, unaffected by any of this),
**the check passes regardless of the bare variable's value.** This is not
"no observed impact this boot" — it's "provably cannot matter," confirmed
by reading the exact conditional DMS evaluates, not by absence of a journal
warning.

**Decision**: leave the value as-is. Per the explicit instruction not to
introduce unnecessary workarounds, declaring
`systemd.user.sessionVariables.QT_QPA_PLATFORMTHEME = lib.mkForce "qt6ct";`
(the option that *would* technically reach environment.d) was considered
and rejected — it would be solving a problem that provably has no effect on
anything. The `modules/hyprland.nix` comment was rewritten to describe this
accurately (full mechanism, confirmed necessity verdict, pointer to this
finding) instead of its previous incorrect claim that the override "reaches
both paths correctly."

**A related trade-off, examined and deliberately left alone**: the
mechanism that *does* correctly reach DMS for `QT_QPA_PLATFORMTHEME_QT6`
and `NIXOS_OZONE_WL` — the imperative `systemctl --user set-environment`
call in `user-config.lua`'s `hyprland.start` hook — could theoretically be
replaced with a second, purely declarative `systemd.user.sessionVariables`
entry for those two keys, removing the runtime hook/subprocess entirely.
This was considered and **not applied**: a declarative `environment.d`
entry only takes effect on the next full systemd --user startup (login/
reboot), whereas the current hook re-applies on every Hyprland start —
including a Hyprland-only restart without a full logout, which this user's
own workflow (frequent same-session rebuild-and-switch cycles, confirmed by
the generation-build timestamps in §B) makes a real scenario, not a
hypothetical one. Trading that for marginally-cleaner initial-boot
reliability is a genuine trade-off, not a strict improvement — correctly
left as-is rather than "fixed" into something worse for how this system is
actually used.

---

### Original investigation (preserved for context — see UPDATE above for resolution)

This updates the Nov 25 audit's own §F/§G, which stated "confirmed in DMS's
real process environment this pass (qt6ct for both)" — that claim no longer
holds.

**RUNTIME, re-measured this pass** via `/proc/<dms-MainPID>/environ`:
```
QT_QPA_PLATFORMTHEME=qt5ct        ← wrong; the hook sets qt6ct
QT_QPA_PLATFORMTHEME_QT6=qt6ct    ← correct
NIXOS_OZONE_WL=1                  ← correct
```
`systemctl --user show-environment` shows the identical three values — DMS
isn't the outlier, the systemd user manager's own live environment table
already has the wrong value for this one variable.

**Ruled out, with evidence, rather than assumed:**
- *Stale seeded file.* Live `user-config.lua` matches the repo's current
  source exactly (confirmed by direct read) and is the most recently
  modified file under `~/.config/hypr/` (today's date) — not a stale copy
  predating the fix.
- *UWSM finalize re-importing an old value.* `UWSM_FINALIZE_VARNAMES` (the
  mechanism the Nov 25 audit already identified as the cause of the
  `XCURSOR_THEME` gap) only lists `HYPRLAND_INSTANCE_SIGNATURE HYPRLAND_CMD
  HYPRCURSOR_THEME HYPRCURSOR_SIZE XCURSOR_SIZE XCURSOR_THEME` — confirmed by
  direct read this pass. `QT_QPA_PLATFORMTHEME` isn't in it, so this isn't
  what's clobbering the value.
- *`environment.d` being re-applied after the hook runs.* `~/.config/
  environment.d/10-home-manager.conf` (the only file there, a symlink into
  the home-manager-files store path) does carry `QT_QPA_PLATFORMTHEME=qt5ct`
  — but it has **no** `QT_QPA_PLATFORMTHEME_QT6` or `NIXOS_OZONE_WL` line at
  all, and `systemd-user`'s `environment.d` is a startup-time read, not a
  continuously re-enforced value, so it can't explain the live value
  persisting after the hook's `set-environment` call.

**Working hypothesis, labeled as such, not fact**: a startup-ordering race.
`ps`/`systemctl show` timestamps this pass: Hyprland's own binary started at
`23:57:08`; `dms.service`'s `ExecMainStartTimestamp` was `23:57:10`,
`ActiveEnterTimestamp` `23:57:13` — a 2–5 second window between the
compositor existing and DMS capturing its environment. If DMS's unit is
triggered by "Hyprland's socket exists" rather than "every `hyprland.start`
Lua hook has finished running `systemctl --user set-environment` (itself an
exec'd subprocess, not instantaneous)", DMS could plausibly start before
that specific call lands. This does **not** fully explain the facts on its
own (if DMS started before the hook ran at all, `QT6`/`OZONE_WL` should also
be absent, not just the bare variable wrong) — flagged **UNRESOLVED**
rather than forced into a tidy story that doesn't fit all the evidence.

**Practical impact — checked, not assumed**: the Nov 25 audit's own comment
chain records the original symptom this whole mechanism was built to fix:
DMS's `WallpaperColorsTab.qml` logging `warnIfMissingQtTheme` when it didn't
see `qt6ct`. `journalctl --user -u dms.service -b 0 | grep -iE
"qt_qpa|platform.?theme"` this pass: **zero matches**. DMS is not currently
hitting the failure condition this fix exists to prevent, despite the bare
variable being "wrong." Per this engagement's own standing rule (already
applied twice in the Nov 25 audit, for the `XCURSOR_THEME` gap and the dead
`hl.unbind()` calls): a confirmed gap with no confirmed consequence is
recorded, not speculatively "fixed." No change made.

### F7 — `seedHyprlandConfig`'s copy-once guard doesn't distinguish ownership classes

**UPDATE (same-day follow-up pass): RESOLVED for `user-config.lua`, specifically — implemented, not just proposed. Deliberately NOT extended to the other 9 seeded files; see the ownership-model analysis below for why.**

**Ownership model, determined before touching anything**: grepped the
entire `dux-shell` flake input's source tree (Go backend, QML frontend,
plugin-dev skill docs) for the literal string `user-config`/`user_config` —
**zero matches anywhere.** Cross-checked against live mtime evidence
already gathered: every one of the other 9 seeded files has been modified
at least once since its original 2026-11-22 seed (`colors.lua`/`layout.lua`
by matugen, `input.lua`/`animations.lua` around the `follow_mouse` change,
`binds-user.lua`/`cursor.lua`/`outputs.lua` touched once each) — except
`binds.lua` and `windowrules.lua`, still sitting at their original seed
timestamp. `user-config.lua` is therefore the one file with **both** zero
evidence of any external writer **and** positive source-level confirmation
nothing ever targets it.

**Implemented**: `modules/hyprland.nix` now deploys `user-config.lua` via
`xdg.configFile."hypr/dms/user-config.lua".source = userConfig;` (home-
manager's standard declarative-symlink mechanism) instead of through
`seedHyprlandConfig`'s copy-once activation script; removed its entry from
that script's `seeds` list to avoid two mechanisms managing the same path.

**Validated**: `nix flake check` passed; a full `nixos-rebuild build`
succeeded; directly inspected the built `home-manager-files` derivation's
output and confirmed `.config/hypr/dms/user-config.lua` is a symlink to the
`userConfig` `runCommand` derivation (the one with `@hyprpolkitagent@`
already substituted) — the mechanism works exactly as intended at the
build level.

**Not fully validated**: the one-time transition from "pre-existing regular
file written by the old seed script" to "home-manager-managed symlink" was
not exercised by an actual `nixos-rebuild switch` (not permitted this
pass). Home-manager's already-configured `backupFileExtension = "backup";
overwriteBackup = true;` (flake.nix) is the standard, well-established
mechanism for exactly this transition — expected to back up the existing
regular file and replace it with the symlink cleanly — but this is stated
as an expectation based on well-documented home-manager behavior, not
something directly observed this pass. **Flagged: requires the user's own
`nixos-rebuild switch` to fully confirm the activation-time transition.**

**Why the other 9 files were deliberately left alone**: `binds.lua` and
`windowrules.lua` specifically show no evidence of ever being live-edited
on this machine — but the repo's own README explicitly documents a
legitimate reason they must stay regular, writable files anyway: a future
manual `dms setup`/`dms deploy` re-run is designed to regenerate them.
Converting them to symlinks would make that documented, intentional
workflow fail outright (can't write to a Nix-store-backed symlink target).
This is a materially different risk profile from `user-config.lua`, which
has no such regeneration path at all. Applying the same fix everywhere
"because it worked once" would have been exactly the kind of untargeted
change not asked for — checked explicitly, and correctly rejected for
those two files.

---

### Original investigation (preserved for context — see UPDATE above for resolution)

**Location**: `modules/hyprland.nix`, `home.activation.seedHyprlandConfig`.

**Current behavior**: every one of the 11 seeded files uses the same guard —
`if [ ! -e "$HOME/.config/${dest}" ]; then run install ...`. This is
*correct* for the 8 files DMS's own tooling live-edits after the initial seed
(`colors.lua` via matugen, `input.lua`/`binds-user.lua` via DMS's settings
UI/keybind editor, etc.) — Nix must never clobber those. It is a genuine
ergonomic gap for the 2 files the repo's own documentation says DMS's
tooling **never** touches: `user-config.lua` and `binds-user.lua`'s non-bind
counterpart. (`binds-user.lua` *is* rewritten by DMS's keybind editor per the
in-repo comment, so it correctly belongs in the "copy-once" group;
`user-config.lua` does not.)

**Consequence, evidenced not inferred**: editing `extras/hyprland/dms/
user-config.lua` in the repo and running `nixos-rebuild switch` has **no
effect** on the live session unless `~/.config/hypr/dms/user-config.lua` is
manually deleted first, because the activation script skips files that
already exist. The live file's mtime (2026-12-01 00:01, newest of all 11
seeded files, versus `hyprland.lua`/`binds.lua`/`windowrules.lua` still
sitting at their original 2026-11-22 seed time) is itself the evidence this
happened — and lines up with the cluster of 8 rebuilds in 4 minutes on
2026-11-30 (§B), a plausible signature of "edit, forget the file needs
deleting, rebuild, see no change, delete it, rebuild again."

**Recommended fix** (not applied — touches activation-script logic, more
judgment-call than the README/overlay fixes, left for the user to decide):
split `seeds` in `modules/hyprland.nix` into the DMS-owned group (keep the
existing guard) and a `user-config.lua`-only group that re-installs
unconditionally on every switch (`run install -m 600 ${src}
"$HOME/.config/${dest}"` with no existence check), since nothing else ever
writes that file and Nix should be free to treat it as fully its own.

**Priority**: MEDIUM. Not a correctness bug in the deployed system today —
everything currently intended is live — but a real source of the exact
confusion ("I edited the repo, why didn't anything change") that cost a
4-minute rebuild cluster once already.

---

## E. Dux Shell upstream identity — independently verified, one contradiction resolved

The brief's own instruction was to identify the exact project rather than
assume. Confirmed via multiple independent sources, not just the repo's own
comments:

- **Rebrand lineage**: DankMaterialShell → Dux Shell, danklinux (GitHub org)
  → duxlabs-dev, confirmed via duxlabs.dev's own release post ("DMS 2.0:
  DankMaterialShell is now Dux Shell") — DOC, primary source, not a
  secondary summary.
- **Lua-only Hyprland config is upstream's own current direction, not a
  workaround this repo invented**: DMS 1.5 introduced Lua-generated Hyprland
  config; **DMS 2.1 "Stormborn" dropped `hyprland.conf` support entirely** —
  Lua-only, Hyprland ≥0.55 required. This system runs Hyprland 0.55.4 and a
  dux-shell revision past 2.1 — both requirements are met, confirmed, not
  assumed.
- **The `hl.*` Lua namespace belongs to Hyprland itself**, not to Dux
  Shell — it's Hyprland's own native scripting API (confirmed via
  `wiki.hypr.land`'s "Lua utilities" page and a dedicated community API
  reference). Dux Shell's `dms setup` is a generator that *targets* that
  real upstream API, not a bespoke config language — which is a stronger
  position than "this repo vendors a third-party DSL": `hl.config()`,
  `hl.env()`, `hl.bind()` are real, current, documented Hyprland functions,
  not an invented surface.
- **One research contradiction, disclosed rather than silently picked**: a
  direct fetch of the GitHub repo tree at the exact pinned commit returned a
  summary claiming Dux Shell is "not a rebrand of DankMaterialShell" — while
  simultaneously confirming it was looking at the right commit hash. This
  conflicts with duxlabs.dev's own blog and independent tech-news coverage
  (itsfoss.com), both of which are unambiguous and mutually corroborating.
  The page-summary is treated as the error here (most likely the small
  summarization model missing an implicit rebrand reference in that specific
  README view) — resolved in favor of the named, dated, multiply-corroborated
  primary sources, not asserted without disclosing the conflict existed.

**Assessment**: ALREADY OPTIMAL. This repo's approach (vendor a `dms setup`
output, treat the generated Lua as upstream Hyprland's own config surface,
hand-author only `user-config.lua`/`binds-user.lua`) is aligned with
upstream's actual current direction, not a stopgap.

---

## F0. Review of the two uncommitted diffs

Requested as an explicit check: inspect `modules/hyprland.nix` and
`user-config.lua`'s uncommitted changes for correctness, necessity, and
side effects — not just re-assert the prior pass's conclusion.

- **`NIXOS_OZONE_WL` is the correct, standard nixpkgs mechanism**, not an
  invented variable — it's the documented convention nixpkgs' own Electron/
  Ozone wrapper scripts check.
- **The stated rationale is source-confirmed, not just plausible-sounding**:
  read `helium.nix` in the pinned `helium-flake` input directly. Line 259:
  ``--add-flags "\${NIXOS_OZONE_WL:+\${WAYLAND_DISPLAY:+--ozone-platform-hint=auto}}"``
  — bash parameter expansion requiring **both** `NIXOS_OZONE_WL` and
  `WAYLAND_DISPLAY` to be set before adding the flag. This is a word-for-
  word match for what the diff's comment claims, verified against the
  actual flag-construction logic, not inferred from a README.
- **Consistent with the established architecture, not a one-off hack**: the
  change mirrors the exact same three-layer pattern already used for
  `QT_QPA_PLATFORMTHEME_QT6` (home-manager session var + Hyprland `hl.env()`
  + the systemd `set-environment` hook) rather than inventing a fourth
  mechanism. Given §D/F6's finding that these three audiences are genuinely
  non-overlapping, this repetition is necessary, not redundant.
- **No competing writer for this specific variable**: unlike the bare
  `QT_QPA_PLATFORMTHEME`, nothing else in this system (checked
  `environment.d`, UWSM's finalize list, qt.nix) has any opinion about
  `NIXOS_OZONE_WL` — so the hook's runtime override has nothing to fight
  and sticks durably, consistent with what's measured live.
- **Side effect worth naming, not a defect**: `home.sessionVariables` is
  global, so this also affects every other Ozone/Electron app nixpkgs wraps
  the same way (VS Code, Discord, Steam's CEF-based UI, if wrapped via the
  same convention) — not just Helium. This is the standard, broadly
  recommended practice for a Wayland-native NixOS session, not a narrow
  one-off; no regression identified, but flagged since it's a wider blast
  radius than the single-app framing in the comment suggests.

**Verdict: both diffs are correct, necessary, and consistent with the rest
of the architecture. No changes made to either.**

---

## F0.1 Critical re-evaluation: does this establish good engineering, or just working code?

Requested as an explicit challenge to the prior pass's own conclusions,
across the architectural dimensions listed. Genuine findings, not
restated ones — several items below were specifically checked and found
**not** to be problems, which is itself the answer to "did the prior audit
look hard enough," not a reason to omit them.

**NixOS/Home Manager architecture**: `modules/hyprland.nix` has grown to
cover six genuinely distinct concerns (Hyprland HM glue, GNOME keyring, Qt
theming, GTK theming, sound theme, Hyprland Lua config seeding) in one
~150-line file. At the current size this is still readable, but it's the
one file in this repo where a future split (e.g. `modules/theming.nix` for
the Qt/GTK/cursor/sound pieces) would be justified by actual size, not
preference — **OPTIMIZATION-tier, not urgent.**

**Hyprland config organization**: re-examined whether the seed-once
justification actually holds for *every* file it's applied to, rather than
accepting the blanket "DMS live-edits these" claim — see F7's update above.
Two of the ten remaining seeded files (`binds.lua`, `windowrules.lua`) show
no evidence of being live-edited in the ~10 days since the initial seed,
but have a different, legitimate reason to stay as regular files (a
documented manual-regeneration path). Correctly left alone rather than
over-applying the `user-config.lua` fix pattern everywhere.

**Dux Shell integration / Lua quality**: no issues found on a fresh look.
The `hl.exec_cmd("systemctl --user set-environment ...")` call does embed a
raw shell-command string that duplicates variable names already present in
the adjacent `hl.env()` calls — a future fourth variable needs updating in
two places by hand. Considered factoring this into a generated string from
one shared table; **rejected** — three variables doesn't justify the extra
indirection, and this file is narrow/vendored-adjacent enough that the
duplication is more legible than an abstraction would be.

**Systemd user services**: `dms.service` itself (generated by the
`dux-shell` NixOS module, not hand-authored here) is well-formed —
`Type=notify`, `Restart=on-failure`, correctly ordered `After=/Before=`
graphical-session.target/tray.target. Nothing under this repo's control to
improve.

**Environment variable propagation — the most genuine weakness found this
pass**: there are now four non-unified mechanisms in play (`home.
sessionVariables`, Hyprland `hl.env()`, the systemd `set-environment` hook,
and `systemd.user.sessionVariables` via `qt.nix`). Each is individually
justified by a real, distinct audience — this is **not** accidental
complexity this repo introduced, it's inherent to gluing together Nix/HM,
Hyprland, systemd-user, and Qt's own env-var model, none of which share a
unified propagation story. But it is a real, demonstrated source of bugs
(F6 only exists because of this fragmentation) and a real maintainability
risk: a future variable added to only the "obvious" mechanism could
silently miss its intended audience again. **Addressed this pass**: added
a README.md bullet enumerating all four mechanisms and which audience each
reaches, specifically so the next addition is made with the full picture
in view rather than by pattern-matching on what worked last time.

**Declarative configuration management**: checked for the same class of
problem that caused the `mimeapps.list`/`follow_mouse` issues (a Nix-
declared value fighting a live DMS-UI-writable one) in the one other place
it could plausibly recur: `dconf.settings."org/gnome/desktop/interface".
gtk-theme`. Traced DMS's actual Go source (`core/internal/matugen/
matugen.go`, `core/internal/server/freedesktop/actions.go`) for every real
(non-test) call site of its `GsettingsSet` helper against this schema:
`color-scheme`, `accent-color`, `icon-theme` — **never `gtk-theme`.** DMS
genuinely has no UI control over this specific key, confirmed from source
rather than assumed from "it hasn't broken yet." This declaration is safe.

**Package/dependency management**: covered in F5 (vencord overlay removal).
No other redundant packages or overlays found on a fresh pass.

**Unnecessary abstractions / duplication**: the four `home.activation.*`
scripts (`fixQtStyle`, `fixGtkTheme`, `seedHyprlandConfig`,
`setSchemeHandlerDefaults`) share a similar *shape* (map a small shell-
snippet generator over a list, join, wrap in `entryAfter`) but differ
enough in actual mechanics (existence checks, key-patching vs. file-
creation vs. external-binary calls) that a shared helper would need enough
parameters to cover all four cases to be worth it — concluded that would
produce *less* clarity, not more. Kept as four small, independently-named,
independently-readable scripts, which is the idiomatic home-manager
pattern, not a code smell.

**Long-term maintainability**: the single most concrete, repeat-offending
issue across both audit passes is **README.md staleness** — it needed
fixing in the Nov 25 audit (Finding 1), needed fixing again in three more
places on 2026-12-01, and will keep drifting unless touched alongside the
relevant commit. Considered whether this warrants generating docs from the
Nix source instead of hand-maintaining prose; **concluded no** — that would
be a disproportionate structural fix for a personal config of this size,
where a periodic audit (the user's own established practice) catches drift
at acceptable cost. Named honestly as an accepted, ongoing limitation
rather than either "solved" or "needs tooling."

**Overall verdict on this question**: the prior pass's conclusion (no
CRITICAL/HIGH findings) holds up under renewed scrutiny — nothing found
this pass rises above MEDIUM. But the prior pass's confidence in F6
specifically ("confirmed... reaches both paths correctly") was **not**
earned at the time it was written; it was a plausible-sounding claim that
turned out to be checking the wrong option. The honest answer to "did the
audit establish good engineering or just working code" is: **mostly the
former, with one specific claim (F6's original "fix") that was actually
the latter — asserted as working without having traced it to the option
that actually mattered.** That gap is now closed.

---

## F. Findings summary (severity-classified)

| ID | Severity | Summary | Status |
|---|---|---|---|
| F5 | LOW | `vencord` overlay fully redundant (byte-identical to nixpkgs) | **Fixed this pass**, build-validated |
| F1–F4 | LOW/MEDIUM | README.md stale on GFXOFF, `follow_mouse`, Qt theming path, kdeconnect ports | **Fixed this pass** (see change-log) |
| F6 | MEDIUM→**RESOLVED** | `QT_QPA_PLATFORMTHEME` doesn't reach DMS's systemd env as intended | Root cause fully traced (qt.nix's `systemd.user.sessionVariables`, a separate option); confirmed via DMS's own QML source that the variable is unnecessary; comment corrected; no code/value change |
| F7 | MEDIUM→**RESOLVED** (for `user-config.lua`) | Seed-script copy-once guard too coarse | Implemented: `xdg.configFile` symlink replaces the copy-once seed for this one file; build-validated; the other 9 seeded files deliberately left unchanged (different, legitimate risk profile) |
| F8 | LOW | MangoHud removal commit has no stated rationale | Documented only — nothing to fix |
| F9 | — (positive) | 5 prior-UNRESOLVED items now resolved: Secure Boot, nix timers, Sober flatpak, mimeapps fix, follow_mouse refactor | Confirmed, no action needed |
| F10 | ALREADY OPTIMAL | Dux Shell/Hyprland-Lua architecture matches upstream's current direction | Confirmed via independent research, no action needed |

No CRITICAL or HIGH findings this pass. Consistent with the Nov 25 audit's
own conclusion: this configuration is in genuinely good shape; what surfaces
on a careful re-pass is refinement, not rescue. **Update, same-day follow-up
pass**: F6 and F7 are now resolved (F6 fully understood and confirmed to
need no code change; F7 fixed for the one file that actually needed it).
See F0/F0.1 above for the uncommitted-diff review and the critical
architectural re-evaluation performed in that same follow-up pass.

---

## G. Validation performed this pass

| Check | Result |
|---|---|
| `nix flake check --no-build` (before and after edits) | PASS both times |
| `nixos-rebuild build --flake .#nixos` (full closure, post vencord-overlay removal) | **Succeeded end-to-end**, new `result` produced, generation **not** switched |
| `systemctl --failed` / `--user --failed` | Both clean |
| `sbctl status` | Secure Boot enabled, enrolled, Setup Mode disabled |
| `systemctl list-timers` (nix-gc, nix-optimise) | Both fired successfully, next run on schedule |
| `flatpak list --app` | Sober confirmed installed |
| Live mimeapps.list, follow_mouse, GFXOFF cmdline, OZONE_WL env | All read directly from the running system, not inferred from config |

**Not run this pass, same reasoning as Nov 25**: no logout/reboot (would be
disruptive to do purely for an audit), no `nixos-rebuild switch` (rule 11 —
requires explicit approval, not given), no fresh re-fetch of the
`nur`/`nixpkgs#489021` qt6ct citation (unchanged since Nov 25, no new reason
to re-verify).

---

## G.1 Validation performed in the same-day follow-up pass

| Check | Result |
|---|---|
| `nix flake check --no-build` (after the `modules/hyprland.nix`/README edits) | PASS |
| `nixos-rebuild build --flake .#nixos` (full closure) | Succeeded; new `result` produced, generation **not** switched |
| Direct inspection of the built `home-manager-files` output | Confirmed `.config/hypr/dms/user-config.lua` is a symlink to the `userConfig` derivation, as intended |
| Source verification: `helium.nix` (NIXOS_OZONE_WL gating), `WallpaperColorsTab.qml` (QT theme check), `qt.nix`/`systemd.nix` (home-manager) | All read directly at the exact pinned revisions in use |
| `systemctl --failed` / `--user --failed` | Both clean, re-checked after all edits |

## Status classification for this pass's open items

- **Verified and resolved**: F6 (mechanism fully traced, confirmed
  unnecessary, comment corrected); F7 for `user-config.lua` (symlink
  implemented, build-validated); the two uncommitted diffs (both confirmed
  correct against upstream source).
- **Verified but intentionally unchanged**: `binds.lua`/`windowrules.lua`
  staying in the copy-once seed group (legitimate future-regeneration path);
  the imperative `set-environment` hook staying in place for
  `QT_QPA_PLATFORMTHEME_QT6`/`NIXOS_OZONE_WL` rather than moving to a
  declarative `systemd.user.sessionVariables` entry (real trade-off, not a
  defect); `dconf.settings` for `gtk-theme` (confirmed no competing writer).
- **Not fully validated**: the `user-config.lua` seed→symlink transition's
  actual activation-time behavior (backup-and-replace) — build-confirmed,
  not switch-confirmed.
- **Requiring the user's decision**: whether/when to run the actual
  `nixos-rebuild switch` that would both activate the vencord-overlay
  removal and the `user-config.lua` symlink fix, and exercise the
  not-yet-switch-tested transition; whether to commit the two previously-
  uncommitted files (confirmed correct, unchanged this pass).
- **Not reproducible / not independently re-tested this pass**: nothing new
  in this category — the one item from the original pass that fit it (the
  startup-ordering race) turned out not to be the actual mechanism at all,
  so it's removed rather than carried forward as still-unreproducible.

## H. Remaining limitations (honesty statement)

- ~~F6's root cause... is a reasoned hypothesis, not a proven mechanism~~ —
  **superseded**: the same-day follow-up pass traced this to an exact,
  confirmed source-level mechanism (home-manager's `qt.nix` module), not a
  race. See F6's UPDATE above.
- ~~F7's fix is proposed, not applied~~ — **superseded**: implemented and
  build-validated for `user-config.lua` in the follow-up pass. The
  activation-time transition (existing regular file → symlink) is still
  not switch-tested — see the status classification above.
- No visual/screenshot verification was performed (same gap the Nov 25 audit
  flagged for Qt-app cursor behavior and the Starship prompt's glyphs —
  still genuinely unverified, nothing changed that would resolve it).
- The two uncommitted files (`modules/hyprland.nix`, `extras/hyprland/dms/
  user-config.lua`) were left exactly as found — confirmed already live and
  working (§B), but committing them is the user's call, not made here.

## I. Final assessment

The six commits since Nov 25 are, on inspection, a healthy iteration cycle:
two clean experiment-and-revert cycles (gamescope, MangoHud) with real
hardware-level justification, two genuine architectural corrections (letting
DMS own `follow_mouse` and `mimeapps.list` instead of fighting its live
state — both now RUNTIME-confirmed to work), and one user-preference revert
(GFXOFF). Nothing in that history needed fixing. What this pass actually
found and fixed was documentation drift (README) and one piece of dead code
(the vencord overlay) that the repo's own prior self had already flagged for
removal once its precondition was met.

**UPDATE (same-day follow-up pass)**: both items left open at the end of
that pass are now resolved rather than merely documented. F6 turned out to
have a fully traceable, source-confirmed mechanism — not a timing race, but
a genuine gap in understanding home-manager's own option architecture
(`home.sessionVariables` and `systemd.user.sessionVariables` are unrelated
options; the first pass's comment claimed the fix "reaches both paths
correctly" without having actually traced that it didn't). That gap is now
closed, the claim corrected, and DMS's own source confirms the mismatch
never mattered functionally. F7 is now an implemented, build-validated fix
for the one file that genuinely needed it — and, as importantly, a
deliberate *non*-fix for two superficially-similar files that turned out to
have a materially different justification for staying as they are. A fresh,
explicitly adversarial re-read of the first pass's own conclusions
(requested, not optional) found the overall severity assessment holds
(nothing CRITICAL/HIGH), but surfaced that one specific "confirmed working"
claim was asserted, not actually earned — the kind of gap a second, more
skeptical pass exists to catch.
