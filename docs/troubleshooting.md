# Troubleshooting

Start here:

```bash
xfce4-panel-rice-diagnose            # full report
xfce4-panel-rice-diagnose --quiet    # only failures and warnings
```

Exit code 0 means nothing failed (warnings are allowed). The report covers
state, panels, plugins, stylesheet, widgets, colours/autostart, shortcuts,
theme/fonts/compositing and the dock.

Useful raw sources:

```bash
cat ~/.local/state/xfce4-panel-rice/install.env          # what was installed
cat ~/.local/state/xfce4-panel-rice/xfconf-previous.tsv  # previous values
xfconf-query -c xfce4-panel -l                           # every panel property
xfconf-query -c xfce4-panel -p /panels                   # active panels
xfconf-query -c xfce4-panel -p /plugins/plugin-3         # which module is plugin-3
```

---

## The installer stops in the pre-flight check

| Message | Cause / fix |
|---|---|
| `do not run this installer as root` | run it as your user; only `pacman` uses `sudo` |
| `this installer targets CachyOS / Arch Linux` | package names are Arch-specific. `RICE_TEST_MODE=1` skips the check — it is only meant for the test harness |
| `a Wayland session was detected` | pick *Xfce Session (X11)* in the display manager |
| `no X11 display found (DISPLAY is empty)` | run the installer from a terminal **inside** the XFCE session, not over a bare SSH shell |
| `xfconf is not answering` | `xfconfd` is not running. Log into XFCE first; check with `xfconf-query -c xfce4-panel -l` |

## Panels are missing, overlapping or in the wrong place

```bash
xfconf-query -c xfce4-panel -p /panels/panel-1/position
xfconf-query -c xfce4-panel -p /panels/panel-1/length
```

* **Wrong screen width detected** — the geometry is computed from the primary
  output. Re-run with the right value:
  `RICE_SCREEN_WIDTH=2560 ./install.sh` or `./install.sh --screen-width 2560`.
* **Panels overlap** — your configured lengths are wider than the screen; the
  script shrinks them proportionally, but if you edited `layout.conf` yourself,
  raise `RICE_PANEL_GAP` or lower the lengths.
* **An old panel is in the way** — panels that do not belong to the rice are
  detached from the active list. Bring them back with
  `./uninstall.sh`, or keep them from the start with `--keep-extra-panels`.
* **Panels moved after a settings-dialog visit** — press *Restore* in the panel
  properties, or simply re-run `scripts/apply-panels.sh`.
* **Nothing happens after `xfce4-panel --restart`** — check
  `xfconf-query -c xfce4-panel -p /panels` is not empty; an empty array means
  no panel is active. Re-run the installer.

## The panel looks flat / square / unstyled

1. Is the file there and non-empty?

   ```bash
   grep -c 'xfce4-panel-rice' ~/.config/gtk-3.0/gtk.css
   ```

2. GTK3 only reads that file at *panel* start: `xfce4-panel --restart`.
3. Rounded corners and transparency need compositing:

   ```bash
   xfconf-query -c xfwm4 -p /general/use_compositing        # must be true
   ```

   (Settings → Window Manager (Advanced) → *Enable display compositing*.)
4. A GTK theme with `!important` rules for `.xfce4-panel` can win over the
   stylesheet. Re-run `scripts/render-css.sh` after selecting the theme.

## Colours do not follow the wallpaper

```bash
xfce4-panel-rice-colors --verbose          # what does it see?
xfce4-panel-rice-watcher-toggle status     # off?
pgrep -af wallpaper-watcher.sh             # running?
```

| Symptom | Cause / fix |
|---|---|
| `python3/Pillow missing` in the report | `sudo pacman -S --needed python-pillow` |
| `Couldn't get the active wallpaper` (exit 2) | xfce4-desktop has no `last-image` for the current workspace, or the image was moved. Set a wallpaper; the defaults stay in place meanwhile |
| `GTK CSS file not found` (exit 3) | run `./install.sh` (or `scripts/render-css.sh`) first — the colour system edits the managed block, it does not create the file |
| Colours change but the panel keeps the old look | the panel was not restarted; the watcher restarts it only when the change is above 1.5 %. Run `xfce4-panel --restart` once |
| Nothing happens when the wallpaper changes | the watcher is off (`toggle on`), or the wallpaper was changed by an application that writes to a different channel — check with `xfconf-query -m -c xfce4-desktop` while switching |
| Two watchers running | `pkill -f wallpaper-watcher.sh` then toggle on again; the watcher itself uses `flock`, so the second one exits immediately |

## Wallpaper is not the one I set

The rice never writes to `xfce4-desktop`. If the wallpaper changed, something
else did it — check `xfconf-query -c xfce4-desktop -l` and
`./restore-backup.sh --latest` to get the channel back to the backup.

## Shortcuts do nothing / something else opens

XFCE has two shortcut namespaces; the panel rice uses both
(`/commands/custom/…` for applications, `/xfwm4/custom/…` for window actions).
A binding that is grabbed by another application or by Xfwm4 for a different
action wins.

```bash
xfconf-query -c xfce4-keyboard-shortcuts -l | grep -i super
```

* The installer *skips* bindings that already existed and prints
  `kept existing bindings for: …`. Re-run with `--force-shortcuts` to override.
* `Super` alone: some setups bind it in the *window manager* namespace
  (`xfwm4/custom/Super`). Remove that one in Settings → Keyboard → Application
  Shortcuts, or run `./install.sh --force-shortcuts`.
* `Super+1..5` need five workspaces: `xfconf-query -c xfwm4 -p /general/workspace_count`
  must print `5` (the centre pill shows one dot per workspace). Change it in
  Settings → Workspaces, or re-run `scripts/apply-shortcuts.sh`.
* After a change, `xfsettingsd` re-registers grabs automatically; a logout is
  the reliable way to make every grab active.

## `xfconf-query failed: …favorites (string[])` / `Unknown option -f`

Fixed in this repository; you only see it on an older checkout.

**Cause.** The shared helper in `lib/common.sh` forced arrays with `-f`, which
`xfconf-query` does not have (the option is `-a` / `--force-array`). Every
array write therefore failed on a real system:

```
xfce4-panel/plugins/plugin-28/favorites          string[]
xfce4-panel/panels/panel-1/plugin-ids            int[]
xfce4-panel/panels                               int[]
xfwm4/general/workspace_names                    string[]
```

The installer stopped at the first one (Whisker Menu favourites), which is
why the failure looked like a Whisker Menu problem.

**Check whether the array write works on your machine:**

```bash
# -a creates an array even for a single value; -f must fail
xfconf-query -c xfce4-panel -p /tmp/xfconf-test -t string -s one -a -n && \
    xfconf-query -c xfce4-panel -p /tmp/xfconf-test && \
    xfconf-query -c xfce4-panel -p /tmp/xfconf-test -r
xfconf-query -c xfce4-panel -p /tmp/xfconf-test -t string -s one -f
# -> "Unknown option -f" is correct: that flag does not exist
```

**Recover a stopped installation:** see
[installation.md](installation.md#6-if-the-installation-stops-halfway).

## `There are 3 new values, but only 1 types could be determined.`

Also fixed in this repository; you only see it on a checkout between the two
fixes.

**Cause.** `xfconf-query` pairs its type list with its value list by position:
every `-s` needs its own `-t`. Writing an array as

```bash
# wrong - one type, three values: rejected by xfconf
xfconf-query -c xfce4-panel -p /plugins/plugin-26/favorites -a -t string \
    -s xfce4-terminal.desktop -s thunar.desktop -s firefox.desktop
```

fails even though `-a` is correct. The form xfconf expects is

```bash
xfconf-query -c xfce4-panel -p /plugins/plugin-26/favorites -a \
    -t string -s xfce4-terminal.desktop \
    -t string -s thunar.desktop \
    -t string -s firefox.desktop
```

Scalar properties and one-element arrays are not affected (one value, one
type), which is why the failure only showed up on multi-entry arrays such as the
Whisker Menu favourites, `/panels/panel-N/plugin-ids` and the workspace names.

**Check it on your machine:**

```bash
xfconf-query -c xfce4-panel -p /tmp/t3 -a -t string -s a -s b ; echo "exit=$?"   # -> 1
xfconf-query -c xfce4-panel -p /tmp/t3 -a -t string -s a -t string -s b -n
xfconf-query -c xfce4-panel -p /tmp/t3                                          # -> 2 items
xfconf-query -c xfce4-panel -p /tmp/t3 -r
```

## The panel has no background (text and icons float on the wallpaper)

The pill fill, the rounded corners and the whole panel theme come from
`~/.config/gtk-3.0/gtk.css`. GTK3 has no partial failure mode: a stylesheet it
cannot parse is **discarded as a whole, without a visible error**, so one bad
selector removes every rule in the file.

Two selectors in the rice used to be wrong and are fixed now:

* `#XfcePanelWindow { background-color: transparent; }` — an id selector
  outranks `.xfce4-panel.background`, so this erased the fill. If you trimmed
  the file yourself, keep the `background-color` only on
  `.xfce4-panel.background`.
* plugin widgets were addressed as `#26`; xfce4-panel names them
  `<module>-<id>` (upstream: `g_strdup_printf ("%s-%d", name, id)`), so the
  selector has to be `#pager-26`, `#systray-11`, `#xfce4-clipman-plugin-17`.
  A bare `#26` is not even valid CSS.

**Re-render and restart:**

```bash
./scripts/render-css.sh            # rewrites the managed block, validates it
xfce4-panel --restart             # or log out and back in
xfce4-panel -m -c xfce4-panel     # watch property changes while you poke
```

`render-css.sh` now refuses to write a file with a numeric id selector, an
unresolved `@ID_…@` marker or unbalanced braces, so this cannot come back
silently. GTK's own diagnosis, if anything else is wrong, is printed by the
panel at start: run `xfce4-panel --restart` from a terminal and look for
`Theme parsing error:` lines.

## The workspace switcher shows numbers instead of dots

Same root cause as above: the dot styling lives in `#pager-<id> button` and was
lost with the rest of the stylesheet. Fix the stylesheet (see the entry above),
then restart the panel. Note that the dots are 10 px circles with
`font-size: 0px`; if you see numbers, the rule is not applying.

## The dock does not appear

```bash
command -v plank                 # installed?
pgrep -af plank                  # running?
ls ~/.config/plank/dock1/launchers
gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ position
```

* Not installed: install **Plank Reloaded** (`yay -S plank-reloaded`, or
  `plank-reloaded-git` from Chaotic-AUR), then `./install.sh --no-packages`.
  Do **not** install classic `plank` from `extra`: it conflicts with Reloaded
  and cannot reproduce the reference dock (no screen-edge gap, no
  `anchor-docklets`).
* Wrong build: `gsettings list-keys net.launchpad.plank.dock.settings | grep -x anchor-docklets`
  prints a key only on Plank Reloaded. Switch with
  `sudo pacman -Rns plank && yay -S plank-reloaded` and re-run
  `./scripts/setup-dock.sh`.
* Installed but not running: `plank &` once; it is started at login by
  `~/.config/autostart/xfce4-panel-rice-dock.desktop` (installed only if no
  plank autostart existed before).
* Empty dock: launchers are only pinned for applications that exist. Add yours
  with `./install.sh --dock-apps "app.desktop"`.
* The dock is hidden behind the panel: both want the bottom edge — the rice
  panels are at the top, so check *Dock Preferences → Position* and
  `restrict-to-monitor`.

## Text/glyphs show up as boxes

`ttf-firacode-nerd` is missing (the genmon widget and some labels use Nerd Font
glyphs):

```bash
sudo pacman -S --needed ttf-firacode-nerd
fc-cache -f
```

The rice never edits your global font configuration.

## What did the install actually change?

```bash
column -t -s $'\t' ~/.local/state/xfce4-panel-rice/xfconf-previous.tsv | less
ls ~/.local/state/xfce4-panel-rice/backups/
```

Each line is `channel ⇥ path ⇥ type ⇥ present|absent ⇥ value`. `absent` means
the property did not exist before the install and will be deleted again by the
uninstaller.

## Undo

```bash
./uninstall.sh --dry-run    # what would happen
./uninstall.sh              # restore previous values, remove the files
./restore-backup.sh --latest  # or roll back to the backup taken at install time
```

If a daemon still shows old values after either command, log out and back in —
`xfwm4` and `xfsettingsd` keep their settings in memory.

## Reporting a problem

Include the output of `xfce4-panel-rice-diagnose`, `xfce4-panel --version`,
`echo $XDG_SESSION_TYPE`, and the relevant part of
`~/.local/state/xfce4-panel-rice/install.env`. Please do not paste your whole
`~/.config`.
