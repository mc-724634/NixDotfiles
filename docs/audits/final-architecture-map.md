# Architecture map — updated 2026-12-01

Updates `2026-11-25-phase4-audit.md` §J's interaction diagram where it's
gone stale, and adds two diagrams that document didn't need yet (the
Dux Shell upstream lineage, and the full `QT_QPA_PLATFORMTHEME` propagation
picture now that a fourth layer and a confirmed discrepancy exist). Anything
not redrawn here is unchanged from the Nov 25 map.

---

## 1. Flake → system assembly (unchanged structurally; noted where a node's content changed)

```
flake.nix (inputs) ──> configuration.nix ──> hardware-configuration.nix (filesystems, CPU microcode)
                     │                   └─> modules/* via home-manager.users.mc = home.nix
                     │
                     ├─ nixpkgs.overlays:
                     │    helium-flake.overlays.default ─────────────> programs.helium.enable
                     │    (blender-rocm overlay)  [vencord sub-override REMOVED 2026-12-01 -
                     │                             nixpkgs' own vencord-1.15.16 is now identical]
                     │    (qt6ct NUR overlay) ──> kdePackages.qt6ct (patched) ──> qt.platformTheme.name="qtct"
                     │
                     ├─ programs.hyprland(.withUWSM) ──> start-hyprland ──> UWSM finalize ──> systemd --user environment
                     │                                                                              │
                     ├─ programs.dank-material-shell(.systemd.enable) ──> dms.service ───────────────┘
                     │        (inherits QT_QPA_PLATFORMTHEME_QT6 + NIXOS_OZONE_WL correctly;
                     │         QT_QPA_PLATFORMTHEME does NOT - see §3 below, Finding F6)
                     │
                     ├─ modules/hyprland.nix xdg.configFile ──> ~/.config/hypr/dms/user-config.lua
                     │        (symlink, always in sync - UPDATED 2026-12-01, was a one-time seed;
                     │         the only one of 11 Lua files safe to manage this way - confirmed via
                     │         full dux-shell source grep that nothing else ever writes to it)
                     │
                     └─ modules/hyprland.nix seedHyprlandConfig ──> ~/.config/hypr/* (remaining 10 files, one-time seed each)
                                                                          │
                            hyprland.lua (inline gaps=5/rounding=12, DEAD - unchanged since Nov 25) ─┤
                            require("dms.layout") (gaps=4/rounding=16, WINS) ─────────────────────────┤── compositor live state
                            require("dms.user-config") ───────────────────────────────────────────────┘
                                 follow_mouse override: REMOVED 2026-12-01 (was here, now DMS/input.lua-owned)
                                 NIXOS_OZONE_WL: ADDED (uncommitted) - both hl.env() and the set-environment hook

GTK3/4 / mimeapps.list:
  xdg.mimeApps.defaultApplications: REMOVED 2026-12-01 (c6c6ac1)
  ──> home.activation.setSchemeHandlerDefaults (xdg-mime default, 5 scheme handlers)
  ──> ~/.config/mimeapps.list  [co-edited in place alongside DMS's own writes - confirmed live, no clobbering]
```

---

## 2. Dux Shell upstream lineage (new this pass — independently verified, not just read from in-repo comments)

```
AvengeMedia / danklinux (GitHub org)          duxlabs-dev (GitHub org)
   "DankMaterialShell" (DMS)     ──rebrand──>     "Dux Shell"
   dankcalendar                                   dux-calendar
   dgop                                           dux-gop
   dank-greeter                                   dux-greeter
   DMS 1.5 "The Wolverine"  (Lua-generated Hyprland config introduced)
   DMS 2.0 "Heisenberg"     (2026-10-20, rebrand announced)
   DMS/Dux Shell 2.1 "Stormborn" (2026-11-04, hyprland.conf support DROPPED -
                                  Lua-only from here on, requires Hyprland >=0.55)
        │
        └─> this repo's `dux-shell` flake input, pinned rev 98a936d... (post-2.1)
             consumed as its OWN flake outputs (module+package versioned together),
             deliberately NOT via nixpkgs' bundled `programs.dms-shell` (pins 1.4.6,
             far behind) - this repo's own flake.nix comment, independently confirmed
             accurate against the upstream release history above.

The `hl.*` Lua namespace (hl.env, hl.config, hl.on, hl.bind, hl.unbind,
hl.workspace_rule, hl.window_rule, hl.layer_rule, hl.exec_cmd, hl.version)
belongs to HYPRLAND ITSELF - its own native scripting API, confirmed via
wiki.hypr.land's "Lua utilities" page and a dedicated community API
reference (alejandrominaya.github.io/hyprland-lua-docs). Dux Shell's
`dms setup` tool is a generator that targets that real upstream surface; it
is not a bespoke Dux-specific config language. This repo vendors the
generator's *output*, not a third-party DSL.
```

---

## 3. `QT_QPA_PLATFORMTHEME` propagation — all four layers, with the confirmed gap marked

The Nov 25 map described three competing writers and called the layering
deliberate and correct. A fourth layer existed even then
(`environment.d`, populated by home-manager's own `qt.platformTheme` module
logic, independent of `home.sessionVariables`) but wasn't drawn. Drawing all
four now, because the gap between layers 3 and 4 is exactly where Finding
F6 lives:

```
Layer 1 - home-manager's qt.platformTheme.name="qtct" (modules/hyprland.nix)
          writes ~/.config/environment.d/10-home-manager.conf directly:
              QT_QPA_PLATFORMTHEME=qt5ct   (no QT6 variant, no OZONE_WL line at all)
          Read ONCE by systemd --user at ITS OWN startup. Not re-read later.
              │
              ▼
Layer 2 - home.sessionVariables (modules/hyprland.nix), via lib.mkForce:
              QT_QPA_PLATFORMTHEME = mkForce "qt6ct"
              QT_QPA_PLATFORMTHEME_QT6 = "qt6ct"
              NIXOS_OZONE_WL = "1"
          Reaches login-shell env (confirmed: fish sees qt6ct). Does NOT
          appear to reach systemd --user's environment.d at all - no
          mkForce'd value for the bare variable shows up there (Layer 1's
          qt5ct is what's actually in that file, unmodified).
              │
              ▼
Layer 3 - hyprland.lua's own DMS_STARTUP block (DMS-vendored, re-applies on
          every Hyprland reload, not just startup):
              hl.env("QT_QPA_PLATFORMTHEME", "gtk3")
              hl.env("QT_QPA_PLATFORMTHEME_QT6", "gtk3")
          Overridden by Layer 4 below for every process HYPRLAND SPAWNS
          DIRECTLY ONLY. Does not touch systemd --user's table at all.
              │
              ▼
Layer 4 - user-config.lua (hand-authored, loads last in the require chain):
    (a) hl.env() calls, firing on every reload, reaching Hyprland-direct
        children only:
              hl.env("QT_QPA_PLATFORMTHEME", "qt5ct")       <- deliberately
              hl.env("QT_QPA_PLATFORMTHEME_QT6", "qt6ct")      qt5ct here:
              hl.env("NIXOS_OZONE_WL", "1")                    matches the
                                                                real qt5ct
                                                                plugin config
                                                                for Qt5 apps
    (b) systemd set-environment hook, firing once on "hyprland.start",
        intended to reach systemd-user services (only DMS qualifies):
              systemctl --user set-environment \
                QT_QPA_PLATFORMTHEME=qt6ct \        <- intent: qt6ct for DMS
                QT_QPA_PLATFORMTHEME_QT6=qt6ct \       specifically (it's Qt6)
                NIXOS_OZONE_WL=1

RUNTIME-measured result in DMS's actual process (/proc/<PID>/environ) and in
`systemctl --user show-environment` (same values in both - not a DMS-
specific quirk, the systemd-user table itself has this state):
    QT_QPA_PLATFORMTHEME       = qt5ct   <- Layer 4(b)'s intent did NOT land;
                                             matches Layer 1's original value
    QT_QPA_PLATFORMTHEME_QT6   = qt6ct   <- Layer 4(b)'s intent DID land
    NIXOS_OZONE_WL             = 1       <- Layer 4(b)'s intent DID land

RESOLVED (2026-12-01 follow-up pass) - this is not a timing race. Layer 1
and Layer 2 are NOT actually the same option: Layer 1's qt5ct comes from
home-manager's qt.nix module setting systemd.user.sessionVariables (a
SEPARATE option from home.sessionVariables, confirmed by reading
home-manager's modules/qt.nix + modules/systemd.nix source directly).
systemd.user.sessionVariables compiles straight to environment.d, read
once by systemd --user at its own startup. Layer 2's mkForce only resolves
conflicts within home.sessionVariables' own merge (and does so correctly -
login shells get qt6ct, confirmed) - it has no power over the separate
option qt.nix populates. Layer 4(b)'s runtime override DOES win, every
time it fires, for QT_QPA_PLATFORMTHEME_QT6/NIXOS_OZONE_WL specifically,
because nothing else ever declares those two anywhere - there's nothing
competing for the hook to lose to. For the bare QT_QPA_PLATFORMTHEME, it's
contesting environment.d's qt5ct baseline, which this repo never touches.

Necessity (also resolved): DMS's own WallpaperColorsTab.qml (dux-shell
source, read directly) accepts QT_QPA_PLATFORMTHEME_QT6=="qt6ct" alone as
sufficient (one branch of an OR across several acceptable states) - so the
bare variable's value is provably irrelevant to DMS, not just unobserved-
as-a-problem. Left unfixed by design; modules/hyprland.nix's comment was
corrected to state this mechanism accurately instead of its previous
(incorrect) "reaches both paths correctly" claim.
```

---

## 4. Everything else

Unchanged from `2026-11-25-phase4-audit.md` §J: the GTK3/4 adw-gtk3/
dank-colors.css pipeline, the libadwaita accent-color enum limit, the icon
theme chain, and the cursor-theme (`XCURSOR_*`) gap. No commit since Nov 25
touched any file in that part of the picture.
