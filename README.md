# catxfce — a three-panel XFCE rice for CachyOS / Arch (XFCE 4.20, X11)

A reproducible XFCE rice: three floating top panels, a Catppuccin Mocha panel
stylesheet, panel colours derived from the current wallpaper, a Plank dock and
a consistent set of Super-key shortcuts.

It is a port of [zFlowy/xfce4-panel-rice](https://github.com/zFlowy/xfce4-panel-rice)
(MIT) to XFCE 4.20 on Arch, with the layout from the reference
[r/unixporn post](https://www.reddit.com/r/unixporn/s/TgfxP8FRtR): Catppuccin
Mocha GTK theme, YAMIS icons, FiraCode Nerd Font, Whisker Menu, GenMon CPU/RAM
readout, Plank Reloaded dock.

```
┌─ left ─────────────────────┐  ┌─ centre ─────┐  ┌─ right ─────────────────────┐
│ moon · 15-12 | 23:59 · 13° │  │ ● ● ● ● ●    │  │ cpu/ram · clip · tray · vol │
└────────────────────────────┘  └──────────────┘  └─────────────────────────────┘
  (three floating pills, 15 px gaps, 40 px tall, 6 px radius, no outline)
```

## What it does

* **Layout** — three independent top panels measured from the reference
  screenshots (`docs/visual-specification.md`): 690 / 186 / 690 px wide at
  1920 px (35.94 % / 9.69 %), 15 px gaps, 162 px side margins, 40 px tall,
  10 px from the top. Positions are computed from the real screen width and
  written as ordinary XFCE panel properties, so they survive logout and reboot.
* **Widgets** — Whisker Menu, clock (`DD-MM | HH:MM`) and the temperature
  readout on the left; nothing but the workspace dots in the centre; GenMon
  CPU/RAM, clipboard manager, system tray and volume on the right. Widget ids
  are read from `xfconf`, never assumed.
* **Styling** — one managed block in `~/.config/gtk-3.0/gtk.css`: 6 px radius,
  no outline, translucent fill (alpha 0.80) that lets the wallpaper tint the
  pills, accent-coloured symbolic icons, five 10 px workspace dots on a 16 px
  pitch. Your own CSS rules are preserved.
* **Dynamic colours** — a small offline Pillow script samples the current
  wallpaper and rewrites the three panel colours; an event-driven watcher
  follows wallpaper and workspace changes and restarts the panel only when the
  change is visible (> 1.5 %). On/off toggle included.
* **Dock** — **Plank Reloaded**, bottom, centred, 28 px icons on a 38 px pitch,
  separator after the second launcher, launchers only for applications that
  actually exist. Classic Plank is detected and reported, never installed as a
  silent substitute; the two packages conflict.
* **Shortcuts** — the complete Super-key set (menu, terminal, files, show
  desktop, lock, app finder, window switch, five workspaces, move-to-workspace,
  tiling, maximise, close). Existing bindings are never overwritten silently.
* **Reversible** — timestamped backups, a property snapshot, an uninstaller
  that restores the previous configuration and a restore-backup script.

## Quick start

```bash
git clone https://github.com/APiramoon/catxfce.git
cd catxfce
./scripts/verify-desktop.sh  # read-only: is this machine ready for the rice?
./install.sh                 # asks before installing packages
./scripts/verify-desktop.sh  # read-only: did everything land?
```

Undo:

```bash
./uninstall.sh               # restore the previous configuration
./restore-backup.sh --latest # or roll back to the install-time backup
```

## Requirements

CachyOS or Arch Linux, XFCE 4.20 **X11** session, `pacman`. XFCE is not
reinstalled or replaced — the rice only writes user-scoped configuration.
Required and optional packages (including the four AUR-only assets) are listed
in [docs/installation.md](docs/installation.md#4-dependencies).

The installer refuses to run on Wayland, as root, or on a non-Arch
distribution, and it never touches networking, firewalls, bootloaders,
drivers, shells, browsers or unrelated XFCE settings.

## Documentation

| Document | Content |
|---|---|
| [docs/installation.md](docs/installation.md) | requirements, dependency list, all installer options, what goes where, uninstall/restore |
| [docs/customization.md](docs/customization.md) | layout numbers, panel composition, plugin properties, CSS tokens, colour CLI, dock, shortcuts |
| [docs/troubleshooting.md](docs/troubleshooting.md) | symptom → cause → fix, diagnostics, how to read the validator |
| [docs/visual-specification.md](docs/visual-specification.md) | every number this rice is built from, measured from the reference screenshots, marked observable vs estimate |
| [docs/validation-report.md](docs/validation-report.md) | what was tested (A: static, B: mock session, **C: real desktop — not performed**), with what result, and which bugs that found |
| [docs/manual-verification.md](docs/manual-verification.md) | the checklist for the target machine (real X11 session) |

## Repository layout

```
install.sh                13-step installer (pre-flight → validate)
uninstall.sh              reverses everything, restores previous values
restore-backup.sh         re-applies an install-time backup
lib/common.sh             paths, logging, xfconf wrappers, backup + snapshot helpers
config/panel/             layout.conf, items.conf, plugin + panel property tables
config/gtk/gtk.css.in     panel stylesheet template (@ID_*@ tokens)
config/shortcuts/         22 Super-key bindings, five-workspace layout
config/dock/              plank preferences and launcher candidates
config/autostart/         colour watcher and dock autostart templates
scripts/apply-panels.sh   builds panels + plugins idempotently
scripts/render-css.sh     renders the managed CSS block
scripts/apply-theme.sh    theme / icon theme / compositing (only what exists)
scripts/apply-shortcuts.sh  workspaces + Super keys, conflict-aware
scripts/setup-dock.sh     plank launchers, preferences, autostart
scripts/wallpaper-colors.py  wallpaper → panel colours (Pillow, offline)
scripts/wallpaper-watcher.sh event-driven colour watcher
scripts/wal-watcher-toggle.sh on/off/status
scripts/xfconf-restore.py  replays the property snapshot
scripts/xfconf-import.py   imports an xfconf XML channel safely
scripts/validate.sh       the 60+ check validator behind xfce4-panel-rice-diagnose
genmon/cpu-ram-mon.sh     CPU/RAM widget
genmon/weather-mon.sh     temperature widget (opt-in location, no network by default)
scripts/verify-desktop.sh read-only diagnostic for a real session (PASS/FAIL/WARNING)
tools/measure-reference.py re-derives the measurements in the visual specification
tests/                    mock-session test harness (227 checks)
```

## Testing

```bash
tests/run-tests.sh        # mock xfconf/gsettings/panel, throw-away HOME
tests/run-tests.sh -v     # full output
```

The harness needs no X server and touches nothing outside `tests/tmp/`.
Current status: **227 passed, 0 failed**; see
[docs/validation-report.md](docs/validation-report.md).

The harness needs no X server. It includes a group that runs the shared
`xfconf_set` helper against a mocked `xfconf-query` (scalar, integer, boolean,
one- and many-element arrays, updates, error propagation, and assertions on the
exact argv: `-a` for array creation, one `-t` per value, and never the invalid
`-f`). The mocked CLI rejects unknown options and mismatched type/value lists
exactly like the real one, so a wrong flag — or a single `-t` in front of
several values — fails the suite instead of passing silently.

Those 227 checks prove that the scripts write the intended configuration into
an empty mocked environment and undo it again. They do **not** prove that a
panel or a dock renders: this repository has never been run on a real XFCE
desktop from the build environment, and the report says so in section C. The
read-only `scripts/verify-desktop.sh` exists to close that gap on your machine.

## Credits and licence

* Layout, CSS, colour algorithm and genmon widget: [zFlowy/xfce4-panel-rice](https://github.com/zFlowy/xfce4-panel-rice) (MIT, © 2026 zFlowy)
* Palette: [Catppuccin](https://github.com/catppuccin) (MIT)
* Icons: YAMIS (`yamis-icon-theme-git`), Plank Reloaded
* This port: MIT, see [LICENSE](LICENSE)
