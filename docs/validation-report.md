# Validation report

**Version:** 1.0.0
**Date:** 2025-12-26
**Target:** CachyOS / Arch Linux, XFCE 4.20, Xfwm4, X11, 1920×1080, single monitor

## Executive summary

The implementation is complete and validated as far as it can be without the
target machine: **103 automated checks pass** in a mock-session harness that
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
**103 passed, 0 failed.**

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
| panels | 3 active panels, positions `x=550/960/1370`, `y=30`, lengths `31.25 %` / `10.42 %` (= 600/200 px at 1920), size 40, icon size 22, dark mode on |
| plugins | whiskermenu, clock, genmon, systray, pager modules configured; left panel hosts menu + workspace switcher; genmon command points at the installed script |
| stylesheet | managed block present, `@define-color panel-accent-color` rendered |
| colours | autostart entry installed |
| shortcuts | `Super+E`→`thunar`, bare `Super`→`xfce4-popup-whiskermenu`, `Super+Left`→`tile_left_key`, `Super+D`→`show_desktop_key`, 4 workspaces named 1–4 |
| dock | launchers written, icon size 40, position bottom |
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

## Design requirements cross-check

| Requirement | Where |
|---|---|
| Three independent top panels, left = menu/launcher/workspace, centre = clock only, right = tray/indicators | `config/panel/items.conf`, verified by the panel/plugin checks |
| Rounded corners / transparency / balanced padding, no oversized elements | `config/gtk/gtk.css.in` (radius, tinted background, 22 px icons in 40 px rows) |
| Positions computed from real screen dimensions with the upstream formulas | `scripts/apply-panels.sh` (`RICE_GEO_*`), asserted numerically in the tests |
| Persistence across logout/reboot | written as ordinary `xfce4-panel` xfconf properties (`/position`, `/length`, `/plugin-ids`) — the same properties the settings dialog edits |
| Widget ids inspected, never assumed | plugin ids read from xfconf and re-used; CSS tokens filled from the ids of this installation (`render-css.sh`) |
| Dynamic wallpaper colours, offline, graceful on missing/invalid files | `scripts/wallpaper-colors.py` (Pillow only, no network), unit-tested for missing/corrupt images |
| Toggle for the colour system | `scripts/wal-watcher-toggle.sh` (`on`/`off`/`status`/toggle) |
| No flicker / no needless restarts | restart only when the colour delta > 1.5 %; verified: unchanged colours never restart the panel |
| Genmon scripts ported, executable, correct interval, Nerd Font glyphs, no weather | `genmon/cpu-ram-mon.sh`, `config/panel/props/genmon.tsv` (5000 ms) |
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
