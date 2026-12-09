# Setting ledger — delta since 2026-12-01

Not a full ledger — `2026-11-25-setting-ledger.md` plus
`final-setting-ledger.md` already cover every hand-authored setting as of
Dec 1; anything not listed below is unchanged since then. This covers only
settings added, removed, or changed by the thirteen commits and one
uncommitted file described in `2026-12-09-comprehensive-audit.md` §A,
plus the sudoers fix made during this pass.

Legend unchanged: RUNTIME / GENERATED / EVAL / BUILD / SOURCE / DOC / NONE.

---

## configuration.nix

### `boot.kernelParams` — `amd_iommu=on`, `iommu=pt` (new, `34d28f2`)
- **Purpose**: IOMMU passthrough mode for VM device passthrough work,
  alongside the already-enabled `virtualisation.libvirtd`.
- **Verification**: RUNTIME — `/proc/cmdline` has both params;
  `/sys/kernel/iommu_groups` has 16 groups, proving real initialization,
  not a hardware no-op.
- **Assessment**: Keep. Confirmed active, consistent with existing VM
  tooling.

### `security.sudo.extraRules` (`548aeb9`/`2bbf8bb`, **tightened this pass**, **6 rules re-added same day**)
- **Nov-era state**: n/a, new this period.
- **Dec 4 state**: included `find`/`cat`/`ls`/`install` rules with a
  trailing wildcard in argument position against `/mnt/cachyos-{root,esp}`.
- **First edit this pass**: those twelve rules removed outright; the three
  `openssl x509 ... -noout` rules tightened to drop their trailing
  wildcard. `mount`/`umount` (fixed device+mountpoint, no wildcard) and the
  `sbctl`/`bootctl`/`efibootmgr` rules (no wildcard) left unchanged.
- **Second edit, same day**: 6 `install -D -m {0400,0444} <exact-src>
  <exact-dst>` rules added back for the db/PK/KEK key-sync, with **both**
  source and destination as fixed strings (no wildcard in either position,
  unlike the originals). Destination confirmed by mounting
  `/mnt/cachyos-root` read-only and reading the real `sbctl` layout there,
  not recalled from memory.
- **Verification**: SOURCE — sudo 1.9.17p2's own `sudoers(5)` manual
  confirms argument-position wildcards match `/` (only the command's own
  path is protected from crossing `/`), and that `*` matches embedded
  whitespace, enabling `find ... -exec` escalation. RUNTIME — `sudo -n -l`
  showed the vulnerable rules live and matching exactly what was in
  `configuration.nix`, both before the first edit and (still, pending a
  switch) after both edits. RUNTIME — destination-symlink substitution
  tested directly against this system's actual coreutils `install` (safe:
  unlinks and recreates, doesn't follow); source/destination tree ownership
  confirmed `root:root`/not-writable-by-`mc` via `stat`/`test -w`; zero
  existing symlinks found in the destination tree. BUILD — `nixos-rebuild
  build` succeeded after each edit; the second edit rebuilt only the
  sudoers-chain derivations, nothing else in the closure.
- **Assessment**: Both edits correct. **Not yet live** — requires
  `nixos-rebuild switch`. The `cat`/`ls`/`find` browsing rules were
  deliberately not restored (no fixed path to pin for open-ended browsing);
  password-gated sudo remains fully available for that use case.

### `environment.systemPackages` — `smartmontools` (new, `c561ada`)
- **Purpose**: `smartctl`, consumed by DMS's disk-health monitoring widget.
- **Verification**: NONE this pass (package presence implied by successful
  build; DMS's own widget behavior not interactively exercised).
- **Assessment**: Keep.

---

## home.nix

### `home.packages` — `gnome-boxes` (new, `52a9af6`)
- **Purpose**: GTK4/libadwaita libvirt frontend, same toolkit reasoning as
  the existing Nautilus/Loupe/etc. picks. `virtualisation.libvirtd` was
  already enabled.
- **Verification**: NONE this pass (not launched).
- **Assessment**: Keep.

### `home.packages` — `bottles` (added via `pkgsUnstable.bottles.override`
in `52a9af6`, **removed entirely** in `443d1ca`, one day later)
- **Verification**: RUNTIME — confirmed zero residue anywhere
  (`~/.var/app/com.usebottles.bottles` absent, no config dir, no
  `.desktop` entry).
- **Assessment**: **Open question for the user** — see main audit §I.1.
  The removal commit only explains dropping the now-unneeded
  `nixpkgs-unstable` input, not dropping the application itself.

### `home.packages` — `gh` (new, `53f20b6`)
- Already covered by [[gh_credential_helper_fragility]] — makes the
  package a permanent, GC-protected part of the profile instead of
  ad-hoc. No new finding.

### `pkgsUnstable` let-binding + `nixpkgs-unstable` input (added `52a9af6`,
removed `443d1ca`)
- **Verification**: BUILD/SOURCE — `git show` on both commits confirms a
  clean add-then-remove with no stray references left (`grep -rn
  "pkgsUnstable\|nixpkgs-unstable"` across tracked files: only the
  unrelated `bedrock-on-linux` input's own comment mentioning
  "nixos-unstable" in prose, and `flake.lock`'s own historical entry for
  the *other*, still-active `bedrock-on-linux` git-ref input which happens
  to also track unstable — not a leftover of this one).
- **Assessment**: Clean, no finding.

### `programs.spicetify` (static Catppuccin theme) — **removed**, `catppuccinVencordTheme` derivation — **removed** (`443d1ca`, follow-up cleanup in `0def35c`)
- Superseded entirely by `modules/spotify-theme.nix` (next section).
  `0def35c` cleaned up a derivation `443d1ca`'s own refactor left
  orphaned (defined but no longer referenced) — confirmed via direct read
  that current `home.nix` has neither the old usage nor the derivation.
- **Assessment**: Clean, no finding.

---

## modules/spotify-theme.nix (new file, `443d1ca` + `52d621d` + uncommitted)

Full module, not a line-by-line ledger (161 lines, internally cohesive,
all serving one feature) — see main audit §C.1 for the complete trace and
runtime verification. Settings worth calling out individually:

### `cdpPort = 36283`
- **Purpose**: fixed Chrome DevTools Protocol port for the live color-push
  mechanism; picked to avoid colliding with the common 9222 default other
  tools expect. Must stay in sync with `sync-colors.py`'s
  `SPOTIFY_CDP_PORT` env var (it is — both default to 36283, and the
  activation script/systemd service both also pass it explicitly).
- **Verification**: RUNTIME — confirmed the writable Spotify copy's
  `.desktop` entry launches with `--remote-debugging-port=36283`, and
  `sync-colors.py` successfully reached it (§C.1).
- **Known, accepted trade-off**: a standing local-only (127.0.0.1) debug
  surface while Spotify runs. Documented in the module's own header,
  reviewed and agreed with this pass — see main audit §C.1.

### `systemd.user.services.dank-spicetify-sync` / `systemd.user.paths.dank-spicetify-sync`
- **Purpose**: oneshot service, triggered by a path unit watching
  `~/.config/gtk-4.0/dank-colors.css` for changes (i.e. every DMS wallpaper/
  accent change), regenerating Spotify's colors.
- **Verification**: RUNTIME — path unit `enabled`/`active (waiting)`;
  service's last run `status=0/SUCCESS`, triggered by the path unit 17
  minutes prior to this check. Confirmed firing on a real system, not
  just correctly declared.
- **Assessment**: Keep. Working as intended.

### `home.activation.refreshSpotifyWritableCopy`
- **Purpose**: rsyncs a fresh writable Spotify copy on every switch,
  patches its wrapper's hardcoded store-path exec line, clears
  `~/.local/state/spicetify` so spicetify-cli's own update-detection
  doesn't think the (now-different) copy is already backed up, then runs
  `spicetify -n backup apply`.
- **Uncommitted change, reviewed this pass**: `-n` flag added to the
  `spicetify backup apply` call. **Correct and narrow** — spicetify's own
  CLI relaunches Spotify by default after this command, which is wrong for
  an activation script that runs on every `nixos-rebuild switch` regardless
  of whether Spotify should be open right now. `-n` suppresses exactly
  that. Left exactly as found (preserving in-progress uncommitted work).
- **Verification**: RUNTIME — the writable copy's wrapper exec line and
  all Spicetify-managed files were confirmed correctly patched/present
  this pass (§C.1), which only happens if this activation script actually
  ran successfully.
- **Assessment**: Keep.

---

## extras/spicetify/sync-colors.py (new file, `443d1ca`/`52d621d`)

Not a per-line ledger (Python script, internally cohesive) — see main
audit §C.1. One security-relevant detail checked explicitly this pass:
every value interpolated into the JS expression pushed over CDP
(`push_live()`) originates from either a regex-captured 6-hex-digit GTK
color (`[0-9a-fA-F]{6}`) or an `int()`-roundtripped RGB triple from the KDE
color scheme file — there is no path for arbitrary content to reach the
`Runtime.evaluate` call. **Assessment**: reviewed, no injection risk
beyond the already-accepted local-debug-port exposure.

---

## extras/hyprland/scripts/hypr-ws-switch.sh (new file, `85dc223`)

- **Purpose/verification**: see main audit §C.2 for the full trace,
  including the Hyprland 0.55 Lua-dispatch syntax gotcha this script
  correctly works around (confirmed consistent with `hl.dsp.*` calls used
  identically elsewhere in this repo's vendored Lua).
- Deployed via `home.file.".local/bin/hypr-ws-switch"` with
  `executable = true` — confirmed live as a symlink into
  `home-manager-files`, with the pre-existing regular-file copy correctly
  backed up to `.backup` by home-manager's own `backupFileExtension`
  mechanism (byte-identical diff, confirmed safe to delete — see audit §H).
- **Assessment**: Keep. Working as intended.

---

## extras/hyprland/dms/user-config.lua (changed, `85dc223`)

### Workspace rules loop (new)
```lua
for i = 1, 10 do
  hl.workspace_rule({ workspace = tostring(i), monitor = "DP-1", persistent = (i == 1), default = (i == 1) })
  hl.workspace_rule({ workspace = tostring(i + 10), monitor = "HDMI-A-1", persistent = (i == 1), default = (i == 1) })
end
```
- See main audit §C.2 for the full `persistent`/`default` scoping
  rationale (tested both ways, confirmed the narrower scoping is correct).
- **Assessment**: Keep.

### `follow_mouse` comment (unchanged value, comment already accurate from Nov 29's `32319a3` — no new change this pass, listed only because the file changed for the workspace-rule addition above and this pass re-read the whole file)

---

## extras/hyprland/dms/binds-user.lua (changed, `85dc223`)

### `SUPER+1`..`SUPER+0`, `SUPER+SHIFT+1`..`SUPER+SHIFT+0` (new, 20 binds)
- Replace the stock `binds.lua` defaults (plain `workspace N`, no monitor
  awareness) with calls to `/home/mc/.local/bin/hypr-ws-switch`. Adds
  `SUPER+0`/`SUPER+SHIFT+0` for workspace 10, which the stock set never
  bound at all.
- **Verification**: SOURCE — cross-checked against `binds.lua`'s actual
  default bindings for 1-9 (confirmed real overrides, not no-ops, unlike
  three pre-existing unrelated dead `hl.unbind()` calls elsewhere in this
  same file — those are unchanged from the Dec 1 ledger's Finding 2 and
  not re-litigated here).
- **Hardcoded absolute path** — considered and deliberately not changed;
  see main audit §C.2.
- **Assessment**: Keep.
