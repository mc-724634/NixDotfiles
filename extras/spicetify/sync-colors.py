#!/usr/bin/env python3
"""
Regenerates Spotify's spicetify color scheme from DMS's own matugen-generated
output, so Spotify tracks the current wallpaper the same way GTK/Qt already
do. Run on every DMS color-scheme change (wired up via a systemd path unit
watching dank-colors.css).

Writes/pushes three things:
  - ~/.config/spicetify/Themes/dynamic/color.ini - read by `spicetify apply`
    whenever the writable Spotify copy gets rebuilt (package update).
  - .../Apps/xpui/colors.css inside that writable copy, if it already exists -
    patched directly, in spicetify's own generated format. Covers the case
    where Spotify isn't running right now - whenever it's next launched,
    it'll pick up the current palette.
  - If Spotify *is* currently running (launched with the debug port this
    module's desktop entry always adds), the same values get pushed live
    into the already-open window as inline CSS custom properties via the
    Chrome DevTools Protocol - instant recolor, no reload, no relaunch.
    This is deliberately not `spicetify watch -s` (what Caelestia itself
    uses): that does the same push, but via a full page reload each time,
    which is a visible interruption and an unverified risk to playback
    state. Setting the properties directly on the live DOM avoids both.

DMS doesn't expose a templating hook (unlike Caelestia's own matugen
pipeline, which this mirrors) - its GTK4 `dank-colors.css` is the richest
*named* source available (libadwaita roles), with one gap (no distinct
secondary/muted foreground) filled in from the KDE `.colors` scheme's
ForegroundInactive, which DMS also regenerates on every change.

The vendored Catppuccin theme CSS references the full ~26-key Catppuccin
palette, not just spicetify's 17 base keys - DMS doesn't give us that many
genuinely distinct tones, so the named accent colors (rosewater, flamingo,
mauve, etc.) all collapse onto the one dynamic accent; red/maroon onto the
destructive color. This is an approximation, not a real Catppuccin flavour.
"""

import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

GTK_CSS = Path.home() / ".config/gtk-4.0/dank-colors.css"
KDE_SCHEME = Path.home() / ".local/share/color-schemes/DankMatugen.colors"
COLOR_INI = Path.home() / ".config/spicetify/Themes/dynamic/color.ini"
LIVE_COLORS_CSS = Path.home() / ".local/share/spotify-writable/share/spotify/Apps/xpui/colors.css"

# Must match the --remote-debugging-port the spotify.desktop entry launches
# with (modules/spotify-theme.nix) - overridable so this script stays
# testable standalone without rebuilding the Nix module.
CDP_PORT = int(os.environ.get("SPOTIFY_CDP_PORT", "36283"))
WEBSOCAT_BIN = os.environ.get("WEBSOCAT_BIN", "websocat")


def parse_gtk_colors(text: str) -> dict[str, str]:
    # Only literal #hex definitions - skips the @define-color aliases further
    # down the file that just reference another variable's name.
    return dict(re.findall(r"@define-color\s+(\S+)\s+#([0-9a-fA-F]{6});", text))


def parse_kde_foreground_inactive(text: str) -> str | None:
    match = re.search(r"^ForegroundInactive=(\d+),(\d+),(\d+)$", text, re.MULTILINE)
    if not match:
        return None
    r, g, b = (int(x) for x in match.groups())
    return f"{r:02x}{g:02x}{b:02x}"


def build_values(gtk: dict[str, str], subtext: str) -> dict[str, str]:
    accent = gtk["accent_bg_color"]
    destructive = gtk["destructive_bg_color"]

    base17 = {
        "text": gtk["window_fg_color"],
        "subtext": subtext,
        "main": gtk["window_bg_color"],
        "main-elevated": gtk["card_bg_color"],
        "highlight": accent,
        "highlight-elevated": gtk["popover_bg_color"],
        "selected-row": gtk["window_fg_color"],
        "button": accent,
        "button-active": accent,
        "button-disabled": subtext,
        "tab-active": gtk["card_bg_color"],
        "notification": subtext,
        "notification-error": destructive,
        "shadow": "000000",
        "card": gtk["popover_bg_color"],
        "player": gtk["view_bg_color"],
        "sidebar": gtk["view_bg_color"],
        "misc": accent,
    }

    # Extra keys the vendored Catppuccin theme CSS also references - see
    # module docstring on why these collapse onto so few real tones.
    extended = {
        "crust": "000000",
        "mantle": gtk["view_bg_color"],
        "base": gtk["window_bg_color"],
        "surface0": gtk["card_bg_color"],
        "surface1": gtk["card_bg_color"],
        "surface2": gtk["card_bg_color"],
        "overlay0": subtext,
        "overlay1": subtext,
        "overlay2": subtext,
        "rosewater": accent,
        "flamingo": accent,
        "pink": accent,
        "maroon": destructive,
        "red": destructive,
        "peach": accent,
        "yellow": accent,
        "green": accent,
        "teal": accent,
        "sapphire": accent,
        "blue": accent,
        "sky": accent,
        "mauve": accent,
        "lavender": accent,
    }

    return {**base17, **extended}


def write_ini(values: dict[str, str]) -> None:
    body = "[dynamic]\n" + "".join(f"{k} = {v}\n" for k, v in values.items())
    COLOR_INI.parent.mkdir(parents=True, exist_ok=True)
    tmp = COLOR_INI.with_suffix(".ini.tmp")
    tmp.write_text(body)
    tmp.replace(COLOR_INI)


def write_live_css(values: dict[str, str]) -> None:
    if not LIVE_COLORS_CSS.exists():
        return

    def rgb(hex_color: str) -> str:
        return ",".join(str(int(hex_color[i : i + 2], 16)) for i in (0, 2, 4))

    lines = ["root {"]
    lines += [f"    --spice-{k}: #{v};" for k, v in values.items()]
    lines.append("")
    lines += [f"    --spice-rgb-{k}: {rgb(v)};" for k, v in values.items()]
    lines.append("")
    lines.append("}")
    body = ":" + "\n".join(lines) + "\n"

    tmp = LIVE_COLORS_CSS.with_suffix(".css.tmp")
    tmp.write_text(body)
    tmp.replace(LIVE_COLORS_CSS)


def push_live(values: dict[str, str]) -> None:
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{CDP_PORT}/json", timeout=0.5) as resp:
            targets = json.load(resp)
    except (urllib.error.URLError, OSError, ValueError):
        return  # Spotify isn't running (or not up yet) - colors.css covers next launch.

    pages = [t for t in targets if t.get("type") == "page" and "xpui.app.spotify.com" in t.get("url", "")]
    if not pages:
        return

    def rgb(hex_color: str) -> str:
        return ",".join(str(int(hex_color[i : i + 2], 16)) for i in (0, 2, 4))

    sets = [f"s.setProperty('--spice-{k}', '#{v}')" for k, v in values.items()]
    sets += [f"s.setProperty('--spice-rgb-{k}', '{rgb(v)}')" for k, v in values.items()]
    expression = "(function(){var s=document.documentElement.style;" + ";".join(sets) + ";})()"
    message = json.dumps({"id": 1, "method": "Runtime.evaluate", "params": {"expression": expression}})

    for page in pages:
        ws_url = page.get("webSocketDebuggerUrl")
        if not ws_url:
            continue
        try:
            subprocess.run(
                [WEBSOCAT_BIN, "-n1", ws_url],
                input=message,
                text=True,
                timeout=2,
                capture_output=True,
            )
        except (OSError, subprocess.TimeoutExpired):
            pass  # Best-effort - colors.css on disk is already correct either way.


def main() -> int:
    if not GTK_CSS.exists():
        return 0

    gtk = parse_gtk_colors(GTK_CSS.read_text())
    required = ["window_fg_color", "window_bg_color", "card_bg_color", "popover_bg_color", "accent_bg_color", "destructive_bg_color", "view_bg_color"]
    if not all(k in gtk for k in required):
        print(f"missing expected colors in {GTK_CSS}", file=sys.stderr)
        return 1

    subtext = parse_kde_foreground_inactive(KDE_SCHEME.read_text()) if KDE_SCHEME.exists() else None
    subtext = subtext or gtk["window_fg_color"]

    values = build_values(gtk, subtext)
    write_ini(values)
    write_live_css(values)
    push_live(values)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
