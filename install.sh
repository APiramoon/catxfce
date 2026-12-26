#!/usr/bin/env bash
#
# xfce4-panel-rice — installer for CachyOS / Arch + XFCE 4.20 (X11)
#
# Recreates the three floating top panels, the panel stylesheet, the dynamic
# wallpaper colours, the Plank dock and the Super-key navigation shortcuts
# from https://github.com/zFlowy/xfce4-panel-rice and the reference
# screenshot.
#
# The installer is user-scope, idempotent and reversible:
#   * it never touches network, firewall, bootloader, drivers, shells or
#     other unrelated settings,
#   * it backs up every file and every xfconf property it changes,
#   * running it twice updates the existing layout instead of adding panels.
#
# Usage: ./install.sh [options]   (see --help)

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$SELF_DIR"
# shellcheck source=lib/common.sh
. "$RICE_ROOT/lib/common.sh"

RICE_VERSION="1.0.0"

# ---------------------------------------------------------------------------
# Options
# ---------------------------------------------------------------------------
ASSUME_YES=0
DRY_RUN=0
DO_PACKAGES=1
DO_THEME=1
DO_ICONS=1
DO_DOCK=1
DO_COLORS=1
DO_SHORTCUTS=1
KEEP_EXTRA_PANELS=0
FORCE_SHORTCUTS=0
REPLACE_CSS=0
SCREEN_WIDTH=""
DOCK_APPS=""

usage() {
    cat <<'EOF'
xfce4-panel-rice installer

Usage: ./install.sh [options]

  -y, --yes              do not ask before installing packages
      --dry-run          show what would be done, change nothing
      --screen-width N   override the detected screen width (default: autodetect)
      --keep-extra-panels
                         keep panels that are not part of the rice active
                         (they will overlap the layout — off by default)
      --force-shortcuts  override keyboard shortcuts that are already bound
      --dock-apps LIST   comma separated .desktop ids to pin in the dock
      --replace-css      overwrite ~/.config/gtk-3.0/gtk.css instead of
                         updating the managed block inside it
      --no-packages      never call pacman (only report missing packages)
      --no-theme         leave the GTK theme untouched
      --no-icons         leave the icon theme untouched
      --no-dock          leave Plank untouched
      --no-colors        install the colour system but do not run it now
      --no-shortcuts     do not touch the Super-key shortcuts
      --verbose          more output
  -h, --help             this help

Everything is user-scoped; sudo is only used for `pacman -S`.
Uninstall with ./uninstall.sh, restore the backups with ./restore-backup.sh.
EOF
}

while [ $# -gt 0 ]; do
    case $1 in
        -y|--yes) ASSUME_YES=1 ;;
        --dry-run) DRY_RUN=1 ;;
        --screen-width) shift; SCREEN_WIDTH="${1:?--screen-width needs a value}" ;;
        --keep-extra-panels) KEEP_EXTRA_PANELS=1 ;;
        --force-shortcuts) FORCE_SHORTCUTS=1 ;;
        --dock-apps) shift; DOCK_APPS="${1:?--dock-apps needs a value}" ;;
        --replace-css) REPLACE_CSS=1 ;;
        --no-packages) DO_PACKAGES=0 ;;
        --no-theme) DO_THEME=0 ;;
        --no-icons) DO_ICONS=0 ;;
        --no-dock) DO_DOCK=0 ;;
        --no-colors) DO_COLORS=0 ;;
        --no-shortcuts) DO_SHORTCUTS=0 ;;
        --verbose) RICE_VERBOSE=1; export RICE_VERBOSE ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (see --help)" ;;
    esac
    shift
done

[ -n "$SCREEN_WIDTH" ] && export RICE_SCREEN_WIDTH="$SCREEN_WIDTH"

export RICE_DATA_DIR="${RICE_DATA_DIR:-$RICE_DATA_DIR_DEFAULT}"
export RICE_STATE_DIR="${RICE_STATE_DIR:-$RICE_STATE_DIR_DEFAULT}"
export RICE_BIN_DIR="${RICE_BIN_DIR:-$RICE_BIN_DIR_DEFAULT}"

SUDO=""
if [ "$(id -u)" != "0" ] && have_cmd sudo; then SUDO="sudo"; fi

confirm() { # confirm <question>
    [ "$ASSUME_YES" = 1 ] && return 0
    [ -t 0 ] || return 1
    local answer
    read -r -p "$1 [Y/n] " answer
    case ${answer:-y} in y|Y|yes|YES|'') return 0 ;; *) return 1 ;; esac
}

# ---------------------------------------------------------------------------
# Recovery hint on failure
# ---------------------------------------------------------------------------
# A configuration error aborts the run (the xfconf helper reports the exact
# property).  This banner makes sure the user also learns how to get out of the
# half-applied state; it never changes the exit status and stays quiet on
# success and on --dry-run.
install_failed_hint() {
    local rc=$?
    [ "$rc" -eq 0 ] && return 0
    [ "${DRY_RUN:-0}" = 1 ] && return 0
    warn ""
    warn "installation stopped (exit ${rc}) — nothing was reported as complete."
    warn "how to continue:"
    warn "  1. the message above names the failing xfconf property, prints"
    warn "     xfconf's own error text and the command that was run"
    warn "  2. fix the cause and rerun ./install.sh — it is idempotent and adopts"
    warn "     panels/plugins that already exist instead of duplicating them"
    warn "  3. to roll back instead: ./restore-backup.sh --latest"
    if [ -n "${BACKUP_DIR:-}" ] && [ -d "${BACKUP_DIR:-}" ]; then
        warn "  backups written by this run: ${BACKUP_DIR}"
    fi
    return 0
}
trap install_failed_hint EXIT

# ---------------------------------------------------------------------------
# 1. Pre-flight
# ---------------------------------------------------------------------------
step "Pre-flight checks"

if [ "$(id -u)" = "0" ]; then
    die "do not run this installer as root — it configures the *user* session.
     Run it as your normal user; it will ask for sudo only to install packages."
fi

OS_ID="" OS_LIKE="" OS_NAME=""
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    OS_ID=${ID:-}; OS_LIKE=${ID_LIKE:-}; OS_NAME=${PRETTY_NAME:-$OS_ID}
fi

if [ -n "${RICE_TEST_MODE:-}" ]; then
    # Used by tests/run-tests.sh: the mock xfconf/gsettings/panel binaries are
    # exercised on a machine that is neither Arch nor running X11.
    warn "RICE_TEST_MODE is set — skipping distribution, session and pacman checks"
    OS_ID=${OS_ID:-cachyos}; OS_NAME=${OS_NAME:-"test mode"}
    have_cmd xfconf-query || die "test mode still needs xfconf-query (mock) on PATH"
else
    case " $OS_ID $OS_LIKE " in
        *arch*|*cachyos*) ok "distribution: ${OS_NAME:-unknown} (Arch compatible)" ;;
        *) die "this installer targets CachyOS / Arch Linux, found '${OS_NAME:-unknown}'.
     Refusing to continue — package names and paths would be wrong." ;;
    esac
    have_cmd pacman || die "pacman not found — is this really an Arch-based system?"

    # session must be an X11 XFCE session
    if [ -n "${WAYLAND_DISPLAY:-}" ] || [ "${XDG_SESSION_TYPE:-}" = "wayland" ]; then
        die "a Wayland session was detected. This rice targets X11:
     log out, pick the 'Xfce Session (X11)' entry, log in and run the installer again."
    fi
    if [ -z "${DISPLAY:-}" ]; then
        die "no X11 display found (DISPLAY is empty).
     Run the installer from a terminal inside your XFCE session."
    fi
    if ! xfconf-query -c xfce4-panel -l >/dev/null 2>&1; then
        die "xfconf is not answering. Make sure xfconfd is running (you are logged
     into an XFCE session) and try again."
    fi
    ok "X11 session with a running xfconf daemon"
fi

PANEL_VERSION=$(xfce4-panel --version 2>/dev/null | head -1 || true)
XFCE_MAJOR_MINOR=$(printf '%s' "$PANEL_VERSION" | sed -n 's/.* \([0-9]\+\.[0-9]\+\).*/\1/p')
if [ -z "$XFCE_MAJOR_MINOR" ]; then
    warn "could not detect the xfce4-panel version — assuming 4.20"
    XFCE_MAJOR_MINOR="4.20"
else
    ok "xfce4-panel ${PANEL_VERSION#xfce4-panel } (Xfce ${XFCE_MAJOR_MINOR})"
fi
case $XFCE_MAJOR_MINOR in
    4.20|4.19|4.18|4.17|4.16) : ;;
    *) warn "this installer is validated against XFCE 4.20; ${XFCE_MAJOR_MINOR} may need manual tweaks" ;;
esac

# ---------------------------------------------------------------------------
# 2. Dependencies
# ---------------------------------------------------------------------------
step "Dependencies"

declare -a NEEDED_PKGS=() MISSING_HINTS=() MISSING_PKGS=()
add_missing() { # add_missing <package> <human readable reason> <check-command...>
    local pkg=$1 reason=$2; shift 2
    MISSING_PKGS+=("$pkg")
    MISSING_HINTS+=("$pkg — $reason")
}

plugin_desktop_present() { # plugin_desktop_present <desktop-name>
    local dir
    for dir in "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" "$HOME/.local/share"; do
        local IFS=:
        for d in $dir; do
            [ -f "$d/xfce4/panel/plugins/$1" ] && return 0
        done
    done
    return 1
}

# commands
for cmd in xfconf-query xfce4-panel python3 xprop flock; do
    if ! have_cmd "$cmd"; then
        case $cmd in
            python3) add_missing python "required for the wallpaper colour system" ;;
            xprop)   add_missing x11-utils "xprop is needed to read the active workspace" ;;
            flock)   add_missing util-linux "flock serialises colour updates" ;;
            *)       add_missing "$cmd" "required" ;;
        esac
    fi
done

# python modules
if have_cmd python3 && ! python3 -c 'import PIL' >/dev/null 2>&1; then
    add_missing python-pillow "Pillow is required to extract colours from the wallpaper"
fi

# panel plugins
plugin_desktop_present genmon.desktop || add_missing xfce4-genmon-plugin "CPU/RAM widget (Generic Monitor)"
plugin_desktop_present whiskermenu.desktop || add_missing xfce4-whiskermenu-plugin "application menu button"
plugin_desktop_present xfce4-clipman-plugin.desktop || add_missing xfce4-clipman-plugin "clipboard manager in the right panel"
plugin_desktop_present pulseaudio.desktop || add_missing xfce4-pulseaudio-plugin "volume control in the right panel"

# optional but strongly recommended
have_cmd notify-send || NEEDED_PKGS+=(libnotify)
if have_cmd fc-list && ! grep -qi 'FiraCode Nerd Font' < <(fc-list 2>/dev/null); then
    NEEDED_PKGS+=(ttf-firacode-nerd)
fi

if [ ${#MISSING_PKGS[@]} -eq 0 ]; then
    ok "all required components present"
else
    warn "missing components:"
    for hint in "${MISSING_HINTS[@]}"; do printf '     - %s\n' "$hint" >&2; done
fi

# ---------------------------------------------------------------------------
# 3. Packages
# ---------------------------------------------------------------------------
install_packages() { # install_packages <pkg...>
    [ $# -gt 0 ] || return 0
    local pkgs=("$@")
    log "  sudo pacman -S --needed ${pkgs[*]}"
    if [ "$DRY_RUN" = 1 ]; then return 0; fi
    $SUDO pacman -S --needed "${pkgs[@]}" || return 1
}

step "Packages"
if [ ${#MISSING_PKGS[@]} -gt 0 ]; then
    if [ "$DO_PACKAGES" = 0 ]; then
        warn "--no-packages given: install these manually: ${MISSING_PKGS[*]}"
    elif confirm "Install the missing packages now (${MISSING_PKGS[*]})?"; then
        install_packages "${MISSING_PKGS[@]}" || warn "package installation failed — continuing"
    else
        warn "skipped package installation; the rice may be incomplete"
    fi
fi

if [ ${#NEEDED_PKGS[@]} -gt 0 ]; then
    if [ "$DO_PACKAGES" = 1 ]; then
        if confirm "Install recommended packages (${NEEDED_PKGS[*]})?"; then
            install_packages "${NEEDED_PKGS[@]}" || warn "recommended packages not installed"
        fi
    fi
fi

# Optional AUR-only assets: only installed when the package is available in a
# configured repository (CachyOS ships Chaotic-AUR, which carries both).
pacman_has_pkg() {
    [ -n "${RICE_TEST_MODE:-}" ] && return 1
    pacman -Si "$1" >/dev/null 2>&1
}

# Catppuccin Mocha: AUR-only (upstream catppuccin/gtk is archived).  The AUR
# package installs /usr/share/themes/catppuccin-mocha-<accent>-standard+default,
# i.e. *lowercase* names - compare case-insensitively, never assume a name.
catppuccin_theme_dir() {
    local d
    for d in /usr/share/themes "$HOME/.local/share/themes" "$HOME/.themes" \
             /usr/local/share/themes; do
        [ -d "$d" ] || continue
        find "$d" -maxdepth 1 -mindepth 1 -type d -iname '*catppuccin*mocha*' -print -quit 2>/dev/null
    done
}
if [ "$DO_THEME" = 1 ] && [ -z "$(catppuccin_theme_dir)" ]; then
    if pacman_has_pkg catppuccin-gtk-theme-mocha; then
        if [ "$DO_PACKAGES" = 1 ] && confirm "Install catppuccin-gtk-theme-mocha (AUR/Chaotic-AUR)?"; then
            install_packages catppuccin-gtk-theme-mocha || warn "could not install the theme"
        fi
    else
        warn "Catppuccin Mocha is not available in your configured repositories."
        warn "  AUR: yay -S catppuccin-gtk-theme-mocha   (or catppuccin-gtk-theme-git)"
        warn "  The theme is applied only if its directory exists - see"
        warn "  docs/installation.md#theme-and-icons."
    fi
fi

# YAMIS: AUR-only (yamis-icon-theme-git).  The AUR package installs the icon
# theme under the directory name `yet-another-monochrome-icon-set`, *not*
# `YAMIS` - that directory name is what xsettings needs, so both are accepted.
yamis_icon_dir() {
    local d found
    for d in /usr/share/icons "$HOME/.local/share/icons" "$HOME/.icons" \
             /usr/local/share/icons; do
        [ -d "$d" ] || continue
        found=$(find "$d" -maxdepth 1 -mindepth 1 -type d \
            \( -iname 'yamis*' -o -iname 'yet-another-monochrome-icon-set' \) \
            -print -quit 2>/dev/null)
        [ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
    done
}
if [ "$DO_ICONS" = 1 ] && [ -z "$(yamis_icon_dir)" ]; then
    if pacman_has_pkg yamis-icon-theme-git; then
        if [ "$DO_PACKAGES" = 1 ] && confirm "Install yamis-icon-theme-git (AUR/Chaotic-AUR)?"; then
            install_packages yamis-icon-theme-git || warn "could not install YAMIS"
        fi
    else
        warn "YAMIS is not available in your configured repositories."
        warn "  AUR: yay -S yamis-icon-theme-git"
        warn "  Installs ~/.local/share/icons/yet-another-monochrome-icon-set"
    fi
fi

# ---------------------------------------------------------------------------
# Dock packages: Plank Reloaded first, classic Plank never silently
# ---------------------------------------------------------------------------
# The reference rice uses Plank Reloaded (zquestz/plank-reloaded).  Verified
# facts that shape this block:
#   * Reloaded installs the *same* binary name (`plank`) and the *same*
#     GSettings schema (net.launchpad.plank[.dock.settings]) as classic Plank,
#     so `command -v plank` says nothing about which one is installed;
#   * the AUR packages are `plank-reloaded` (release) and `plank-reloaded-git`,
#     both `Conflicts: plank` + `Provides: plank` — they cannot coexist with
#     classic Plank;
#   * Chaotic-AUR (enabled by default on CachyOS) carries `plank-reloaded-git`,
#     so `pacman -Si` can legitimately find it beyond the official repos;
#   * classic `plank` (repository: extra) does not implement the reference's
#     floating offset and is therefore only mentioned, never installed here.
plank_variant() {
    if have_cmd pacman; then
        if [ -n "$(pacman -Qq plank-reloaded 2>/dev/null)" ] \
            || [ -n "$(pacman -Qq plank-reloaded-git 2>/dev/null)" ]; then
            printf 'reloaded\n'; return 0
        fi
        if [ -n "$(pacman -Qq plank 2>/dev/null)" ]; then
            printf 'classic\n'; return 0
        fi
    fi
    if [ -d /usr/share/plank/themes/Minimal ]; then
        printf 'reloaded\n'; return 0
    fi
    printf 'absent\n'
}

if [ "$DO_DOCK" = 1 ]; then
    case $(plank_variant) in
        reloaded)
            ok "dock: Plank Reloaded is already installed"
            ;;
        classic)
            warn "dock: classic Plank is installed (package 'plank')"
            warn "  it cannot reproduce the reference's floating pill (no gap-size"
            warn "  semantics for the screen edge, no anchor-docklets)."
            warn "  To use Plank Reloaded, remove the conflicting package first:"
            warn "    sudo pacman -Rns plank && yay -S plank-reloaded"
            warn "  The dock will still be configured, as classic as it is."
            ;;
        absent)
            dock_pkg=""
            for candidate in plank-reloaded plank-reloaded-git; do
                if pacman_has_pkg "$candidate"; then dock_pkg=$candidate; break; fi
            done
            if [ -n "$dock_pkg" ]; then
                if [ "$DO_PACKAGES" = 1 ] && confirm "Install $dock_pkg (Plank Reloaded)?"; then
                    install_packages "$dock_pkg" || warn "could not install $dock_pkg"
                elif [ "$DO_PACKAGES" = 0 ]; then
                    warn "--no-packages: install Plank Reloaded yourself: sudo pacman -S $dock_pkg"
                fi
            else
                warn "Plank Reloaded was not found in your repositories or Chaotic-AUR."
                warn "  It is AUR-only on Arch:  yay -S plank-reloaded"
                warn "  (classic 'plank' exists in extra but does not support the"
                warn "   reference's floating dock offset - not installed automatically.)"
                warn "  The dock step is skipped; rerun install.sh after installing it."
                DO_DOCK=0
            fi
            ;;
    esac
fi

# ---------------------------------------------------------------------------
# 4. Backup
# ---------------------------------------------------------------------------
step "Backup"
BACKUP_DIR=$(new_backup_dir)
log "  backup directory: ${BACKUP_DIR}"
if [ "$DRY_RUN" = 0 ]; then
    : >"$BACKUP_DIR/files.tsv"
    backup_file "$BACKUP_DIR" "$RICE_XFCONF_DIR/xfce4-panel.xml"
    backup_file "$BACKUP_DIR" "$RICE_XFCONF_DIR/xfce4-keyboard-shortcuts.xml"
    backup_file "$BACKUP_DIR" "$RICE_XFCONF_DIR/xfwm4.xml"
    backup_file "$BACKUP_DIR" "$RICE_XFCONF_DIR/xsettings.xml"
    backup_file "$BACKUP_DIR" "$RICE_XFCONF_DIR/xfce4-desktop.xml"
    backup_file "$BACKUP_DIR" "$RICE_GTK3_CSS"
    backup_file "$BACKUP_DIR" "$RICE_XDG_CONFIG_HOME/plank" plank
    {
        printf 'timestamp=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        printf 'host=%s\n' "$(uname -n)"
        printf 'os=%s\n' "${OS_NAME:-unknown}"
        printf 'xfce=%s\n' "$XFCE_MAJOR_MINOR"
        printf 'installer=%s\n' "$RICE_VERSION"
    } >"$BACKUP_DIR/meta.env"
    ok "existing configuration backed up"
fi

# ---------------------------------------------------------------------------
# 5. Payload
# ---------------------------------------------------------------------------
step "Installing files"
if [ "$DRY_RUN" = 1 ]; then
    log "  [dry-run] would copy config/, genmon/, lib/, scripts/ to $RICE_DATA_DIR"
else
    mkdir -p -- "$RICE_DATA_DIR"
    rm -rf -- "${RICE_DATA_DIR:?}/scripts" "${RICE_DATA_DIR:?}/config" \
              "${RICE_DATA_DIR:?}/genmon" "${RICE_DATA_DIR:?}/lib"
    cp -a -- "$RICE_ROOT/scripts" "$RICE_ROOT/config" "$RICE_ROOT/genmon" "$RICE_ROOT/lib" \
        "$RICE_DATA_DIR/"
    printf '%s\n' "$RICE_VERSION" >"$RICE_DATA_DIR/VERSION"
    find "$RICE_DATA_DIR" -type f \( -name '*.sh' -o -name '*.py' \) -exec chmod 0755 {} +
    chmod 0644 "$RICE_DATA_DIR"/config/panel/*.tsv "$RICE_DATA_DIR"/config/*/*.in 2>/dev/null || true
    ok "files installed in $RICE_DATA_DIR"

    # convenience wrappers
    mkdir -p -- "$RICE_BIN_DIR"
    for pair in \
        "xfce4-panel-rice-colors:scripts/wallpaper-colors.py" \
        "xfce4-panel-rice-watcher:scripts/wallpaper-watcher.sh" \
        "xfce4-panel-rice-watcher-toggle:scripts/wal-watcher-toggle.sh" \
        "xfce4-panel-rice-diagnose:scripts/validate.sh"
    do
        name=${pair%%:*}
        rel=${pair#*:}
        ln -sfn -- "$RICE_DATA_DIR/$rel" "$RICE_BIN_DIR/$name"
    done
    dim "  command wrappers: $RICE_BIN_DIR/xfce4-panel-rice-*"
fi

# ---------------------------------------------------------------------------
# 6. Theme / icons / compositing
# ---------------------------------------------------------------------------
if [ "$DO_THEME" = 1 ] || [ "$DO_ICONS" = 1 ]; then
    theme_args=()
    [ "$DO_THEME" = 1 ] || theme_args+=(--no-theme)
    [ "$DO_ICONS" = 1 ] || theme_args+=(--no-icons)
    [ "$DRY_RUN" = 1 ] && theme_args+=(--dry-run)
    "$RICE_ROOT/scripts/apply-theme.sh" "${theme_args[@]}"
fi

# ---------------------------------------------------------------------------
# 7. Panels
# ---------------------------------------------------------------------------
panel_args=()
[ "$DRY_RUN" = 1 ] && panel_args+=(--dry-run)
[ "$KEEP_EXTRA_PANELS" = 1 ] && panel_args+=(--keep-extra-panels)
[ -n "$SCREEN_WIDTH" ] && panel_args+=(--screen-width "$SCREEN_WIDTH")
"$RICE_ROOT/scripts/apply-panels.sh" "${panel_args[@]}"

# ---------------------------------------------------------------------------
# 8. Stylesheet
# ---------------------------------------------------------------------------
css_args=()
[ "$DRY_RUN" = 1 ] && css_args+=(--dry-run)
[ "$REPLACE_CSS" = 1 ] && css_args+=(--replace)
RICE_STATE_DIR="$RICE_STATE_DIR" "$RICE_ROOT/scripts/render-css.sh" "${css_args[@]}"

# ---------------------------------------------------------------------------
# 9. Dynamic colours
# ---------------------------------------------------------------------------
step "Wallpaper colours"
autostart_file="$RICE_AUTOSTART_DIR/xfce4-panel-rice-colors.desktop"
if [ "$DRY_RUN" = 1 ]; then
    log "  [dry-run] autostart entry $autostart_file"
else
    mkdir -p -- "$RICE_AUTOSTART_DIR"
    render_template "$RICE_ROOT/config/autostart/colors-watcher.desktop.in" "$autostart_file" \
        "DATA_DIR=$RICE_DATA_DIR"
    ok "autostart entry installed"
fi

if [ "$DO_COLORS" = 1 ]; then
    if [ "$DRY_RUN" = 1 ]; then
        python3 "$RICE_ROOT/scripts/wallpaper-colors.py" --dry-run --verbose || true
    else
        # First run writes the colours; the panel restart happens at the end.
        if python3 "$RICE_DATA_DIR/scripts/wallpaper-colors.py" --no-restart; then
            ok "panel colours derived from the current wallpaper"
        else
            warn "could not derive colours from the wallpaper (defaults kept)"
        fi
    fi
else
    dim "  skipped (--no-colors)"
fi

# ---------------------------------------------------------------------------
# 10. Shortcuts
# ---------------------------------------------------------------------------
if [ "$DO_SHORTCUTS" = 1 ]; then
    shortcut_args=()
    [ "$DRY_RUN" = 1 ] && shortcut_args+=(--dry-run)
    [ "$FORCE_SHORTCUTS" = 1 ] && shortcut_args+=(--force)
    "$RICE_ROOT/scripts/apply-shortcuts.sh" "${shortcut_args[@]}"
else
    dim "  shortcuts skipped (--no-shortcuts)"
fi

# ---------------------------------------------------------------------------
# 11. Dock
# ---------------------------------------------------------------------------
if [ "$DO_DOCK" = 1 ]; then
    dock_args=()
    [ "$DRY_RUN" = 1 ] && dock_args+=(--dry-run)
    [ -n "$DOCK_APPS" ] && dock_args+=(--apps "$DOCK_APPS")
    "$RICE_ROOT/scripts/setup-dock.sh" "${dock_args[@]}"
else
    dim "  dock skipped (--no-dock)"
fi

# ---------------------------------------------------------------------------
# 12. Apply
# ---------------------------------------------------------------------------
step "Applying changes"
if [ "$DRY_RUN" = 1 ]; then
    log "  [dry-run] would restart xfce4-panel and start the colour watcher"
else
    save_state "RICE_VERSION=$RICE_VERSION" "RICE_ROOT=$RICE_ROOT" \
        "RICE_DATA_DIR=$RICE_DATA_DIR" "RICE_STATE_DIR=$RICE_STATE_DIR" \
        "RICE_BIN_DIR=$RICE_BIN_DIR" "RICE_BACKUP_DIR=$BACKUP_DIR" \
        "RICE_AUTOSTART_FILE=$autostart_file" "RICE_INSTALL_TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    restart_panel && ok "panel restarted"

    if have_x11_session; then
        if ! pgrep -u "$UID" -f 'wallpaper-watcher.sh' >/dev/null 2>&1; then
            (setsid "$RICE_DATA_DIR/scripts/wallpaper-watcher.sh" >/dev/null 2>&1 &) || true
            sleep 1
            dim "  colour watcher started"
        fi
    fi
fi

# ---------------------------------------------------------------------------
# 13. Validate
# ---------------------------------------------------------------------------
step "Validation"
if [ "$DRY_RUN" = 1 ]; then
    dim "  skipped in --dry-run mode"
    log ""
    ok "dry run finished — nothing was changed"
    exit 0
fi

set +e
"$RICE_DATA_DIR/scripts/validate.sh"
VALIDATION_RC=$?
set -e

log ""
if [ "$VALIDATION_RC" -eq 0 ]; then
    ok "installation complete and validated"
else
    warn "installation finished but validation reported problems (see above)"
    warn "run 'xfce4-panel-rice-diagnose' for the full report"
fi
cat <<EOF

Next steps
  * inspect the session:   ./scripts/verify-desktop.sh   (read-only, PASS/FAIL)
  * log out and back in once (or run 'xfce4-panel --restart') to be sure the
    panels, dock and colour watcher all start in the right order
  * toggle dynamic colours:  xfce4-panel-rice-watcher-toggle
  * re-run this installer any time; it updates the existing layout
  * undo everything:         ./uninstall.sh
  * restore the backup:      ./restore-backup.sh

EOF
exit "$VALIDATION_RC"
