# Installation

Target: **CachyOS / Arch Linux, XFCE 4.20, X11, a single 1920×1080 monitor**
(the layout scales to other widths, see [Customization](customization.md)).

The installer is user-scoped: everything lands in your home directory and only
`pacman -S` runs through `sudo`. It never replaces XFCE, never touches
`/etc`, and it can be undone with [`uninstall.sh`](../uninstall.sh).

---

## 1. Quick start

```bash
git clone https://github.com/APiramoon/catxfce.git
cd catxfce
./install.sh            # asks before installing packages, then does everything
```

Afterwards:

```bash
xfce4-panel-rice-diagnose      # 60+ checks, exit 0 = healthy
```

Log out and back in once. That is only needed so that the dock, the colour
watcher and the shortcuts are all picked up by freshly started daemons — the
panel layout itself is already live when the installer finishes.

## 2. What the installer does

| Step | Action |
|------|--------|
| 1 | Pre-flight: not root, Arch-compatible distro, X11 session, `xfconfd` answering, `xfce4-panel` ≥ 4.16 |
| 2 | Dependency check via `pacman`/`PATH`/plugin `.desktop` files |
| 3 | Optional package installation (`pacman -S --needed`), AUR-only assets are only installed if a repository provides them |
| 4 | Timestamped backup of every file and every xfconf property it will touch |
| 5 | Copy the payload to `~/.local/share/xfce4-panel-rice/`, link four commands into `~/.local/bin/` |
| 6 | GTK theme / icon theme / compositing (only if available, otherwise a note) |
| 7 | Three top panels, 13 items (8 widgets + 5 transparent spacers), positions computed from the real screen width |
| 8 | Panel stylesheet in `~/.config/gtk-3.0/gtk.css` (managed block, your own rules stay untouched) |
| 9 | First run of the wallpaper colour system + autostart entry |
| 10 | Five workspaces + Super-key shortcuts (never overrides an existing binding unless you pass `--force-shortcuts`) |
| 11 | Plank **Reloaded** dock: variant detection, launchers, preferences, gap, autostart (skipped with a note if only classic Plank is installed) |
| 12 | `xfce4-panel --restart`, colour watcher start, state written to `~/.local/state/xfce4-panel-rice/install.env` |
| 13 | `scripts/validate.sh` — the installer exits with its exit code |

Re-running `./install.sh` is safe and is the normal way to update: panel ids,
plugin ids and the stylesheet block are reused, so no duplicate panels,
plugins or CSS blocks appear.

## 3. Options

```
./install.sh [options]

  -y, --yes              do not ask before installing packages
      --dry-run          show what would be done, change nothing
      --screen-width N   override the detected screen width
      --keep-extra-panels
                         keep panels that are not part of the rice active
      --force-shortcuts  override keyboard shortcuts that are already bound
      --dock-apps LIST   comma separated .desktop ids to pin in the dock
      --replace-css      overwrite gtk.css instead of updating the managed block
      --no-packages      never call pacman (only report missing packages)
      --no-theme         leave the GTK theme untouched
      --no-icons         leave the icon theme untouched
      --no-dock          leave Plank untouched
      --no-colors        install the colour system but do not run it now
      --no-shortcuts     do not touch the Super-key shortcuts
      --verbose
```

Typical variants:

```bash
# want the layout only, no package installs, no dock
./install.sh --no-packages --no-dock

# keep the theme/icons I already configured
./install.sh --no-theme --no-icons

# pin two extra applications in the dock
./install.sh --dock-apps "firefox.desktop,obsidian.desktop"

# look before you leap
./install.sh --dry-run --verbose
```

## 4. Dependencies

The installer reports what is missing and offers to install it. Package names
are Arch/CachyOS names; everything except the four AUR entries below is in the
official repositories.

### Required

| Package | Why |
|---------|-----|
| `xfce4-panel`, `xfconf`, `xfce4-session`, `xfwm4`, `xfce4-settings` | the desktop itself (already installed) |
| `python` | wallpaper colour extraction |
| `python-pillow` | decodes the wallpaper image |
| `x11-utils` | `xprop`, to find the active workspace |
| `util-linux` | `flock`, serialises colour updates |
| `xfce4-whiskermenu-plugin` | left panel application menu |
| `xfce4-genmon-plugin` | right panel CPU/RAM readout |
| `xfce4-clipman-plugin` | right panel clipboard history |
| `xfce4-pulseaudio-plugin` | right panel volume control |
| `ttf-firacode-nerd` (`extra`) | Nerd Font glyphs used by the widgets |

`xfce4-panel` itself provides the `clock`, `pager`, `separator` and `systray`
plugins, nothing extra is needed for those.

### Optional

| Package | Why | Source |
|---------|-----|--------|
| `plank-reloaded` | the dock from the reference screenshot (Plank Reloaded); binary is called `plank` | AUR, also in Chaotic-AUR |
| `plank-reloaded-git` | same dock, git build (Chaotic-AUR carries this one) | AUR / Chaotic-AUR |
| `catppuccin-gtk-theme-mocha` | Catppuccin Mocha GTK theme | AUR, upstream archived 2024-06 |
| `colloid-catppuccin-gtk-theme-git` | alternative Catppuccin-Mocha-flavoured GTK theme | AUR |
| `yamis-icon-theme-git` | YAMIS ("Yet Another Monochrome Icon Set") icon theme from the reference | AUR |
| `bibata-cursor-theme` | cursor theme that matches the screenshot | AUR |
| `libnotify` | `notify-send` for the colour watcher's messages | `extra` |

**Classic `plank` is deliberately *not* used.** It is in `extra` and takes the
same configuration, but it cannot reproduce the reference dock: it interprets
`gap-size` differently, has no `anchor-docklets` and ships no `Minimal` theme.
The installer therefore only ever installs `plank-reloaded` /
`plank-reloaded-git`, reports classic Plank when it finds it, and prints the
upgrade path (`sudo pacman -Rns plank && yay -S plank-reloaded`) instead of
silently swapping your dock. The two packages conflict; installing both is
impossible.

### 4.1 The dock — package, executable, verification

| fact | value |
| --- | --- |
| AUR packages | `plank-reloaded`, `plank-reloaded-git` (`provides`/`conflicts` `plank`) |
| executable | **`plank`** — the Reloaded build keeps the original name, so `command -v plank` says nothing about which one you have |
| GSettings schema | `net.launchpad.plank.dock.settings`, path `/net/launchpad/plank/docks/dock1/` (same schema ids as classic Plank) |
| how the rice tells them apart | `pacman -Qq plank-reloaded`, the Reloaded-only `anchor-docklets` key, the shipped `Minimal` theme |
| dependencies | `glib2` (gsettings), `gtk3`, `libgee`, `bamf`, `libx11`, `json-glib` — pulled in by the package |

```bash
# exists?        (this is the only reliable check)
pacman -Qq plank-reloaded plank-reloaded-git 2>/dev/null
gsettings list-keys net.launchpad.plank.dock.settings | grep -x anchor-docklets

# install (AUR)
yay -S plank-reloaded              # or: yay -S plank-reloaded-git

# switch from classic Plank (they conflict, one must go)
sudo pacman -Rns plank && yay -S plank-reloaded
```

The dock configuration itself is applied by `scripts/setup-dock.sh`, which can
be run on its own (it creates its own state directory) and supports
`--dock-variant auto|reloaded|classic`, `--gap-size N`, `--icon-size N`,
`--dry-run`.

### 4.2 Theme and icons — verify the paths, do not trust the name

A name in `xsettings` proves nothing; the directory has to exist. The two
packages install here:

| asset | package | installs to | the rice looks for |
| --- | --- | --- | --- |
| GTK theme | `catppuccin-gtk-theme-mocha` (v1.0.3) | `/usr/share/themes/catppuccin-mocha-<accent>-standard+default` (lowercase, `+`-separated, **no** `Dark` suffix; `<accent>` is `mauve`, `blue`, …) | a directory containing `gtk-3.0/gtk.css` |
| icons | `yamis-icon-theme-git` | `/usr/share/icons/yet-another-monochrome-icon-set` (the whole upstream repo) | a directory containing `index.theme` |

```bash
# what is actually installed
ls -d /usr/share/themes/*catppuccin* ~/.themes/*catppuccin* ~/.local/share/themes/*catppuccin* 2>/dev/null
ls -d /usr/share/icons/*monochrome* /usr/share/icons/yamis* ~/.icons/* 2>/dev/null
test -f /usr/share/themes/catppuccin-mocha-mauve-standard+default/gtk-3.0/gtk.css && echo theme-ok
test -f /usr/share/icons/yet-another-monochrome-icon-set/index.theme && echo icons-ok

# what the session uses right now
xfconf-query -c xsettings -p /Net/ThemeName
xfconf-query -c xsettings -p /Net/IconThemeName

# set them by hand (the installer does this only with --theme/--icons)
xfconf-query -c xsettings -p /Net/ThemeName -s "catppuccin-mocha-mauve-standard+default"
xfconf-query -c xsettings -p /Net/IconThemeName -s "yet-another-monochrome-icon-set"
```

`scripts/apply-theme.sh` performs exactly these checks before it changes
anything and prints the directory it resolved; older naming
(`Catppuccin-Mocha-*` in `~/.local/share/themes`, `yamis*` icon directories) is
accepted too. YAMIS is a Plasma icon set: GTK applications may fall back to
hicolor for icons the set does not carry — a visual difference, not an
installation error.

If an AUR-only asset is missing, the installer does **not** build it — it
prints the `yay -S …` command and continues with the rest of the rice, which
works fine with any dark theme/icon set.

## 5. Where things go

| Path | Content |
|------|---------|
| `~/.local/share/xfce4-panel-rice/` | installed copy of `config/`, `scripts/`, `genmon/`, `lib/` |
| `~/.local/bin/xfce4-panel-rice-colors` | apply the wallpaper colours once |
| `~/.local/bin/xfce4-panel-rice-watcher` | the foreground watcher (autostart runs it) |
| `~/.local/bin/xfce4-panel-rice-watcher-toggle` | `on` / `off` / `status` / toggle |
| `~/.local/bin/xfce4-panel-rice-diagnose` | `scripts/validate.sh` |
| `~/.local/state/xfce4-panel-rice/install.env` | what the install changed (panel/plugin ids, geometry) |
| `~/.local/state/xfce4-panel-rice/xfconf-previous.tsv` | every xfconf property as it was before the install |
| `~/.local/state/xfce4-panel-rice/backups/<timestamp>/` | XML + `gtk.css` + plank backups |
| `~/.local/state/xfce4-panel-rice/dock-previous.tsv` | plank GSettings values before the install |
| `~/.config/gtk-3.0/gtk.css` | panel stylesheet (one managed block) |
| `~/.config/autostart/xfce4-panel-rice-colors.desktop` | starts the colour watcher |
| `~/.config/autostart/xfce4-panel-rice-dock.desktop` | starts the dock (only if no plank autostart exists) |
| `~/.config/plank/dock1/launchers/*.dockitem` | dock launchers (and the separator) created by the installer |
| `~/.config/catxfce/weather.conf` | **optional, created by you** — `LAT=` / `LON=` for the temperature widget; without it the widget shows `--°` and makes no network request |

No system file is modified. No network, DNS, firewall, bootloader, driver,
shell or browser configuration is read or written.

## 6. If the installation stops halfway

A configuration error aborts the run on purpose — a half-applied panel layout
must never be reported as complete. The installer prints

```
xfconf-query failed: xfce4-panel/plugins/plugin-28/favorites (string[]): <xfconf's own message> [command: xfconf-query …]
```

and then a short recovery banner. What to do:

1. **Read the message.** It names the channel + property, the value type, quotes
   xfconf's error text and prints the exact command. That is usually enough to
   see whether it is a permission problem, a missing schema or a stale XFCE
   session.
2. **Rerun `./install.sh`.** Every step is idempotent: panels and plugin ids that
   already exist are adopted (a plugin is only reused when its module matches
   and no other active panel needs it), files are overwritten with identical
   content and a new timestamped backup is written next to the old ones. A
   retry after a failure therefore does not duplicate panels, plugins or CSS
   blocks.
3. **Or roll back:** `./restore-backup.sh --latest` re-applies the most recent
   backup, `./uninstall.sh` restores everything recorded in
   `~/.local/state/xfce4-panel-rice/`.

Nothing is deleted on failure: the backup directory of the aborted run stays on
disk (`~/.local/state/xfce4-panel-rice/backups/<timestamp>/`), as do all
previous ones.

A failure that is *not* the installer's fault (no `xfconfd`, missing
`xfce4-panel`, running as root, Wayland session) is caught in the pre-flight
checks before anything is written.

## 7. Uninstall / restore

```bash
./uninstall.sh            # asks once, then removes everything and restores
./uninstall.sh --dry-run  # show what would be removed
./uninstall.sh --purge    # also delete the backups in ~/.local/state
```

`uninstall.sh` replays `xfconf-previous.tsv` in reverse order, so panels,
plugins, shortcuts, workspace count, theme and compositing return to their
previous values, including properties that did not exist before (they are
removed again). Your own `gtk.css` rules stay; the rice block is stripped.

To roll back to an earlier state instead (for example after a broken
experiment):

```bash
./restore-backup.sh --list     # show the backups
./restore-backup.sh --latest   # restore the newest one
./restore-backup.sh --dir ~/.local/state/xfce4-panel-rice/backups/20260101T120000Z
```

Backups contain the four xfconf XML channels, `gtk.css` and the plank
configuration; they are re-applied through `xfconf-query` (an XML file cannot
simply be copied back while `xfconfd` is running). The script stops the panel
for the import and starts it again afterwards; log out/in once so that every
daemon re-reads its channel.

## 8. Things worth knowing

* **X11 only.** On a Wayland session the installer refuses to run — the rice
  relies on Xfwm4 key grabs and `xprop`.
* **Existing panels** are reused when possible. Panels that do not fit the
  three-panel layout are detached from the active panel list (their
  configuration is kept) and restored by the uninstaller. Use
  `--keep-extra-panels` if you would rather keep them visible.
* **Your wallpaper is never changed.** The rice only reads it.
* **The panel blinks once** when a new wallpaper colour set is applied; the
  watcher suppresses restarts when the colour change is below 1.5 %.
* **Multi-monitor**: the geometry uses the primary output's width. On mixed
  setups set `RICE_SCREEN_WIDTH=1920 ./install.sh` or use `--screen-width`.
* **The dock is Plank Reloaded.** Classic Plank is detected and reported, never
  installed or silently used as a replacement (`§4.1`).
* **Five workspaces** are created because the reference's pager shows five
  dots; `Super+1..5` and `Super+Shift+1..5` switch and move windows.
* **The dock's 19 px float offset is a choice, not a measurement** — every
  reference screenshot crops the desktop below the dock. `scripts/setup-dock.sh
  --gap-size 0` makes the dock sit flush.
