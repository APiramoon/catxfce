# Customization

Everything the rice draws is data: the panels, their widgets, the stylesheet,
the colours, the dock and the shortcuts are described in small text files under
`config/`. Change a file, re-run the matching script (or `./install.sh`), done.

All scripts accept `--dry-run` and are idempotent.

| I want to change… | File | Apply with |
|---|---|---|
| panel sizes, gaps, position | `config/panel/layout.conf` | `scripts/apply-panels.sh` |
| which widget sits on which panel | `config/panel/items.conf` | `scripts/apply-panels.sh` |
| a single plugin property | `config/panel/props/<type>.tsv` | `scripts/apply-panels.sh` |
| global panel settings (dark mode) | `config/panel/panel-global.tsv` | `scripts/apply-panels.sh` |
| look of the panel (CSS) | `config/gtk/gtk.css.in` | `scripts/render-css.sh` |
| the three colour values | runtime, via the colour system | `xfce4-panel-rice-colors` |
| dock preferences | `config/dock/gsettings.tsv` | `scripts/setup-dock.sh` |
| dock launchers | `config/dock/launchers.conf` or `--dock-apps` | `scripts/setup-dock.sh` |
| Super-key bindings, workspaces | `config/shortcuts/super-keys.tsv`, `workspaces.conf` | `scripts/apply-shortcuts.sh` |
| CPU/RAM widget | `genmon/cpu-ram-mon.sh` | `scripts/apply-panels.sh` (copies the payload) |

> When you edit files in the **repository**, re-run `./install.sh` — the
> installed copy in `~/.local/share/xfce4-panel-rice/` is what runs. Editing
> that copy directly also works until the next install.

---

## Panels

`config/panel/layout.conf` holds the numbers from the reference project:

```
RICE_REF_WIDTH=1920      # the width the lengths below refer to
RICE_LEN_LEFT=690        # left pill, pixels at RICE_REF_WIDTH (1920)
RICE_LEN_CENTER=186      # workspace-dot pill
RICE_LEN_RIGHT=690       # right pill
RICE_PANEL_SIZE=40       # row height
RICE_ICON_SIZE=16        # fixed icon size (reference glyphs measure 12-16 px)
RICE_PANEL_TOP=10        # distance to the screen edge
RICE_PANEL_GAP=15        # gap between the three panels (10 px at 1280)
```

For another screen width everything is scaled proportionally, so the
composition stays the same, and the three panels are shrunk automatically if
they would overlap:

```
centre x = W / 2
left   x = ((W - Cw) / 2) - P - (Lw / 2)
right  x = ((W + Cw) / 2) + P + (Rw / 2)
y        = h / 2 + P
```

The result is written to `xfconf` as `p=0;x=…;y=…`, which is exactly what the
XFCE panel properties dialog stores, so it survives logout, reboot and later
trips through the settings dialog.

`config/panel/items.conf` decides the composition (`panel<TAB>plugin<TAB>preset`):

```
left    separator    empty      # transparent spacer
left    whiskermenu  -          # application menu
left    pager        -          # workspace switcher
left    separator    expand     # pushes the content to the left edge
center  separator    expand
center  clock        -
center  separator    expand
right   separator    expand
right   genmon       -
right   separator    empty
right   systray      -
right   clipman      -
right   pulseaudio   -
right   separator    empty
```

Add, remove or move a line and re-run `scripts/apply-panels.sh`. The script
maps the type to a plugin module through `config/panel/plugin-modules.tsv`,
reuses existing plugin ids where the module still matches, and never
hard-codes widget ids.

`config/panel/props/*.tsv` are plain xfconf property tables
(`path<TAB>type<TAB>value`). `@TOKEN@` placeholders are filled in at install
time (for example `@GENMON_CPU_CMD@` or the icon names).

## Stylesheet

`config/gtk/gtk.css.in` is rendered into `~/.config/gtk-3.0/gtk.css` between two
marker comments:

```css
/* >>> xfce4-panel-rice: managed-block:begin >>> */
…
/* <<< xfce4-panel-rice: managed-block:end <<< */
```

* Anything you write **outside** those markers is never touched.
* The `@ID_PAGER@`, `@ID_SYSTRAY@`, `@ID_CLIPMAN@`, `@ID_CLOCK@`,
  `@ID_GENMON@`, `@ID_WHISKERMENU@`, `@ID_PULSEAUDIO@` tokens are replaced
  with the widget ids of *your* installation — they are assigned by
  `xfce4-panel` at runtime and differ from machine to machine. Do not hard-code
  the numbers from a screenshot.
* The three `@define-color` lines between the `colors` markers are the only
  lines the wallpaper watcher rewrites; keep their shape:
  `@define-color panel-fg-color alpha(#cdd6f4, 0.8);`

Handy overrides (add them outside the managed block so they survive a
re-install):

```css
/* thicker rounded corners on the floating pills */
.xfce4-panel { -XfcePanelWindow-border-radius: 14px; }

/* hide the clock's second line (date) */
#clock-6 label:nth-child(2) { opacity: 0; }
```

## Colours

```bash
xfce4-panel-rice-colors                 # apply once, restart the panel if needed
xfce4-panel-rice-colors --dry-run       # print the colours, change nothing
xfce4-panel-rice-colors --wallpaper ~/pics/other.png
xfce4-panel-rice-colors --css ~/.config/gtk-3.0/gtk.css
xfce4-panel-rice-watcher-toggle         # toggle automatic updates
xfce4-panel-rice-watcher-toggle status  # off / on
xfce4-panel-rice-watcher-toggle off     # keep the current colours, stop watching
```

The watcher is event driven (`xfconf-query -m` on `xfce4-desktop` plus an
`xprop -root` listener for workspace switches), so it costs nothing while idle.
It debounces bursts, serialises runs with `flock` and leaves the wallpaper
alone. Colours are derived from the image with the upstream algorithm
(saturation-weighted hue clustering, Catppuccin-compatible light/dark
balance); no network, no API, no location data.

Defaults if no wallpaper can be read: accent `#cba6f7`, background `#090e15`,
foreground `#cdd6f4` (Catppuccin Mocha). A missing, unreadable or corrupt image
never breaks the panel — the script falls back to those values and exits with
code 2 (no wallpaper) or 0 (image could not be decoded).

### Array properties (`string[]`, `int[]`)

A few properties are arrays — `/panels` and `/panels/panel-N/plugin-ids`
(`int[]`), Whisker Menu `favorites` (`string[]`), `xfwm4/general/workspace_names`
(`string[]`). In the config tables they are written as a normal type plus items
separated by `|`:

```
/plugin-ids	int[]	1|2|3|4
favorites	string[]	thunar.desktop|firefox.desktop
```

`xfconf_set` (in `lib/common.sh`) translates that into

```bash
xfconf-query -c CHANNEL -p /path -a \
    -t string -s thunar.desktop -t string -s firefox.desktop -n
```

* `-a` (`--force-array`) is what makes xfconf store an array — including a
  **one-element** array, which would otherwise be stored as a plain string.
  `-f` is not an xfconf-query option at all; it used to be emitted here and
  broke every array write on real systems.
* **every value carries its own `-t`.** xfconf-query pairs the type list with
  the value list by position; one `-t` in front of several `-s` is rejected
  with `There are 3 new values, but only 1 types could be determined.`
* an empty array cannot be created on the command line (there is no value to
  type). Restoring/uninstalling a property that *was* an empty array resets it
  instead — the same thing `xfconf-query --reset` does.
* a failed write is fatal and quotes xfconf's own error text, so
  `./install.sh` never reports success after a rejected property.

## Dock

`config/dock/gsettings.tsv` (`key<TAB>value`) is applied with
`gsettings set net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/`.
Values that look like enums are retried as numbers for older/newer schemas.

`config/dock/launchers.conf` lists candidate `.desktop` ids per slot; the first
one that exists wins, `__xdg_default__` asks `xdg-mime` for the user's default
browser. Only applications that are installed are pinned. Add more:

```bash
./install.sh --dock-apps "firefox.desktop,obsidian.desktop"
```

Two keys are not in that table because they need the variant:

* `gap-size` — the float distance from the screen edge. `scripts/setup-dock.sh`
  sets **19** on Plank Reloaded and **0** on classic/unknown builds (only
  Reloaded interprets it as a screen-edge gap). The reference crops this area,
  so 19 px is a choice: `./scripts/setup-dock.sh --gap-size 0` makes the dock
  flush.
* the dock variant itself — detected from `pacman -Qq plank-reloaded`, the
  Reloaded-only `anchor-docklets` key, or the shipped `Minimal` theme. Force it
  with `./scripts/setup-dock.sh --dock-variant reloaded|classic`.

The dock is only started by the installer's own autostart entry, and only if no
`*plank*.desktop` autostart exists yet — an existing one is left alone.

## Shortcuts

`config/shortcuts/super-keys.tsv`: `accelerator<TAB>provider<TAB>action<TAB>description`.

* provider `command` → `/commands/custom/<accel>` (handled by `xfsettingsd`)
* provider `xfwm4` → `/xfwm4/custom/<accel>` (handled by the window manager)

Existing bindings are **never** overwritten silently: a conflict is reported and
skipped, `--force-shortcuts` overrides it. Either way the previous value is
recorded and restored by `uninstall.sh`.

`config/shortcuts/workspaces.conf` sets the workspace count (5 — one pager dot
per workspace, like the reference) and their names; the `Super+1..5` /
`Super+Shift+1..5` bindings need exactly that many workspaces. Fewer workspaces
leave a gap in the dot row.

## CPU/RAM widget

`genmon/cpu-ram-mon.sh` prints genmon markup:

```xml
<txt> glyph ##% | glyph ##% </txt>
<tool>…</tool>
<click>xfce4-taskmanager</click>   <!-- only if a task manager is installed -->
```

Interval: `config/panel/props/genmon-cpu-ram.tsv` → `/update-period` = 5000 ms.

The left pill has a second genmon widget for the temperature
(`config/panel/props/genmon-weather.tsv`, 15 min). It only fetches data when a
location is configured:

```bash
mkdir -p ~/.config/catxfce
printf 'LAT=50.1109\nLON=8.6821\n' > ~/.config/catxfce/weather.conf
```

The file is parsed, never sourced, and nothing but the coordinates leaves the
machine. Without it the widget shows the thermometer glyph and `--°`; the
tooltip names the file to create.
Glyphs need `ttf-firacode-nerd`; without it the numbers still render.
