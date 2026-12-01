# Change log

Three sections, chronological. **§0** is a same-day follow-up pass (still
2026-12-01) that resolved the two items §1 had left open. **§1** is the
first audit pass's own changes — what was made, why, and how each was
validated. **§2** is a reference summary of the six commits + two
uncommitted files that landed between the Nov 25 audit and §1, included
because the brief asks for "every meaningful modification" and those were
never written up anywhere outside raw commit messages.

---

## §0 — Follow-up pass: resolving F6 and F7 (2026-12-01, same day)

### 0.1 Corrected the `QT_QPA_PLATFORMTHEME` comment in `modules/hyprland.nix`
- **What changed**: rewrote the comment above `home.sessionVariables` that
  previously claimed `lib.mkForce "qt6ct"` "reaches both paths correctly."
  No value changed.
- **Why**: that claim was checked and found incorrect. Traced via
  home-manager's own `modules/qt.nix`/`modules/systemd.nix` source (read at
  the exact pinned revision): `qt.platformTheme.name = "qtct"` has a side
  effect of populating a *separate* option, `systemd.user.sessionVariables`,
  with `QT_QPA_PLATFORMTHEME = "qt5ct"` — which compiles to
  `~/.config/environment.d/10-home-manager.conf`, read once by systemd
  --user at its own startup. `lib.mkForce` on `home.sessionVariables`
  cannot touch that separate option, so it was never going to "reach" DMS
  the way the comment claimed, regardless of timing.
- **Why no value was changed**: also traced DMS's own source
  (`WallpaperColorsTab.qml` in the pinned `dux-shell` input) for the exact
  check it runs. It accepts `QT_QPA_PLATFORMTHEME_QT6 == "qt6ct"` alone as
  sufficient (one branch of an OR) — which is already true and unaffected
  by any of this — so the bare variable's value has no effect on DMS.
  Adding a second override (`systemd.user.sessionVariables.
  QT_QPA_PLATFORMTHEME = mkForce "qt6ct"`) was considered and rejected as
  an unnecessary workaround for a problem that doesn't exist.
- **Validated**: `nix flake check` and a full `nixos-rebuild build` both
  passed with the new comment in place (comment-only change, but validated
  alongside 0.2 below in the same build).

### 0.2 Moved `user-config.lua` from the copy-once seed to a declarative symlink
- **Files**: `modules/hyprland.nix`
- **What changed**: removed `{ dest = "hypr/dms/user-config.lua"; src =
  userConfig; }` from `seedHyprlandConfig`'s `seeds` list; added
  `xdg.configFile."hypr/dms/user-config.lua".source = userConfig;` as a
  separate, ordinary home-manager-managed symlink.
- **Why**: confirmed via a full grep of the `dux-shell` flake input's
  entire source tree that nothing anywhere references this filename —
  unlike the other 10 seeded Lua files, nothing live-edits it, so the
  copy-once guard (which exists specifically to avoid clobbering live
  edits) was solving a problem this file doesn't have, while creating a
  real one: editing the repo's copy had no effect on the live system
  without manually deleting the stale copy first.
- **Problem it solves**: repository edits to `user-config.lua` now deploy
  on every `nixos-rebuild switch`, automatically, with no manual
  intervention — closing the gap that produced a cluster of 8 rebuilds in
  4 minutes on 2026-11-30 (per `final-comprehensive-audit.md` §B).
- **Validated**: `nix flake check` passed; a full `nixos-rebuild build`
  succeeded; directly inspected the built `home-manager-files` output and
  confirmed the symlink resolves to the `userConfig` derivation. **Not**
  validated: the actual activation-time transition from the pre-existing
  regular file to this symlink (requires a real `switch`, not run this
  pass — home-manager's existing `backupFileExtension` setting is expected
  to handle it cleanly, but this is stated as an expectation, not an
  observed result).
- **Deliberately not extended** to the other 9 seeded files, in particular
  `binds.lua`/`windowrules.lua` (which show no live-edit evidence either,
  but have a documented, legitimate reason — a future manual `dms setup`/
  `deploy` re-run — to stay as regular, writable files).

### 0.3 Added an environment-variable-propagation map to README.md
- **What changed**: one new bullet under "Notes" enumerating the four
  separate mechanisms by which an environment variable can reach different
  parts of this system, and which audience each one reaches.
- **Why**: directly motivated by 0.1 above — this exact confusion (which
  option reaches which consumer) is what produced the now-corrected
  `QT_QPA_PLATFORMTHEME` comment in the first place. Recorded once,
  prominently, so the next variable added to this config is placed with
  the full picture in view.
- **Validated**: documentation-only, no build risk.

### 0.4 Reviewed (not modified) the two uncommitted diffs
- Both `modules/hyprland.nix`'s and `user-config.lua`'s `NIXOS_OZONE_WL`
  additions were independently re-verified against upstream source this
  pass (`helium.nix`'s actual flag-gating logic, read directly — matches
  the in-repo comment's claim word for word) and found correct, necessary,
  and architecturally consistent with the existing three-layer pattern
  already used for `QT_QPA_PLATFORMTHEME_QT6`. No changes made.

---

## §1 — Changes made in the first pass (2026-12-01)

### 1.1 Removed the now-redundant `vencord` overlay
- **File**: `configuration.nix`
- **What changed**: deleted the `vencord = prev.vencord.overrideAttrs (...)`
  block (24 lines) from inside the shared `blender-rocm`/`vencord` overlay
  function. `blender-rocm` itself was untouched.
- **Why**: the overlay existed to hand-patch Vencord to 1.15.16 because
  nixpkgs 26.05 was pinned to 1.15.13 at the time it was written. The
  flake's currently-pinned `nixpkgs` revision (locked since at least
  `6da03f6`, dated 2026-11-22) already ships `vencord-1.15.16` built from
  the exact same source hash the overlay was specifying — confirmed by
  evaluating `inputs.nixpkgs.legacyPackages.x86_64-linux.vencord` directly,
  independent of this repo's own overlay chain.
- **Problem it solves**: removes dead code / needless overlay-evaluation
  cost and a future maintenance trap (the overlay would have silently kept
  "fixing" a package that no longer needed fixing, and could have masked a
  real future nixpkgs regression by always overriding it).
- **Validated**: `nix build` of the vanilla nixpkgs package (pre-existing on
  `cache.nixos.org`, confirming it's a real, already-built, cache-served
  package — zero build risk); `nix flake check --no-build` passed after the
  edit; a full `nixos-rebuild build --flake .#nixos` completed successfully,
  rebuilding `discord-1.0.159.drv` against it. **Not switched** — the
  running generation (370) is untouched; the new closure only exists as a
  build result pending the user's own `nixos-rebuild switch`.

### 1.2 Fixed four stale/imprecise passages in README.md
- **File**: `README.md`
- **What changed**:
  1. Removed `follow_mouse` from the list of things living in
     `dms/user-config.lua` (it was removed from that file by `32319a3`,
     four days before this pass; DMS's own Settings UI now owns it
     exclusively).
  2. Extended the Qt-theming paragraph to mention the systemd-user-service
     propagation path (the `systemctl --user set-environment` hook) — it
     previously described only the Hyprland-direct-child path via `hl.env()`
     as if that were the whole story.
  3. Rewrote the GFXOFF bullet to describe the current, reverted state
     (`0xffffffff`, stock) instead of the pre-`6da03f6` state
     (`0xffff7fff`, forced off) it was still describing.
  4. Tightened the valent/kdeconnect port-range claim to the actually-
     observed live ports (1716/1717), per the Nov 25 ledger's own refinement
     of this exact line, which was flagged there but never applied.
  5. *(Addition, not a correction)* added a bullet documenting the
     `xdg.mimeApps`-can't-coexist-with-DMS lesson from `c6c6ac1`, matching
     this file's existing convention of recording hard-won narrow facts
     (it sits next to the PipeWire x11-bell and GFXOFF bullets).
- **Why**: all four corrected passages described states that had been
  overtaken by commits the README was never revisited for — the same class
  of defect the Nov 25 audit's Finding 1 fixed once already, recurring
  because nothing re-checks documentation against new commits automatically.
- **Problem it solves**: a reader of README.md following any of these four
  points would reach an incorrect conclusion about current system behavior.
- **Validated**: documentation-only; no build/eval risk. Cross-checked each
  corrected claim against the same live evidence used in
  `final-comprehensive-audit.md` §B (not just against the newer commit's
  own commit message).

---

## §2 — Reference: what landed between the Nov 25 audit and this pass

Not this pass's work — summarized here because it was otherwise only
documented in commit messages, and the brief asks for a durable record.

| # | Commit(s) | Date | What | Why (condensed from the commit message) |
|---|---|---|---|---|
| 1 | `6da03f6` | 11-25 | Revert GFXOFF fix; trim `xdg.mimeApps`; swap 4 GTK3/XFCE apps for 5 GNOME GTK4 apps | GFXOFF: user preference, not a bug. mimeApps: DMS's own picker was being silently reverted on every switch. Apps: match the already-decided Nautilus/GTK4-first direction instead of "any GTK3 app that themes fine" |
| 2 | `9b50da1`→`723690e` | 11-28 | Add gamescope for Proton/Steam HDR, fix its Steam-FHS-sandbox reachability, then remove it entirely | Decoded both monitors' EDIDs directly: neither has real HDR10/PQ support, so gamescope's HDR bridge had nothing to switch into - confirmed no in-game effect |
| 3 | `89ef326`→`29e9577` | 11-28 | Add MangoHud (+ same FHS-sandbox fix), then remove it | Removal commit gives no rationale (the one gap in an otherwise well-documented history - see F8) |
| 4 | `32319a3` | 11-29 | Remove hardcoded `follow_mouse=1` from `user-config.lua` | DMS's own Settings UI toggle writes `dms/input.lua`, loaded *before* `user-config.lua` - the hardcode was silently overriding that toggle on every reload |
| 5 | `c6c6ac1` | 11-29 | Replace `xdg.mimeApps.defaultApplications` with `home.activation.setSchemeHandlerDefaults` (`xdg-mime default` calls) | Even the trimmed `xdg.mimeApps` from #1 still replaced the whole `mimeapps.list` file every switch, wiping DMS's live picks - needed an edit-in-place mechanism instead |
| 6 | *(uncommitted)* | mtime ~11-30 | Add `NIXOS_OZONE_WL=1` in `home.sessionVariables` and `user-config.lua` | Fixes Helium (Ozone/Electron) drag-and-drop onto native-Wayland windows (e.g. Ghostty), which silently failed - Hyprland's XWayland↔native-Wayland DnD bridging doesn't work without the Electron wrapper picking the native-Wayland path |

All six/eight were independently re-verified live this pass (not just
read from the diff) — see `final-comprehensive-audit.md` §A/§B for the
runtime evidence behind each "why" claim above.
