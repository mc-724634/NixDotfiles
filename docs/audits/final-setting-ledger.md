# Setting ledger — delta since 2026-11-25

This is **not** a full ledger. `2026-11-25-setting-ledger.md` already has
complete, RUNTIME-verified entries for every hand-authored setting in the
repo as it stood at that commit; anything not listed below is unchanged
since then and that document remains the authoritative record for it. This
file covers only settings that were **added, removed, or changed** by the
six commits and two uncommitted files described in
`final-comprehensive-audit.md` §A — plus one settings-adjacent fix (the
`vencord` overlay removal) made during this pass.

Legend unchanged from the prior ledger: RUNTIME / GENERATED / EVAL / BUILD /
SOURCE / DOC / NONE.

---

## configuration.nix

### `boot.kernelParams`' `amdgpu.ppfeaturemask`
- **Nov 25 value**: `0xffff7fff` (GFXOFF forced off)
- **Current value**: `0xffffffff` (stock; GFXOFF enabled) — changed in
  `6da03f6`, **at the user's request**, not because the fix stopped working.
- **Verification**: RUNTIME — `/proc/cmdline` shows `0xffffffff` on the
  currently booted generation (370), confirming the revert is live, not just
  declared.
- **Supersedes**: the Nov 25 ledger's entry for this setting ("Keep, exactly
  as documented") — that assessment was correct for the system as it stood
  then; the setting itself has since changed.
- **Assessment**: Keep as-is (current, correct). If GFXOFF dmesg spam
  returns, `0xffff7fff` is the known-working alternative — now documented in
  README.md rather than only in git history.

### `vencord` overlay (configuration.nix, shared `blender-rocm`/`vencord` overlay block)
- **Nov 25 state**: present, hand-pinning Vencord 1.15.16 via `fetchFromGitHub`
  because nixpkgs 26.05 was still on 1.15.13.
- **Current state**: **removed**, this pass.
- **Reason**: the flake's pinned `nixpkgs` revision (`0dc498b...`,
  2026-11-22) already ships `vencord-1.15.16` built from the identical
  source hash (`sha256-aUJubLJpyLAZWiOezqFxPY6oVPgWVPQpajFqrJvrO9U=`) the
  overlay was hand-specifying. Not a version-string coincidence — a
  byte-for-byte match, confirmed by evaluating `inputs.nixpkgs.
  legacyPackages.x86_64-linux.vencord` directly (bypassing this repo's own
  overlay chain).
- **Verification**: BUILD — `nix build` of the vanilla package substituted
  from `cache.nixos.org` directly; a full `nixos-rebuild build` of the whole
  system (overlay removed) completed successfully, rebuilding
  `discord-1.0.159.drv` against it.
- **Assessment**: correctly removed. The overlay's own comment pre-authorized
  exactly this ("Drop this once the 26.05 branch picks up ≥1.15.16").

---

## home.nix

### `home.packages` — desktop-app set (image/text/PDF/video/audio)
- **Nov 25 value**: `ristretto`, `mousepad`, `xreader`, `celluloid` (XFCE/
  X-apps picks, chosen for "any GTK3 app that themes fine").
- **Current value** (`6da03f6`): `loupe`, `gnome-text-editor`, `papers`,
  `showtime`, `amberol` — GNOME GTK4/libadwaita apps, matching the earlier
  Nautilus switch rather than a toolkit-agnostic pick.
- **Documented trade-off** (in-repo comment, not independently re-verified
  this pass): Showtime is GStreamer-backed like old Totem, not mpv —
  narrower out-of-the-box codec/subtitle support than celluloid had. Flagged
  as a known, accepted trade-off, not re-tested against an actual
  problem file.
- **Verification**: BUILD only this pass (all five resolve and build as part
  of the full-closure `nixos-rebuild build` run); not individually launched.
- **Assessment**: Keep. Consistent with the toolkit-unification rationale
  already established for Nautilus.

### `xdg.mimeApps` → `home.activation.setSchemeHandlerDefaults`
- **Nov 25 value**: `xdg.mimeApps.defaultApplications`, a home-manager
  option that manages `~/.config/mimeapps.list` as a single symlinked file.
- **Intermediate state** (`6da03f6`): trimmed to drop browser/mail/archive
  entries that directly duplicated DMS's own Default Apps picker — but
  **still replaced the whole file** on every switch, since `xdg.mimeApps`
  has no partial/merge mode regardless of how few keys it declares.
- **Current value** (`c6c6ac1`): the option is gone entirely. Replaced with
  `home.activation.setSchemeHandlerDefaults`, a `config.lib.dag.entryAfter
  [ "writeBoundary" ]` activation script that calls `${pkgs.xdg-utils}/bin/
  xdg-mime default <desktop> <mime>` for the same 5 scheme handlers DMS has
  no picker for (`discord`, `heroic`, `tg`, `tonsite`, `claude-cli`) —
  editing the file in place instead of replacing it, the same mechanism DMS
  itself uses.
- **Verification**: RUNTIME, this pass — read the live `~/.config/
  mimeapps.list` directly. All 5 Nix-managed handlers are present in
  `[Default Applications]`; DMS's own extensive picks (Helium, Papers,
  Loupe, Nautilus, dms-open) sit alongside them with zero contradiction.
  The file is genuinely being co-edited by both writers now, not
  periodically clobbered by one.
- **Supersedes**: the Nov 25 ledger's entire `xdg.mimeApps.
  defaultApplications` entry (home.nix section).
- **Assessment**: Keep. This is the correct fix for the class of problem —
  confirmed working, not just plausible.

---

## modules/hyprland.nix

### `home.sessionVariables.NIXOS_OZONE_WL`
- **State**: new, **uncommitted** (working-tree diff, not yet in git
  history).
- **Value**: `"1"`.
- **Purpose** (per in-repo comment): without it, Helium's Ozone/Electron
  wrapper never adds `--ozone-platform-hint=auto`, so it runs as an XWayland
  client; Hyprland's XWayland↔native-Wayland drag-and-drop bridging is weak
  enough that drags from an XWayland browser onto a native-Wayland window
  (e.g. Ghostty) silently fail.
- **Verification**: RUNTIME, this pass — `NIXOS_OZONE_WL=1` confirmed present
  in DMS's own live process environment (`/proc/<MainPID>/environ`),
  proving this uncommitted change is not just sitting in the working tree
  but has already been built and switched into the currently-running
  generation (370, built 2026-11-30 23:47).
- **Assessment**: Keep; working as intended. Committing it is the user's
  call (left untouched this pass, per the standing rule to preserve
  in-progress uncommitted work).

---

## extras/hyprland/dms/user-config.lua

### `follow_mouse` hardcode — **removed**
- **Nov 25 value**: `hl.config({ input = { follow_mouse = 1 } })`, hardcoded,
  described in the ledger as correctly winning via `require()` ordering.
- **Current value**: the line is gone (`32319a3`). DMS's own Settings UI
  toggle (which writes `dms/input.lua`, loaded *before* `user-config.lua`)
  is now the sole owner — the hardcode was silently re-asserting itself over
  that toggle on every Hyprland reload, which is exactly the class of
  problem already seen and fixed for `mimeapps.list`.
- **Verification**: RUNTIME, this pass — `hyprctl getoption
  input:follow_mouse` → `1`; live `dms/input.lua` shows `follow_mouse = 1`
  written by DMS itself (file header: "Auto-generated by DMS — do not edit
  manually"). Same end behavior, now DMS-owned instead of Nix-enforced.
- **Supersedes**: the Nov 25 ledger's `hl.config({ input = { follow_mouse =
  1 } })` entry.
- **Assessment**: Keep removed. Confirmed correct, not just plausible.

### `hl.env("NIXOS_OZONE_WL", "1")` and the `hyprland.start` `set-environment` hook's third assignment
- **State**: new, **uncommitted**. See `modules/hyprland.nix` entry above
  for the home-manager side; this is the Hyprland-Lua side of the same fix
  (a plain top-level `hl.env()` call reaching Hyprland-direct children, plus
  appending `NIXOS_OZONE_WL=1` to the existing `systemctl --user
  set-environment` call for the systemd-service path).
- **Verification**: RUNTIME — see `final-comprehensive-audit.md` §B; both
  paths confirmed reaching their targets live.
- **Note**: this same hook's *first* assignment (`QT_QPA_PLATFORMTHEME=
  qt6ct`) does **not** currently reach DMS's live environment correctly —
  see Finding F6 in the comprehensive audit. Not a regression caused by this
  diff (the hook already existed before this change; this diff only added a
  third assignment to the same call) — flagged there, not here, since it's
  not a property of the new line itself.

---

## modules/hyprland.nix (same-day follow-up pass)

### `xdg.configFile."hypr/dms/user-config.lua"` — **new**, replaces a `seedHyprlandConfig` entry
- **Previous mechanism**: copy-once activation script (`install -m 600`,
  guarded by `if [ ! -e ... ]`) — same mechanism as the 10 other seeded
  Hyprland/DMS Lua files.
- **Current mechanism**: `xdg.configFile."hypr/dms/user-config.lua".source
  = userConfig;` — an ordinary home-manager declarative symlink into the
  Nix store, always in sync, no custom activation logic.
- **Why this file specifically**: confirmed via full-source grep of the
  `dux-shell` flake input (Go backend, QML frontend, plugin docs) that
  nothing anywhere references this filename — unlike its 10 former
  siblings, nothing ever live-edits it, so nothing needs it to stay a
  writable regular file.
- **Verification**: BUILD — inspected the built `home-manager-files`
  output directly; `.config/hypr/dms/user-config.lua` resolves to the
  `userConfig` `runCommand` derivation (the `@hyprpolkitagent@`-substituted
  one), exactly as intended. **Not** verified by an actual `nixos-rebuild
  switch` — the one-time transition from the old regular file to this
  symlink (handled by home-manager's existing `backupFileExtension`) was
  not exercised live this pass.
- **Assessment**: correct fix for a confirmed, evidenced gap (see
  `final-comprehensive-audit.md` Finding F7's update). The other 9 seeded
  files were deliberately NOT converted — `binds.lua`/`windowrules.lua`
  specifically have a documented legitimate reason (a future manual
  `dms setup`/`deploy` re-run) to stay writable, that this file doesn't
  share.

### `home.sessionVariables` comment — corrected, no value change
- **What changed**: the comment above this block previously claimed
  `lib.mkForce "qt6ct"` "reaches both paths correctly" for
  `QT_QPA_PLATFORMTHEME`. This was checked and found incorrect — traced to
  source (home-manager's `qt.nix`/`systemd.nix`) and rewritten to describe
  the actual mechanism: `home.sessionVariables` and
  `systemd.user.sessionVariables` are separate options, and only the
  former is touched here. See `final-comprehensive-audit.md` Finding F6.
- **Values unchanged**: `QT_QPA_PLATFORMTHEME = lib.mkForce "qt6ct";`,
  `QT_QPA_PLATFORMTHEME_QT6 = "qt6ct";`, `NIXOS_OZONE_WL = "1";` are all
  exactly as they were — confirmed, via DMS's own source, that no value
  change is needed here (the bare variable not reaching DMS as `qt6ct` has
  no actual effect on anything DMS checks).

---

## README.md (documentation — same-day follow-up pass, additional change)

New bullet added under "Notes": a plain-language map of the four separate
environment-variable propagation mechanisms in this config and which
audience each one reaches, directly motivated by Finding F6 having existed
in the first place. See `final-change-log.md` for the full text.

---

## README.md (documentation, fixed previous pass — not a behavioral setting, listed for completeness)

Four stale passages corrected to match current repo state: the GFXOFF
description (was describing the pre-revert state), the `follow_mouse`
mention in the "lives in `user-config.lua`" list (no longer true), the Qt
theming paragraph (never mentioned the systemd-service env path at all), and
the valent/kdeconnect port-range phrasing (the Nov 25 ledger already flagged
this as imprecise but it was never applied). One addition: a new bullet
documenting the `xdg.mimeApps`-can't-coexist-with-DMS lesson, matching the
file's existing convention of recording hard-won narrow facts. Full text in
`final-change-log.md`.
