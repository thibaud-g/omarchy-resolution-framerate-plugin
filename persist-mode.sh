#!/bin/bash
# Save a monitor mode into ~/.config/hypr/monitors.lua.
# Usage: persist-mode.sh <output> <WIDTHxHEIGHT@RATE>
set -euo pipefail

output="${1:-}"
mode="${2:-}"
[[ $output =~ ^[A-Za-z0-9_-]+$ ]] || { echo "bad output" >&2; exit 2; }
[[ $mode =~ ^[0-9]+x[0-9]+@[0-9]+(\.[0-9]+)?$ ]] || { echo "bad mode" >&2; exit 2; }

file="$HOME/.config/hypr/monitors.lua"
[[ -f $file ]] || { echo "missing $file" >&2; exit 3; }

line_re="^hl\\.monitor\\(\\{ *output *= *\"$output\""

if grep -Eq "$line_re" "$file"; then
  if grep -E "$line_re" "$file" | grep -Eq 'mode *= *"'; then
    sed -E -i "/$line_re/ s/mode *= *\"[^\"]*\"/mode = \"$mode\"/" "$file"
  else
    sed -E -i "/$line_re/ s/(output *= *\"$output\")/\\1, mode = \"$mode\"/" "$file"
  fi
else
  printf '\nhl.monitor({ output = "%s", mode = "%s", position = "auto", scale = omarchy_monitor_scale })\n' "$output" "$mode" >> "$file"
fi
