# Validation report

**Date:** 2026-12-26
**Code under test:** commit `d9eb2bc` on branch `arena/afb9099c-catxfce`
(based on `8e4fbe0`, which merged PR #2)
**Report status:** A and B complete, **C not performed** — see below.

This report exists to answer one question honestly: *what has actually been
verified, and what has only been assumed?*

The project's rule is simple and applies to every line below:

> A mock test is not a desktop test. A generated configuration is not a working
> configuration. A configured theme name is not an installed theme.

Everything in this repository was validated inside a container that has **no X
server, no XFCE, no `xfconf-query`, no `plank` and no `gsettings`**. Therefore:

* no claim about the *appearance* of the rice is made anywhere in this report,
* no claim about panel/dock behaviour on a real X11 session is made,
* section **C** is empty and says so.

---

## How to read this report

| section | what it contains | what it can prove | what it cannot prove |
| --- | --- | --- | --- |
| **A. Automated static tests** | syntax checks, schema/dependency audits, live `verify-desktop.sh` run | the code parses, contains what it claims, and the diagnostic tool behaves | that the code does the right thing at runtime |
| **B. Mock-session tests** | `tests/run-tests.sh` with mocked `xfconf-query`, `gsettings`, `pacman`, `plank`, `pgrep`, `xfce4-panel`, `xdpyinfo` | the scripts write the intended values into an *empty* environment, survive a second run, and undo themselves | that a real panel or dock renders, or that a real package is installed |
| **C. Actual XFCE/X11 desktop tests** | would be run on the CachyOS laptop | that the desktop works and looks right | — |

Nothing from A or B is presented as evidence for C.

---

## Environment

| item | value |
| --- | --- |
| validation host | Debian GNU/Linux 12 (bookworm) container, kernel 6.1.158 |
| display server | **none** — no X server, no Wayland, `Xvfb` not installed |
| XFCE | **not installed** (`xfce4-panel`, `xfconf-query` absent) |
| Plank / Plank Reloaded | **not installed** (`plank`, `gsettings` absent) |
| shellcheck | **not installed** — linting could not be run (§A4) |
| Python | 3.11.2 |
| Pillow | 13.0.0 (installed in a throw-away venv for the colour tests) |
| fontconfig | **not installed** (`fc-list` absent) |
| test Python for the suite | `/tmp/venv/bin/python` via `TEST_PYTHON` |
| target machine | CachyOS, XFCE 4.20, X11, 1920 × 1080 (not reachable from here) |

The absence of XFCE is not a nuisance to be worked around: it is the reason
section C cannot be filled in.

---

## A. Automated static tests

| # | check | command | result |
| --- | --- | --- | --- |
| A1 | every shell script parses | `bash -n` over `install.sh`, `uninstall.sh`, `restore-backup.sh`, `lib/common.sh`, `scripts/*.sh`, `genmon/*.sh`, `tests/run-tests.sh` | **pass** (13 files, 0 errors) |
| A2 | every Python file compiles | `python3 -m py_compile scripts/*.py tools/*.py tests/mock-bin/gsettings tests/mock-bin/xfconf-query` | **pass** (0 errors) |
| A3 | no unrendered template tokens | asserted inside the suite (`@[A-Z_]+@` in the rendered CSS) | **pass** |
| A4 | shell lint | `shellcheck` | **not run — tool missing**; this is a real gap, not a pass |
| A5 | GSettings key names | compared with the schema shipped by Plank Reloaded (`data/net.launchpad.plank.gschema.xml`, fetched 2026-12-26) | **pass** — every key in `config/dock/gsettings.tsv` exists: `position`, `alignment`, `items-alignment`, `icon-size` (16–128), `offset` (−100…100), `theme`, `hide-mode`, `lock-items`, `show-dock-item`, `tooltips-enabled`, `zoom-enabled`, `zoom-percent` (100–400), `previews-enabled`, `pressure-reveal`, `auto-pinning`, `current-workspace-only`, `gap-size` (0–200, “the size of the gap between the dock and the screen edge”) |
| A6 | theme/icon install paths | compared with the AUR PKGBUILDs (`catppuccin-gtk-theme-mocha`, `yamis-icon-theme-git`) | **pass** — themes install to `/usr/share/themes/catppuccin-mocha-<accent>-standard+default`, icons to `/usr/share/icons/yet-another-monochrome-icon-set`; both are what `install.sh` / `apply-theme.sh` look for |
| A7 | font package name | `ttf-firacode-nerd` exists in Arch `extra` (3.5.1-2, group `nerd-fonts`) | **pass** |
| A8 | XFCE CSS selectors | selector names checked against the 4.20 widget tree (`#XfcePanelWindow`, `.xfce4-panel.background`, `#ID_PAGER` …) | **was pass, now corrected**: the check compared the selectors to the template instead of to xfce4-panel's widget names, so a bare `#<id>` passed. See bug 12 |
| A9 | reference measurements reproducible | `tools/measure-reference.py` re-derives §2–§6 of `visual-specification.md` from the captures | **pass** (α 0.80, base `#080e15`, 3 pills, 460/124/460, radius 6, 7 dock items, pitch 38) |

**A-notes.** A8 is a *name* check: it proves the selectors exist in the panel's
widget tree, not that GTK applies them on your machine with your theme. A5/A6/A7
are *audits of external facts*: they verify the identifiers the scripts use, not
that those packages are installed.

---

## B. Mock-session tests

`tests/run-tests.sh` builds a throw-away `$HOME`, a mock `PATH` and an empty
xfconf/gsettings store, then runs the real installer and the real helper
scripts against it.

**Result: 227 checks passed, 0 failed** (30 groups).

| group | what it exercises |
| --- | --- |
| Unit: `xfconf-import.py` / `xfconf-restore.py` | XML → xfconf import, snapshot replay, absent-property handling, idempotent restore |
| Unit: `render-css.sh` | widget-id substitution, colour block, missing-wallpaper behaviour |
| Unit: Nerd Font glyphs | the glyphs used in the config exist in the documented Unicode planes |
| Unit: genmon scripts | CPU/RAM and temperature scripts emit well-formed genmon markup and never fail |
| Unit: `wallpaper-colors.py` | accent derived from a synthetic wallpaper, corrupt image → defaults + exit 0, unchanged colours → no panel restart |
| Unit: `setup-dock.sh --dock-variant classic` | classic Plank is **reported**, gap stays 0, upgrade path printed, variant recorded |
| Unit: `setup-dock.sh --dock-variant reloaded` | gap 19, theme Matte, bottom+centre, variant recorded |
| Unit: `setup-dock.sh` auto-detection | detection through `pacman -Qq` and the Reloaded-only `anchor-docklets` key |
| Unit: `verify-desktop.sh` | prints PASS/WARNING/FAIL, exits 0/1 accordingly, **writes nothing** (md5 of both stores unchanged), contains no write/install/network command |
| Unit: `xfconf_set` (new) | string/int/bool scalars, one- and many-element arrays, array updates, empty-array refusal, error propagation with xfconf's own text, and the generated argv (`-a` present, `-f` impossible, one `-t` per value) |
| Unit: `xfconf-import.py` / `xfconf-restore.py` (new) | array import and array snapshot replay through `-a`, item counts and values |
| Integration: recovery (new) | rerun after a half-applied install adopts existing plugin ids instead of duplicating them; a kept extra panel keeps its plugins; a failed write stops the installer, prints property + error + command, leaves the backup in place, and the retry then completes |
| Integration: install on a stock XFCE | geometry, three panels, widget order, stylesheet, autostart, dock keys, shortcuts, five workspaces |
| Integration: idempotency | a second install changes no value and no file hash |
| Integration: validation | `validate.sh` exit code after a good install |
| Integration: dry run | `--dry-run` changes nothing |
| Integration: uninstall | panel, shortcuts, theme, stylesheet, dock launchers all restored |
| Integration: coexistence | install/uninstall next to an existing panel setup preserves the original panels and `Super+E` |
| Integration: `restore-backup.sh` | restores the panel layout from the XML backup |

**Smoke test of the new diagnostic tool in this container.**

```
./scripts/verify-desktop.sh --no-color        → exit 1
4 PASS · 13 WARNING · 8 FAIL · 2 SKIP
```

The 8 failures are the *correct* answer on a machine without XFCE (no X11
session, `xfce4-panel` missing, no `xfconf-query`, no stylesheet, Pillow
missing, genmon scripts not installed). A diagnostic that reported PASS here
would be lying; the suite asserts the tool's read-only property by hashing the
mocked stores before and after it runs.

**What B does not prove** — all of these remain unproven until section C is
filled in:

* that `xfce4-panel` accepts the imported values and renders three pills,
* that the GTK stylesheet matches the real widget tree of *this* panel build,
* that Plank Reloaded starts, keeps the 19 px gap and shows the dock,
* that the theme, icon theme and font are actually installed and picked up,
* that the genmon plugins run and show numbers instead of `(null)`,
* that the wallpaper watcher re-colours anything,
* that the result looks like the reference.

---

## C. Actual XFCE/X11 desktop tests

**Status: not performed. No X server, no XFCE, no Plank, no fontconfig in the
validation environment.**

Nothing in this repository has ever been observed running on a real XFCE
desktop. The following table is therefore entirely "not executed"; it is the
work list for the laptop, not a result.

| # | test | status |
| --- | --- | --- |
| C1 | `./scripts/verify-desktop.sh` reports PASS on CachyOS | **not executed** |
| C2 | three pills appear, 40 px tall, 10 px from the top edge | **not executed** |
| C3 | pill widths 690/186/690 px at 1920 with 15 px gaps and 162 px margins | **not executed** |
| C4 | content alignment: left start, centre centred, right end | **not executed** |
| C5 | 6 px radius, α 0.80 fill, no border, no shadow | **not executed** |
| C6 | clock shows `DD-MM | HH:MM` with the calendar glyph, comma decimals | **not executed** |
| C7 | five workspace dots, ⌀10, pitch 16, 4th active | **not executed** |
| C8 | CPU/RAM readout shows glyphs + arrows + percentages, no tofu boxes | **not executed** |
| C9 | clipboard / tray / volume icons render and are accent-tinted | **not executed** |
| C10 | Plank Reloaded starts, 7 items, separator after item 2, 19 px gap | **not executed** |
| C11 | dock hover zoom and hide behaviour | **not executed** |
| C12 | wallpaper change re-colours the panel (accent follows the wallpaper) | **not executed** |
| C13 | `Super` shortcuts and five workspaces | **not executed** |
| C14 | `uninstall.sh` restores the previous desktop | **not executed** |
| C15 | visual comparison with the reference screenshots | **not executed** |

How to run it (from `docs/manual-verification.md`):

```bash
./scripts/verify-desktop.sh            # C1 — read-only, prints PASS/FAIL
./install.sh                           # C2–C13
./uninstall.sh                         # C14
# then walk through docs/manual-verification.md for C15
```

`verify-desktop.sh` covers the whole required checklist in ~40 individual
checks (distro, XFCE version, X11,
session, `xfconfd`, panel process, panel count, plugin availability, GTK CSS,
GTK theme, icon theme, font, Plank executable + process, dock variant, dock
geometry, wallpaper watcher, Python deps, genmon scripts, shortcuts, backups).
It collects **evidence**; it does not judge the look.

---

## Bugs found and fixed during this round

| # | bug | effect | fix |
| --- | --- | --- | --- |
| 1 | the rice created **4** workspaces while the reference shows **5** dots | the pager showed a four-dot row — a visible proportion error | `config/shortcuts/workspaces.conf` → 5, `Super+5` / `Super+Shift+5` bindings added, tests assert 5 |
| 2 | `setup-dock.sh` failed when run on its own (state directory missing, `set -e` abort) | `./scripts/setup-dock.sh` did nothing when invoked as documented | the script now creates its state directory itself; covered by three new test groups |
| 3 | dock *float offset* was documented as a measurement (19 px) | a fabricated measurement — every capture crops the desktop below the dock | documented as a deliberate choice everywhere (`--gap-size 0` = flush) |
| 4 | default panel base colour was Catppuccin `base` (`#1e1e2e`) | without a wallpaper the panel was noticeably lighter than the reference | `#090e15`, the value fitted from the captures |
| 5 | the layout docs claimed a 1280 × 1024 desktop | the captures are 1280 × 1105 *including a captions bar*; the desktop is cropped | §1 of the visual specification states the real capture size and scales on width only |
| 6 | theme/icon detection accepted any directory with a matching name | a *name* was treated as proof of installation | `apply-theme.sh` now requires `gtk-3.0/gtk.css` / `index.theme` and reports the resolved directory |
| 7 | the installer would have been able to install classic `plank` | classic Plank cannot reproduce the reference | only `plank-reloaded` / `plank-reloaded-git` are installed; classic is reported with an upgrade path |
| 8 | **array writes used the non-existent `-f` flag** (reported on CachyOS/XFCE 4.20.9) | every array property failed on a real system: Whisker Menu `favorites`, `/panels/panel-N/plugin-ids`, `/panels`, `xfwm4/general/workspace_names` | `-a` (`--force-array`), error text preserved; same fix in `xfconf-import.py` and `xfconf-restore.py`; the mock now rejects `-f` |
| 9 | `--keep-extra-panels` silently detached the extra panels it promised to keep | a user's second-monitor panel disappeared even with the option | the panel list is no longer cleared, the extras stay in the `/panels` array |
| 10 | a retry after a failed install allocated fresh plugin ids | orphaned plugin blocks accumulated after every failed run | existing plugins of the same module are adopted, unless another active panel uses them |
| 11 | **the array type was emitted once for all values** (follow-up report from the same machine: `There are 3 new values, but only 1 types could be determined.`) | the first fix stopped at `-f`: xfconf-query pairs types with values by position, so Whisker Menu `favorites` still failed while scalars and one-element arrays worked | `-t` now precedes **every** array value (`-a -t string -s a -t string -s b`), strings and ints alike; the mock enforces the pairing rule and an assertion compares the argv of a three-item array against the documented form |
| 12 | **the rendered stylesheet was invalid, so GTK dropped all of it** (reported from the desktop: no pill background at all, workspace switcher showing default numbers with a blue underline) | two defects: (a) `#@ID_PAGER@`/`#@ID_SYSTRAY@`/`#@ID_CLIPMAN@` rendered as bare numeric ids (`#6`, `#11`) — not valid CSS identifiers and not the widget names xfce4-panel uses; GTK discards a whole stylesheet it cannot parse; (b) `#XfcePanelWindow { background-color: transparent }` outranked `.xfce4-panel.background`, which would have erased the pill fill even with valid syntax | selectors now `#pager-<id>`, `#systray-<id>`, `#xfce4-clipman-plugin-<id>` (upstream naming `%s-%d`); the transparent override removed; `css_validate()` in `lib/common.sh` + `render-css.sh` refuses numeric-id selectors, unresolved markers and unbalanced braces; tests assert the rendered selectors, the fill rule and the guard itself |

---

## Known limitations

1. **No real-machine evidence.** Section C is empty by construction.
2. **`shellcheck` was not available**, so A1 (`bash -n`) is the only shell lint.
3. **Measurements are limited by the captures**: the desktop's bottom edge is
   cropped in all five screenshots, so the dock offset, the vertical scale and
   any bottom margin are unmeasurable (see `visual-specification.md` §7).
4. **Plank Reloaded is AUR/Chaotic-AUR only.** If neither repository offers it,
   the installer skips the dock and says so; it never substitutes.
5. **YAMIS is a Plasma icon theme.** It covers the applications it covers; GTK
   applications may fall back to hicolor icons. This is a visual difference,
   not an installation error.
6. **`catppuccin-gtk-theme-mocha` is AUR-only** and its upstream repository was
   archived in June 2024; the package still builds, but it will not receive
   updates.
7. **Status-tray tinting only reaches symbolic icons.** Applications that draw
   their own colours keep them.
8. **The second (vertical) dock in the reference is not implemented** — a
   documented scope decision (`visual-specification.md` §6.2).

---

## What a PASS will mean after section C is filled in

A `verify-desktop.sh` PASS plus a completed `manual-verification.md` means:
the packages are present, the session is X11/`xfconfd`-backed, three panels are
configured with the intended plugins, the stylesheet/theme/icons/font resolve
to real directories, the dock runs in the expected variant, the colour watcher
runs, and the visual pass matches — *for that machine, on that day*.

It will never mean "pixel-perfect". The reference screenshots are 1280 px wide
and partially cropped; the target is 1920 × 1080, and the details that cannot
be measured (font weight, dock theme, animation timing) are documented as
estimates rather than presented as facts.
