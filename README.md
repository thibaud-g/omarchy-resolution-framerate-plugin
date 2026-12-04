# Display Modes — Omarchy bar widget

An [Omarchy](https://omarchy.org/) shell plugin that shows the focused monitor's refresh rate in the bar and lets you switch resolution and refresh rate from a panel.

- Shows the current refresh rate (e.g. `165Hz`) in the bar
- Click to open a panel listing every resolution and refresh rate your monitor supports
- Picks between monitors when more than one is connected
- A new mode is applied live and **reverts after 15 seconds** unless you click **Keep** (or press Enter), so a bad mode can't lock you out
- **Keep** saves the mode to `~/.config/hypr/monitors.lua`, so it survives a reboot
- Follows the language chosen in Omarchy (all 50 Omarchy languages), switching live

## Install

```bash
omarchy plugin add https://github.com/thibaud-g/omarchy-resolution-framerate-plugin.git --enable
```

Update later with `omarchy plugin update nibali.display-modes`, remove with `omarchy plugin remove nibali.display-modes`.

## Files

| File | Purpose |
|------|---------|
| `manifest.json` | Plugin manifest (bar widget) |
| `Panel.qml` | Bar button and panel |
| `persist-mode.sh` | Writes the kept mode into `~/.config/hypr/monitors.lua` |
| `i18n/<language>.json` | Strings for each Omarchy language |

## Requirements

Omarchy with the Lua-based Hyprland config (`~/.config/hypr/monitors.lua`).

## Translations

Strings live in `i18n/<language>.json`. They were not reviewed by native speakers; corrections are welcome.
