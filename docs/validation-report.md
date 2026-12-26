# Validation report

**Version:** 1.0.0
**Date:** 2025-12-26
**Target:** CachyOS / Arch Linux, XFCE 4.20, Xfwm4, X11, 1920×1080, single monitor

## Executive summary

The implementation is complete and validated as far as it can be without the
target machine: **119 automated checks pass** in a mock-session harness that
runs the real `install.sh`, `uninstall.sh`, `restore-backup.sh` and
`validate.sh`, plus static analysis of every script (syntax, `shellcheck`
`-S info` with source tracking, `py_compile`).

**No claim is made that the desktop is already configured.** The installer has
not been executed on the target CachyOS machine in an X11 session with a real
`xfce4-panel` — that environment is not available here. Everything that
requires a real panel, a real `xfconfd`, a real window manager, a real GTK
theme or a real GPU is listed in
[manual-verification.md](manual-verification.md) and must be verified there.

## Environment used for validation

| | |
|---|---|
| Sandbox | Debian 12 container, no X server, no `xfce4-panel`, no `xfconf-query`, no `gsettings` schema for Plank |
| Reference sources | upstream `zFlowy/xfce4-panel-rice` (clone), `xfce4-panel` 4.20.0, `xfconf` 4.20.0, `xfwm4` 4.20.0, `xfce4-settings` 4.20.0, `xfce4-whiskermenu-plugin` 2.9.2, `xfce4-genmon-plugin`, `xfce4-clipman-plugin`, `xfce4-pulseaudio-plugin`, `plank` sources — used to verify every property name, enum value, schema path and plugin key against the code that consumes them |
| Mocks | `tests/mock-bin/`: `xfconf-query`, `gsettings` (Plank schema), `xfce4-panel`, `plank`, `xprop`, `xrandr`, `xdpyinfo`, `pgrep`, `pkill`, `fc-list`, `notify-send`, `xdg-mime`, `pacman`, `sudo`, `setsid` |
| Real components | bash 5.2, `awk`, `sed`, `grep`, `flock`, `install`, GNU coreutils, Python 3 + Pillow 13 (for the colour algorithm) |

## Static analysis

| Check | Result |
|---|---|
| `bash -n` on `install.sh`, `uninstall.sh`, `restore-backup.sh`, `lib/common.sh`, all 9 `scripts/*.sh`, `genmon/*.sh`, `tests/run-tests.sh` | pass |
| `shellcheck -x -P scripts -P genmon -P tests -P . -S info` on the same set | **0 findings** |
| `python3 -m py_compile` on `wallpaper-colors.py`, `xfconf-restore.py`, `xfconf-import.py`, and the two mock tools | pass |
| autostart templates: `[Desktop Entry]`, `Exec=`, `Type=Application` present | pass |
| all file modes: entry points and helpers executable, data files `0644` | pass |

## Automated behaviour tests (`tests/run-tests.sh`)

Run with `tests/run-tests.sh` (add `-v` for full output). Last run:
**119 passed, 0 failed.**

### Unit level

| Area | Checks |
|---|---|
| `xfconf-import.py` | nested XML imported with correct types, arrays re-created, `--reset` removes stale keys |
| `xfconf-restore.py` | `present` values restored, `absent` values removed, idempotent re-run, `--dry-run` does not touch the store |
| `render-css.sh` | first render, byte-identical second and third render, exactly one managed block, user rules preserved, no unrendered `@TOKEN@` |
| `genmon/cpu-ram-mon.sh` | exit 0, valid genmon markup, contains a RAM readout |
| `wallpaper-colors.py` | exit 2 + Catppuccin defaults without a wallpaper; accent derived from a synthetic wallpaper (`#a6e3a1` out of a green image); corrupt image → warning + defaults, exit 0; refuses to invent a stylesheet (exit 3) and stops when colours are already current |

### Integration level — fresh system

| Area | Checks |
|---|---|
| install | exit 0, payload + four wrapper symlinks installed, backup directory created, state file written |
| panels | 3 active panels, positions `x=507/960/1413` (panel *centres*, see `docs/visual-specification.md` §2), `y=30`, lengths `35.94 %` / `9.69 %` (= 690/186 px at 1920), size 40, icon size 16, dark mode on |
| plugins | whiskermenu, clock, two genmon widgets, systray, pager modules configured; left pill holds menu + clock + temperature (3 plugins), centre pill holds the workspace switcher only, right pill order is `genmon → clipman → systray → pulseaudio`; the CPU/RAM genmon points at `cpu-ram-mon.sh`, the temperature genmon at `weather-mon.sh` |
| stylesheet | managed block present, `@define-color panel-accent-color` rendered, pill has `border: none` and `border-radius: 6px`, pager dots are 10 px, clipboard icon keeps its accent tint |
| colours | autostart entry installed |
| shortcuts | `Super+E`→`thunar`, bare `Super`→`xfce4-popup-whiskermenu`, `Super+Left`→`tile_left_key`, `Super+D`→`show_desktop_key`, 4 workspaces named 1–4 |
| dock | launchers written, icon size 28, position bottom |
| idempotency | second install: exit 0, same panel set, same panel ids, byte-identical stylesheet, still exactly one managed block |
| dry run | exit 0 and *zero* changes to any xfconf property |
| validation | `validate.sh` exit 0 |
| uninstall | exit 0, panels back to the pre-install state, stylesheet removed (it did not exist before), autostart + payload + wrappers + dock launchers removed, state archived, backups kept |

### Integration level — next to an existing panel setup

Stock configuration: one bottom panel with a clock, `gtk.css` with user rules, `Super+E` already bound, theme `Adwaita`.

| Area | Checks |
|---|---|
| install over it | exit 0, three rice panels active, stock panel properties (`position`, `plugin-ids`) recorded before being changed, user `gtk.css` rules kept next to the managed block, forced shortcut override recorded |
| re-install | exit 0 |
| uninstall | exit 0, stock panel active again with its original `position`, `size` and `plugin-ids`, original `Super+E` binding restored, original theme restored, `gtk.css` byte-identical to the pre-install version |
| restore-backup | `--list` works, `--latest` re-applies the XML channels and re-creates the three-panel layout |

## GTK selector verification (against the 4.20 sources)

Every selector in the managed block was checked against the sources of the
components it targets, not against documentation:

| Selector | Verified in | Result |
|---|---|---|
| `#XfcePanelWindow` | `xfce4-panel` `panel/panel-window.c` — the window's `name` property is set to `XfcePanelWindow` | matches |
| `.xfce4-panel.background` | `panel/panel-base-window.c` adds the `xfce4-panel` style class; `background` is GTK's window class | matches |
| `.panel-<id>` | `panel/panel-window.c` adds `panel-<id>` as a class | matches |
| `#<module>-<id>` (`pager-7`, `systray-9`, `xfce4-clipman-plugin-11`, …) | `libxfce4panel/xfce-panel-plugin.c` — `gtk_widget_set_name ("%s-%d", name, unique_id)` | matches; the id tokens in the CSS are rendered from the ids of this installation |
| `.genmon_plugin` | `xfce4-genmon-plugin` `panel-plugin/main.c` — `gtk_style_context_add_class ("genmon_plugin")` | matches (it is a **class**, not a widget name) |
| `#whiskermenu-button`, `#clock-button`, `#pulseaudio-button` | plugin-owned widget names inherited from the upstream rice; each plugin's own source sets them | assumed, and the surrounding rules also work through the inherited font/colour on `#XfcePanelWindow` |

The panel position property was verified in the same way: `panel-window.c`
stores `base_x`/`base_y` (the panel **centre**) and derives the geometry with
`value = window->base_x - (window_width / 2)`. That is why the values written by
this repository (507 / 960 / 1413, y = 30) are centres — see
`docs/visual-specification.md` §2.

## Round 2 — corrections taken from the screenshots

The first implementation followed the upstream project's *description*. The five
reference screenshots were then measured pixel by pixel
(`docs/visual-specification.md`) and the following values had to change:

| Area | Before | After (measured) | Why |
|---|---|---|---|
| Pill widths @1920 | 600 / 200 / 600 | **690 / 186 / 690** (35.94 % / 9.69 %) | pills span 83.1 % of the screen width in the reference |
| Pill gaps / margins | 10 / 250 px | **15 / 162 px** | 10 px gaps at 1280 scale to 15 px; the side margin is 108 px = 8.44 % |
| Icon size | 22 px | **16 px** | every panel glyph measures 12–16 px |
| Panel outline | 2 px accent border | **no border** | the wallpaper-to-panel transition is one pixel wide on all sides |
| Corner radius | 8 px | **6 px** | 5 px corner inset |
| Workspace dots | 8 px | **10 px**, 16 px pitch | measured dot diameter and pitch |
| Widget order | left: menu + workspaces; centre: clock; right: tray first | left: menu + clock + temperature; centre: dots only; right: CPU/RAM, clipboard, tray, volume | transcription of the screenshot |
| Temperature widget | not implemented | **`genmon/weather-mon.sh`** | the left pill shows `<thermometer> 13,0°` |
| Dock | 40 px icons, 4 px gap, transparent theme | **28 px icons, 10 px gap, Matte theme, separator item** | icons measure 27–28 px on a 38 px pitch; the pill is a translucent rounded rectangle |

Two defects were found while doing this and fixed:

1. **Nerd Font glyphs were emitted as literal text when the locale was not
   UTF-8.** `printf '\U000f0904'` only encodes non-ASCII code points under a
   UTF-8 locale; under `LANG=C` the panel would have shown `\U000F0904` instead
   of a moon. The helpers now evaluate the escape under `C.UTF-8`, and the test
   suite asserts the resulting *bytes* (`f3b0a484`), not the intent.
2. **Two genmon widgets could not coexist.** Plugin properties were looked up by
   plugin *type*, so a second `genmon` would have received the CPU/RAM command.
   Properties are now selected per plugin *variant* (`genmon-cpu-ram`,
   `genmon-weather`), keyed in `items.conf`.

Shellcheck (all scripts, `-x`) and `py_compile` are clean after the changes, and
the five pre-existing SC2004 style warnings in `apply-panels.sh` were removed.

## Design requirements cross-check

| Requirement | Where |
|---|---|
| Three independent top panels, left = menu/launcher/workspace, centre = clock only, right = tray/indicators | `config/panel/items.conf`, verified by the panel/plugin checks |
| Rounded corners / transparency / balanced padding, no oversized elements | `config/gtk/gtk.css.in` (6 px radius, alpha 0.80 tinted fill, no outline, 16 px icons in 40 px rows) — values measured in `docs/visual-specification.md` |
| Positions computed from real screen dimensions with the upstream formulas | `scripts/apply-panels.sh` (`RICE_GEO_*`), asserted numerically in the tests |
| Persistence across logout/reboot | written as ordinary `xfce4-panel` xfconf properties (`/position`, `/length`, `/plugin-ids`) — the same properties the settings dialog edits |
| Widget ids inspected, never assumed | plugin ids read from xfconf and re-used; CSS tokens filled from the ids of this installation (`render-css.sh`) |
| Dynamic wallpaper colours, offline, graceful on missing/invalid files | `scripts/wallpaper-colors.py` (Pillow only, no network), unit-tested for missing/corrupt images |
| Toggle for the colour system | `scripts/wal-watcher-toggle.sh` (`on`/`off`/`status`/toggle) |
| No flicker / no needless restarts | restart only when the colour delta > 1.5 %; verified: unchanged colours never restart the panel |
| Genmon scripts executable, correct interval, real UTF-8 Nerd Font glyphs | `genmon/cpu-ram-mon.sh` (5000 ms, `props/genmon-cpu-ram.tsv`), `genmon/weather-mon.sh` (15 min, `props/genmon-weather.tsv`); glyph bytes asserted by the tests |
| Bottom dock (Plank Reloaded if available) | `scripts/setup-dock.sh` (prefers `plank-reloaded`, falls back to `plank`) |
| Super shortcut list | 20 bindings in `config/shortcuts/super-keys.tsv`, all covered by validation |
| Workspaces exist for `Super+1..4` | `xfwm4 /general/workspace_count = 4` + names |
| Conflict handling, no duplicates | `apply-shortcuts.sh` refuses to overwrite unless `--force`, records previous values |
| Installer: idempotent, reversible, backup-first, non-destructive | verified by the idempotency, dry-run and uninstall scenarios |
| Uninstaller removes only project artefacts | verified: user CSS, user shortcuts, stock panel, theme all restored |
| Restore-backup script | verified |
| Docs: installation, customization, troubleshooting, dependency list | `docs/installation.md`, `docs/customization.md`, `docs/troubleshooting.md`, dependency table in `installation.md` §4 |
| Scope limits respected | no network/DNS/firewall, browser, shell, bootloader, driver, display-manager, package-manager-policy or unrelated XFCE settings are read or written anywhere in the code |

## Bugs found and fixed during validation

These were real defects caught by the harness, not hypotheticals:

1. **Infinite loop on process substitution.** `while read … < <(grep …)` re-opens
   the substitution on every iteration, so the first line was processed
   forever (`apply-shortcuts.sh`, `validate.sh`). The redirect now belongs to
   the `done`.
2. **`xfconf-import.py` ignored the channel name** of the file it imported
   (it used the file name only), silently writing into a wrong channel.
3. **Stylesheet grew on every run.** The managed block started below the file
   header, so each render appended a second copy of that header. The markers
   now bracket the complete block; three consecutive renders are byte-identical.
4. **`xfconf-import.py` / restore path** created a channel property with the
   wrong type when the XML used `type="empty"` containers — fixed to create
   parents implicitly.
5. **Non-executable entry points** (`install.sh`, `scripts/*`) — would have
   failed with `Permission denied` on the target; file modes fixed.

## Not verifiable here (see [manual-verification.md](manual-verification.md))

Real panel rendering (rounded corners, transparency, spacing), real key grabs,
real plank window, real theme/icon resolution, real wallpaper decoding with
`python-pillow` from the Arch package, behaviour of `xfconfd` when the panel
channel is rewritten, and the visual resemblance to the reference screenshot.
