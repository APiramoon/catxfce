#!/usr/bin/env bash
#
# verify-desktop.sh — inspect the *real* XFCE desktop and report on the rice.
#
# This script answers one question: "is the running machine in the state the
# installer intended?"  It is the only component of this repository that looks
# at a live session; the automated test suite in tests/ deliberately uses mocks
# and can never prove that a desktop works.
#
# STRICTLY READ-ONLY
#   * it never writes, creates or deletes a file,
#   * it never calls xfconf-query -s (write) or gsettings set,
#   * it never starts/stops/restarts any process or service,
#   * it never installs a package and never touches networking, DNS, proxies,
#     VPNs, firewalls or Wi-Fi/Ethernet configuration,
#   * it does not execute the panel plugins or the genmon scripts - it only
#     checks that they exist, are executable and are referenced from xfconf
#     (running them could write cache files, e.g. the temperature widget).
#
# Output: one line per check, prefixed PASS / WARNING / FAIL / SKIP, grouped by
# section, followed by a summary.  Exit status:
#   0  no FAIL (warnings are allowed)
#   1  at least one FAIL
#   2  the script could not run at all (e.g. not a graphical session bus)
#
# Usage:
#   ./scripts/verify-desktop.sh              # human readable, coloured on a tty
#   ./scripts/verify-desktop.sh --no-color   # plain text (logs, bug reports)
#   ./scripts/verify-desktop.sh --verbose    # print the evidence for each check
#   ./scripts/verify-desktop.sh --help
#
# Everything it reports is evidence from this machine.  Nothing here is proof
# of how the desktop *looks* - use docs/manual-verification.md for that.

set -u

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$(cd -- "$SELF_DIR/.." && pwd -P)"
# shellcheck source=../lib/common.sh
. "$RICE_ROOT/lib/common.sh"

NO_COLOR=0
VERBOSE=0

while [ $# -gt 0 ]; do
    case $1 in
        --no-color) NO_COLOR=1 ;;
        --verbose) VERBOSE=1 ;;
        -h|--help) sed -n '2,42p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) printf 'unknown option: %s (try --help)\n' "$1" >&2; exit 2 ;;
    esac
    shift
done

if [ -t 1 ] && [ "$NO_COLOR" = 0 ] && [ -z "${NO_COLOR:-}" ]; then
    C_PASS=$'\033[32m' C_FAIL=$'\033[31m' C_WARN=$'\033[33m'
    C_SKIP=$'\033[36m' C_HEAD=$'\033[1m' C_OFF=$'\033[0m'
else
    C_PASS='' C_FAIL='' C_WARN='' C_SKIP='' C_HEAD='' C_OFF=''
fi

COUNT_PASS=0 COUNT_FAIL=0 COUNT_WARN=0 COUNT_SKIP=0

section() { printf '\n%s== %s ==%s\n' "$C_HEAD" "$*" "$C_OFF"; }
pass()    { COUNT_PASS=$((COUNT_PASS + 1)); printf '  %sPASS%s    %s\n' "$C_PASS" "$C_OFF" "$*"; }
fail()    { COUNT_FAIL=$((COUNT_FAIL + 1)); printf '  %sFAIL%s    %s\n' "$C_FAIL" "$C_OFF" "$*"; }
warn()    { COUNT_WARN=$((COUNT_WARN + 1)); printf '  %sWARNING%s %s\n' "$C_WARN" "$C_OFF" "$*"; }
skip()    { COUNT_SKIP=$((COUNT_SKIP + 1)); printf '  %sSKIP%s    %s\n' "$C_SKIP" "$C_OFF" "$*"; }
detail()  { if [ "$VERBOSE" = 1 ]; then printf '          %s\n' "$*"; fi; }

xfget() { xfconf-query -c "$1" -p "$2" 2>/dev/null; }

# ---------------------------------------------------------------------------
# 1. Distribution and session
# ---------------------------------------------------------------------------
section "Distribution"

os_id="" os_name="" os_like=""
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    os_id=$(. /etc/os-release && printf '%s' "${ID:-}")
    os_name=$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-${NAME:-}}")
    os_like=$(. /etc/os-release && printf '%s' "${ID_LIKE:-}")
fi
detail "ID=$os_id ID_LIKE=$os_like"
case "$os_id $os_like" in
    *arch*|*cachyos*|*endeavouros*|*manjaro*|*garuda*)
        pass "distribution: ${os_name:-$os_id} (Arch family)" ;;
    ' ')
        warn "distribution: /etc/os-release unreadable" ;;
    *)
        warn "distribution: ${os_name:-$os_id} - this rice targets Arch/CachyOS; package checks may not apply" ;;
esac

section "Session"

session_type="${XDG_SESSION_TYPE:-}"
desktop="${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-}}"
detail "XDG_SESSION_TYPE=$session_type XDG_CURRENT_DESKTOP=$desktop DISPLAY=${DISPLAY:-unset}"

if [ "$session_type" = "x11" ] || { [ -z "$session_type" ] && [ -n "${DISPLAY:-}" ]; }; then
    pass "display server: X11 (DISPLAY=${DISPLAY:-unset})"
else
    fail "display server: '${session_type:-unknown}' - this rice needs an X11 session (xfwm4, Plank Reloaded and xfconf panels do not work on Wayland)"
fi

case $(printf '%s' "$desktop" | tr '[:upper:]' '[:lower:]') in
    *xfce*) pass "desktop environment: XFCE reported by the session ($desktop)" ;;
    '')     warn "desktop environment: XDG_CURRENT_DESKTOP/DESKTOP_SESSION unset" ;;
    *)      warn "desktop environment: '$desktop' - not XFCE; panel checks will fail below" ;;
esac

if have_cmd xfce4-panel; then
    panel_version=$(xfce4-panel --version 2>/dev/null | head -n 1)
    detail "$panel_version"
    version_number=$(printf '%s' "$panel_version" | grep -o '[0-9]\+\.[0-9]\+' | head -n 1)
    case $version_number in
        4.1[4-9]|4.[2-9][0-9]|5.*)
            pass "xfce4-panel version: ${version_number}" ;;
        '')
            warn "xfce4-panel is installed but its version could not be parsed" ;;
        *)
            warn "xfce4-panel version: ${version_number} - this rice is written for 4.20 (older versions lack some properties)" ;;
    esac
else
    fail "xfce4-panel is not installed"
fi

if have_cmd pgrep && pgrep -x xfce4-session >/dev/null 2>&1; then
    pass "XFCE session process is running (xfce4-session)"
elif have_cmd pgrep; then
    warn "no xfce4-session process found - running inside a bare window manager?"
else
    skip "cannot check xfce4-session (pgrep missing)"
fi

section "xfconf"

if have_cmd xfconf-query; then
    if xfconf-query -c xfce4-panel -l >/dev/null 2>&1; then
        pass "xfconf-query can read the xfce4-panel channel"
    else
        fail "xfconf-query cannot read the xfce4-panel channel (no session bus or no xfconfd)"
    fi
    if have_cmd pgrep && pgrep -x xfconfd >/dev/null 2>&1; then
        pass "xfconfd is running"
    elif have_cmd pgrep; then
        warn "no xfconfd process found (it may be embedded in the session manager)"
    fi
else
    fail "xfconf-query is not installed (xfconf package)"
fi

# ---------------------------------------------------------------------------
# 2. Panel process and geometry
# ---------------------------------------------------------------------------
section "Panels"

panel_pids=""
if have_cmd pgrep; then
    panel_pids=$(pgrep -x xfce4-panel 2>/dev/null | tr '\n' ' ')
fi
if [ -n "${panel_pids// /}" ]; then
    pass "xfce4-panel is running (pid ${panel_pids% })"
else
    fail "xfce4-panel is not running"
fi

expected_panels=$(grep -vE '^[[:space:]]*(#|$)' "$RICE_ROOT/config/panel/items.conf" \
    | awk -F'\t' '{print $1}' | sort -u | wc -l | tr -d ' ')
panel_ids=$(xfget xfce4-panel /panels | tr '\n' ' ')
panel_count=0
if [ -n "${panel_ids// /}" ]; then
    panel_count=$(printf '%s' "$panel_ids" | tr -s ' ' '\n' | grep -c '[0-9]')
fi
detail "configured panel ids: $panel_ids (expected $expected_panels panels)"
if [ "$panel_count" = "$expected_panels" ]; then
    pass "panel count: $panel_count (matches config/panel/items.conf)"
elif [ "$panel_count" -gt 0 ] 2>/dev/null; then
    warn "panel count: $panel_count, the rice configures $expected_panels - run scripts/apply-panels.sh"
else
    warn "no panels found in xfconf (run install.sh or scripts/apply-panels.sh)"
fi

# plugin modules referenced by this repository must have a .desktop file
missing_plugins=""
while IFS=$'\t' read -r ptype pmodule; do
    case ${ptype:-} in ''|'#'*) continue ;; esac
    found=0
    IFS=':' read -r -a data_dirs <<<"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    for d in "${data_dirs[@]}" "$HOME/.local/share"; do
        [ -n "$d" ] || continue
        [ -f "$d/xfce4/panel/plugins/$pmodule.desktop" ] && { found=1; break; }
    done
    if [ "$found" = 0 ] && [ "$ptype" != "separator" ]; then
        missing_plugins="${missing_plugins:+$missing_plugins }$pmodule"
    fi
done < <(grep -vE '^[[:space:]]*(#|$)' "$RICE_ROOT/config/panel/plugin-modules.tsv")
if [ -z "$missing_plugins" ]; then
    pass "all panel plugin modules are installed"
else
    fail "missing panel plugin(s): $missing_plugins"
fi

# every active panel should point at real plugin ids
bad_plugins=""
for pid in $panel_ids; do
    case $pid in ''|*[!0-9]*) continue ;; esac
    ids=$(xfget xfce4-panel "/panels/panel-$pid/plugin-ids")
    for id in $(printf '%s' "$ids" | tr -s ' \n' '  '); do
        case $id in ''|*[!0-9]*) continue ;; esac
        mod=$(xfget xfce4-panel "/plugins/plugin-$id")
        [ -n "$mod" ] || bad_plugins="$bad_plugins $pid:$id"
    done
    position=$(xfget xfce4-panel "/panels/panel-$pid/position")
    size=$(xfget xfce4-panel "/panels/panel-$pid/size")
    length=$(xfget xfce4-panel "/panels/panel-$pid/length")
    detail "panel-$pid: $position size=$size length=$length"
done
if [ -z "$bad_plugins" ]; then
    pass "every panel plugin id resolves to a module"
else
    warn "panel plugin ids without a module:$bad_plugins"
fi

# ---------------------------------------------------------------------------
# 3. Stylesheet, theme, icons, fonts
# ---------------------------------------------------------------------------
section "Styling"

css="$RICE_GTK3_CSS"
if [ -f "$css" ]; then
    if grep -q 'xfce4-panel-rice: managed-block:begin' "$css" \
        && grep -q '@define-color panel-accent-color' "$css"; then
        pass "managed block present in $css"
        for token in border-radius 'border: none' 'panel-accent-color'; do
            grep -q -- "$token" "$css" || warn "stylesheet does not contain '$token' (stale render? run scripts/render-css.sh)"
        done
    else
        warn "$css exists but carries no managed block (run scripts/render-css.sh)"
    fi
else
    fail "$css does not exist"
fi

theme_name=$(xfget xsettings /Net/ThemeName)
if [ -n "$theme_name" ]; then
    theme_path=""
    for d in "$HOME/.themes" "$HOME/.local/share/themes" /usr/local/share/themes /usr/share/themes; do
        if [ -f "$d/$theme_name/gtk-3.0/gtk.css" ]; then theme_path="$d/$theme_name"; break; fi
    done
    if [ -n "$theme_path" ]; then
        pass "GTK theme '$theme_name' installed ($theme_path)"
        case $theme_name in *[Cc]atppuccin*) : ;; *) warn "GTK theme is not a Catppuccin one - the rice expects Catppuccin Mocha" ;; esac
    else
        fail "xsettings/Net/ThemeName is '$theme_name' but no such theme directory with gtk-3.0/gtk.css exists (GTK will fall back to a default theme)"
    fi
else
    warn "xsettings/Net/ThemeName is unset"
fi

icon_name=$(xfget xsettings /Net/IconThemeName)
if [ -n "$icon_name" ]; then
    icon_path=""
    for d in "$HOME/.icons" "$HOME/.local/share/icons" /usr/local/share/icons /usr/share/icons; do
        if [ -f "$d/$icon_name/index.theme" ]; then icon_path="$d/$icon_name"; break; fi
    done
    if [ -n "$icon_path" ]; then
        pass "icon theme '$icon_name' installed ($icon_path)"
        case $icon_name in
            *yamis*|*monochrome*|YAMIS*) : ;;
            *) warn "icon theme is not YAMIS - the reference uses the monochrome YAMIS set" ;;
        esac
    else
        fail "xsettings/Net/IconThemeName is '$icon_name' but no such directory with index.theme exists"
    fi
else
    warn "xsettings/Net/IconThemeName is unset"
fi

if have_cmd fc-list; then
    if fc-list 2>/dev/null | grep -qi 'FiraCode Nerd Font'; then
        pass "FiraCode Nerd Font is available to fontconfig"
        detail "$(fc-list 2>/dev/null | grep -i 'FiraCode Nerd Font' | head -n 1)"
        warn "glyph coverage (U+F0904 moon, U+F073 calendar, U+F4BC/E FC5 CPU/RAM, U+F050F thermometer) cannot be verified here - check the panel visually"
    else
        fail "FiraCode Nerd Font is missing (panel glyphs would render as boxes): sudo pacman -S --needed ttf-firacode-nerd"
    fi
else
    skip "fc-list not available (fontconfig)"
fi

if have_cmd xfconf-query; then
    compositing=$(xfget xfwm4 /general/use_compositing)
    if [ "$compositing" = "true" ]; then
        pass "xfwm4 compositing is enabled (needed for the translucent pills)"
    else
        warn "xfwm4 compositing is '${compositing:-unset}' - the panel fill would be opaque"
    fi
fi

# ---------------------------------------------------------------------------
# 4. Dock
# ---------------------------------------------------------------------------
section "Dock"

if have_cmd plank; then
    pass "plank executable present: $(command -v plank)"
    variant="unknown"
    if have_cmd pacman; then
        if [ -n "$(pacman -Qq plank-reloaded 2>/dev/null)" ] \
            || [ -n "$(pacman -Qq plank-reloaded-git 2>/dev/null)" ]; then
            variant="reloaded"
        elif [ -n "$(pacman -Qq plank 2>/dev/null)" ]; then
            variant="classic"
        fi
    fi
    if [ "$variant" = "unknown" ] && have_cmd gsettings; then
        if gsettings list-keys net.launchpad.plank.dock.settings 2>/dev/null | grep -qx 'anchor-docklets'; then
            variant="reloaded"
        fi
    fi
    if [ "$variant" = "unknown" ] && [ -d /usr/share/plank/themes/Minimal ]; then
        variant="reloaded"
    fi
    case $variant in
        reloaded) pass "dock implementation: Plank Reloaded (upstream of the reference)" ;;
        classic)
            warn "dock implementation: classic Plank - it cannot reproduce the reference's floating pill (no screen-edge gap, no anchor-docklets)"
            warn "  switch with: sudo pacman -Rns plank && yay -S plank-reloaded"
            ;;
        *) warn "dock implementation: could not be determined (check: gsettings list-keys net.launchpad.plank.dock.settings)" ;;
    esac
    if have_cmd pgrep && pgrep -x plank >/dev/null 2>&1; then
        pass "plank process is running"
    else
        warn "plank is installed but not running"
    fi
    if have_cmd gsettings; then
        schema="net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/"
        dock_pos=$(gsettings get "$schema" position 2>/dev/null)
        dock_align=$(gsettings get "$schema" alignment 2>/dev/null)
        dock_icon=$(gsettings get "$schema" icon-size 2>/dev/null)
        dock_theme=$(gsettings get "$schema" theme 2>/dev/null)
        dock_gap=$(gsettings get "$schema" gap-size 2>/dev/null)
        detail "position=$dock_pos alignment=$dock_align icon-size=$dock_icon theme=$dock_theme gap-size=$dock_gap"
        if [ -n "${dock_icon:-}" ]; then
            if [ "${dock_icon//\'/}" = "28" ]; then
                pass "dock icon size: 28 px (measured from the reference)"
            else
                warn "dock icon size: ${dock_icon} (reference measures 28 px)"
            fi
        fi
        case $(printf '%s' "${dock_pos:-}" | tr -d "'") in
            bottom) pass "dock position: bottom" ;;
            '') warn "dock position not readable (is the Plank schema installed?)" ;;
            *) warn "dock position: $dock_pos (reference: bottom, centred)" ;;
        esac
        case $(printf '%s' "${dock_theme:-}" | tr -d "'") in
            Matte) pass "dock theme: Matte (closest built-in match of the measured pill)" ;;
            '') : ;;
            *) warn "dock theme: $dock_theme (reference fill matches the Matte theme most closely)" ;;
        esac
        if [ "${dock_gap//\'/}" = "19" ] && [ "$variant" = "reloaded" ]; then
            pass "dock floating gap: 19 px above the screen edge"
        elif [ "$variant" = "reloaded" ]; then
            warn "dock gap-size is '${dock_gap:-unset}', the reference floats 19 px above the bottom edge"
        fi
    else
        skip "gsettings not available - dock preferences cannot be read"
    fi
else
    warn "plank is not installed - the reference dock is missing"
fi

# ---------------------------------------------------------------------------
# 5. Rice services, colours, genmon, shortcuts, backups
# ---------------------------------------------------------------------------
section "Colour system"

if have_cmd python3 && python3 -c 'import PIL' >/dev/null 2>&1; then
    pass "python3 with Pillow is available"
    detail "$(python3 -c 'import PIL; print("Pillow", PIL.__version__)' 2>/dev/null)"
else
    fail "python3/Pillow missing - the wallpaper colour system cannot run (sudo pacman -S --needed python-pillow)"
fi

if [ -f "$RICE_ROOT/scripts/wallpaper-colors.py" ]; then
    pass "wallpaper-colors.py present"
else
    fail "wallpaper-colors.py missing from the payload ($RICE_ROOT)"
fi

autostart="$RICE_AUTOSTART_DIR/xfce4-panel-rice-colors.desktop"
if [ -f "$autostart" ]; then
    pass "colour watcher autostart entry present"
else
    warn "no colour watcher autostart entry ($autostart)"
fi
if have_cmd pgrep; then
    watchers=$(pgrep -f 'wallpaper-watcher\.sh' 2>/dev/null | wc -l | tr -d ' ')
    if [ "$watchers" = "1" ]; then
        pass "wallpaper watcher: exactly one instance running"
    elif [ "$watchers" = "0" ]; then
        warn "wallpaper watcher is not running (colours will not follow the wallpaper)"
    else
        warn "wallpaper watcher: $watchers instances running (expected 1)"
    fi
fi
if [ -f "$RICE_ACCENT_STATE_FILE" ]; then
    detail "watcher state: $(head -n 1 "$RICE_ACCENT_STATE_FILE" 2>/dev/null)"
fi

section "Widgets"

data_dir="${RICE_DATA_DIR:-$RICE_DATA_DIR_DEFAULT}"
missing_scripts=""
for script in cpu-ram-mon.sh weather-mon.sh; do
    path="$data_dir/genmon/$script"
    if [ -x "$path" ]; then detail "$path"; else missing_scripts="$missing_scripts $script"; fi
done
if [ -z "$missing_scripts" ]; then
    pass "genmon scripts installed and executable in $data_dir/genmon"
else
    fail "genmon script(s) missing or not executable:$missing_scripts (rerun install.sh)"
fi

# the plugins must point at an existing executable; nothing is executed here
bad_cmd=""
for pid in $panel_ids; do
    case $pid in ''|*[!0-9]*) continue ;; esac
    mod=$(xfget xfce4-panel "/plugins/plugin-$pid")
    [ "$mod" = "genmon" ] || continue
    cmd=$(xfget xfce4-panel "/plugins/plugin-$pid/command")
    if [ -n "$cmd" ] && [ -x "$cmd" ]; then
        detail "genmon plugin-$pid -> $cmd"
    else
        bad_cmd="$bad_cmd $pid"
    fi
done
if [ -z "$bad_cmd" ]; then
    pass "every genmon plugin points at an executable script"
else
    warn "genmon plugin(s) with a missing/unexecutable command:$bad_cmd"
fi

weather_conf="$RICE_XDG_CONFIG_HOME/catxfce/weather.conf"
if [ -r "$weather_conf" ]; then
    pass "temperature widget is configured ($weather_conf)"
else
    warn "no $weather_conf - the temperature widget shows '--°' (optional, see docs/customization.md)"
fi

section "Shortcuts"

keys_channel="xfce4-keyboard-shortcuts"
if have_cmd xfconf-query; then
    expected=0 present=0
    while IFS=$'\t' read -r accel provider target _; do
        case ${accel:-} in ''|'#'*) continue ;; esac
        expected=$((expected + 1))
        case $provider in
            command) path="/commands/custom/$accel" ;;
            xfwm4)   path="/xfwm4/custom/$accel" ;;
            *)       continue ;;
        esac
        value=$(xfget "$keys_channel" "$path")
        [ -n "$value" ] && present=$((present + 1))
    done < <(grep -vE '^[[:space:]]*(#|$)' "$RICE_ROOT/config/shortcuts/super-keys.tsv")
    if [ "$expected" -gt 0 ] && [ "$present" = "$expected" ]; then
        pass "all $expected Super-key bindings are configured"
    elif [ "$present" -gt 0 ]; then
        warn "only $present of $expected Super-key bindings are configured (run scripts/apply-shortcuts.sh)"
    else
        warn "no Super-key bindings found (run scripts/apply-shortcuts.sh)"
    fi
else
    skip "xfconf-query unavailable - shortcuts not checked"
fi

workspaces=$(xfget xfwm4 /general/workspace_count)
expected_workspaces=5
case ${workspaces:-} in
    '') warn "workspace count unreadable" ;;
    *)
        if [ "$workspaces" = "$expected_workspaces" ]; then
            pass "five workspaces exist (one dot per workspace in the centre pill, Super+1..5)"
        else
            warn "workspace count is $workspaces, the reference shows $expected_workspaces dots and the shortcuts need $expected_workspaces workspaces"
        fi
        ;;
esac

section "State and backups"

state_dir="${RICE_STATE_DIR:-$RICE_STATE_DIR_DEFAULT}"
if [ -f "$state_dir/install.env" ]; then
    pass "install state present ($state_dir/install.env)"
    detail "$(grep -c '=' "$state_dir/install.env" 2>/dev/null || echo 0) recorded values"
else
    warn "no install state at $state_dir/install.env - uninstall/restore cannot roll back cleanly"
fi
backups=0
if [ -d "$state_dir/backups" ]; then
    backups=$(find "$state_dir/backups" -maxdepth 1 -mindepth 1 -type d 2>/dev/null | wc -l | tr -d ' ')
fi
if [ "$backups" -gt 0 ] 2>/dev/null; then
    pass "backups available: $backups snapshot(s) in $state_dir/backups"
    detail "newest: $(find "$state_dir/backups" -maxdepth 1 -mindepth 1 -type d 2>/dev/null | sort | tail -n 1)"
else
    warn "no backups found in $state_dir/backups"
fi
if [ -x "$RICE_ROOT/restore-backup.sh" ]; then
    pass "restore-backup.sh available"
else
    warn "restore-backup.sh missing at $RICE_ROOT"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
section "Summary"
printf '  %d passed, %d warnings, %d failed, %d skipped\n' \
    "$COUNT_PASS" "$COUNT_WARN" "$COUNT_FAIL" "$COUNT_SKIP"
printf '\n  This report describes the state of the running session.\n'
printf '  It cannot prove that the desktop *looks* like the reference -\n'
printf '  use docs/manual-verification.md for the visual pass.\n'

if [ "$COUNT_FAIL" -gt 0 ]; then
    printf '\n  %sresult: FAIL%s (%d check(s) failed)\n' "$C_FAIL" "$C_OFF" "$COUNT_FAIL"
    exit 1
fi
printf '\n  %sresult: PASS%s (no failures; %d warning(s))\n' "$C_PASS" "$C_OFF" "$COUNT_WARN"
exit 0
