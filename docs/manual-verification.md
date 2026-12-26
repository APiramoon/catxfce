# Manual verification checklist

Everything below needs a **real XFCE 4.20 X11 session** on the target
CachyOS machine. It could not be executed in the environment where this
project was developed (no X server, no `xfce4-panel`, no `xfconfd`), so it is
deliberately left to you — and it is the reason no "desktop configured" claim is
made in this repository.

Work top to bottom; each block is independent. Suggested setup: 1920×1080,
one monitor, an existing XFCE session with at least one panel.

```bash
cd catxfce
./install.sh            # watch the output; note the backup directory it prints
```

## 1. Installer behaviour

- [ ] Pre-flight reports XFCE 4.20 and an X11 session (no false Wayland warning)
- [ ] The dependency list is either complete or names exactly the packages that were missing
- [ ] `sudo` is only requested for `pacman -S`, never for the configuration steps
- [ ] The installer prints a backup directory and `install.env` exists afterwards
- [ ] Exit code is 0 and the validation section ends with `installation complete`
- [ ] `./install.sh` a second time: no duplicate panels, still exit 0, `gtk.css` unchanged (`md5sum` before/after)
- [ ] `./install.sh --dry-run` changes nothing (`md5sum` of `install.env` and `gtk.css` unchanged)

## 2. Panel layout — the visual core

- [ ] Three separate floating panels at the **top**; none of them touches the screen edge
- [ ] Left pill: application menu button, workspace switcher, launchers
- [ ] Centre pill: clock/date only, horizontally centred on the screen
- [ ] Right pill: system tray, CPU/RAM readout, clipboard, volume — nothing oversized
- [ ] Gaps between the pills are equal and look like the reference (± a few pixels)
- [ ] Corners are rounded and the background is tinted/transparent, not a solid rectangle
- [ ] Icons are 22 px, rows 40 px, text is not clipped
- [ ] The clock is centred to the *pixel*: compare with a screenshot or `xfconf-query -c xfce4-panel -p /panels/panel-N/position`
- [ ] No panel disappears when a window is maximised on the active workspace (struts work)

## 3. Persistence

- [ ] `xfce4-panel --restart` keeps the layout
- [ ] Open and close the panel *Preferences* dialog without saving: layout unchanged
- [ ] Log out and back in: layout, dock and colours are unchanged
- [ ] Reboot: same

## 4. Panel styling

- [ ] Panel background, borders, active-workspace highlight and menu hover match the reference palette (Catppuccin Mocha)
- [ ] Your own rules in `~/.config/gtk-3.0/gtk.css` still apply (add `.xfce4-panel { }` outside the markers before the test)
- [ ] After selecting a different GTK theme the stylesheet is still visible (`scripts/render-css.sh` if not)
- [ ] Compositing is on; the panels are translucent over a bright wallpaper

## 5. Dynamic wallpaper colours

- [ ] `xfce4-panel-rice-colors --verbose` prints the detected wallpaper path and three hex colours
- [ ] Panel colours visibly match the wallpaper after `xfce4-panel --restart`
- [ ] Change the wallpaper (Settings → Desktop): within ~2 s the colours follow, one blink at most
- [ ] Switch workspace with a different wallpaper on each: colours follow
- [ ] Set a wallpaper that is a solid colour / very dark: colours stay readable (no black-on-black)
- [ ] Move the wallpaper file away: no crash, defaults stay, exit code 2
- [ ] Point it at a non-image (`--wallpaper /etc/hostname`): warning, defaults, exit 0
- [ ] `xfce4-panel-rice-watcher-toggle off` stops updates; `on` resumes them
- [ ] `pgrep -af wallpaper-watcher.sh` shows exactly one watcher, also after several logins
- [ ] CPU usage of the watcher is 0.0 % while idle (`top`)

## 6. Dock

- [ ] A bottom centred dock is visible, 40 px icons, transparent theme, zoom on hover
- [ ] Launchers open the expected applications
- [ ] After logout/reboot the dock starts on its own, exactly once (no double dock)
- [ ] `gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ position` → `'bottom'`
- [ ] If Plank Reloaded was installed: `plank --version` reports the reloaded build and the dock still behaves

## 7. Shortcuts

Press each combination with a window focused:

- [ ] `Super` → Whisker Menu
- [ ] `Super+E` → Thunar, `Super+Return` → terminal (your default one)
- [ ] `Super+D` → show desktop, `Super+L` → lock screen
- [ ] `Super+Space` → application finder, `Super+Tab` → window switcher
- [ ] `Super+1..4` → workspaces 1–4, `Super+Shift+1..4` → move window to workspace
- [ ] `Super+Left/Right` → tile, `Super+Up` → maximise, `Super+Down` → restore/minimise, `Super+Q` → close window
- [ ] Exactly 4 workspaces exist; renaming them in the settings does not break the bindings
- [ ] No binding collides with an existing one — if the installer reported
      `kept existing bindings for: …`, decide per binding whether to re-run with
      `--force-shortcuts`

## 8. Theme, icons, fonts

- [ ] `xfconf-query -c xsettings -p /Net/ThemeName` is a Catppuccin variant (or your conscious choice)
- [ ] Icon theme is YAMIS (or your conscious choice); no missing-icon placeholders in the tray
- [ ] Genmon widget shows CPU and RAM glyphs (no tofu boxes) — `ttf-firacode-nerd` present
- [ ] Your global font settings are unchanged compared to before the install

## 9. Things that must *not* have changed

- [ ] Your wallpaper is still the same image
- [ ] Your shell, terminal, browser, bootloader, drivers, network/proxy/DNS/firewall configuration are untouched (`git status` in your dotfiles repo, if any)
- [ ] No new packages beyond the documented list (`pacman -Qe --noconfirm | sort` diff)
- [ ] No file outside `~/.config/gtk-3.0/gtk.css`, `~/.config/autostart/`, `~/.config/plank/`, `~/.local/bin/`, `~/.local/share/xfce4-panel-rice/`, `~/.local/state/xfce4-panel-rice/` was modified

## 10. Reversibility

- [ ] `./uninstall.sh --dry-run` lists only project files and properties
- [ ] `./uninstall.sh` → panels are back to what they were, the rice block is gone from `gtk.css`, no wrappers left in `~/.local/bin`
- [ ] After logging out and back in, the session looks exactly like before the install
- [ ] `./install.sh && ./restore-backup.sh --latest` returns to the installed state
- [ ] `./uninstall.sh --purge` removes the state and backup directories

## 11. Report template

If something is off, capture:

```bash
xfce4-panel --version; echo "$XDG_SESSION_TYPE $DISPLAY"
xfce4-panel-rice-diagnose
xfconf-query -c xfce4-panel -l
xfconf-query -c xfce4-panel -p /panels/panel-1/position
cat ~/.local/state/xfce4-panel-rice/install.env
xdpyinfo | grep dimensions
```

…plus the exact step above that failed and, where visual, a screenshot.
