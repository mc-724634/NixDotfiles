#!/usr/bin/env bash
# Workspace numbers are global in Hyprland - "1" is a single workspace that
# belongs to whichever monitor last claimed it, not a per-monitor slot. To
# get independent 1-10 ranges per monitor, HDMI-A-1's half of the range is
# shifted to 11-20 internally (bound there via workspace_rule in
# user-config.lua); this script adds that offset when HDMI-A-1 is focused so
# the SUPER+N keybinds in binds-user.lua can stay simple "workspace N" calls
# that resolve to the right monitor's own 1-10.
#
# Usage: hypr-ws-switch <1-10> [move]
set -euo pipefail

n=$1
action=${2:-focus}

monitor=$(hyprctl monitors | awk '/^Monitor/ { name = $2 } /focused: yes/ { print name; exit }')
[ "$monitor" = "HDMI-A-1" ] && n=$((n + 10))

# Hyprland 0.55's Lua config repurposed `hyprctl dispatch` itself: the CLI
# arg is evaluated as a Lua expression (`hl.dispatch(<expr>)`), not the old
# classic "dispatcher arg" string - confirmed live, `hyprctl dispatch
# workspace 2` errors with "expected a dispatcher (e.g. hl.dsp.window.close())"
# instead of switching. hl.dsp.focus/window.move are the same calls
# binds.lua itself uses internally for the stock numbered-workspace binds.
if [ "$action" = "move" ]; then
	hyprctl dispatch "hl.dsp.window.move({ workspace = \"$n\" })"
else
	hyprctl dispatch "hl.dsp.focus({ workspace = \"$n\" })"
fi
