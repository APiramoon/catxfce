#!/usr/bin/env bash
#
# Validate the installation.
#
# Read-only: reports on panels, plugins, stylesheet, colours, fonts, icons,
# dock, shortcuts and autostart.  Exits 0 when nothing FAILed (warnings are
# allowed), 1 otherwise.
#
# Usage: scripts/validate.sh [--quiet] [--verbose]

set -uo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$(cd -- "$SELF_DIR/.." && pwd -P)"
# shellcheck source=../lib/common.sh
. "$RICE_ROOT/lib/common.sh"

QUIET=0
while [ $# -gt 0 ]; do
    case $1 in
        --quiet) QUIET=1 ;;
        --verbose) export RICE_VERBOSE=1 ;;
        -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

FAILS=0
WARNS=0
CHECKS=0

pass() { CHECKS=$((CHECKS + 1)); if [ "$QUIET" = 0 ]; then printf '  %sPASS%s %s\n' "$_C_GREEN" "$_C_RESET" "$*"; fi; }
warns() { CHECKS=$((CHECKS + 1)); WARNS=$((WARNS + 1)); printf '  %sWARN%s %s\n' "$_C_YELLOW" "$_C_RESET" "$*"; }
fails() { CHECKS=$((CHECKS + 1)); FAILS=$((FAILS + 1)); printf '  %sFAIL%s %s\n' "$_C_RED" "$_C_RESET" "$*"; }
section() { [ "$QUIET" = 1 ] || printf '\n%s%s%s\n' "$_C_BOLD" "$*" "$_C_RESET"; }

[ -n "${RICE_STATE_DIR:-}" ] || RICE_STATE_DIR="$RICE_STATE_DIR_DEFAULT"
export RICE_STATE_DIR

section "Install state"
if load_state 2>/dev/null; then
    pass "install state found ($(rice_state_file))"
else
    fails "no install state — run ./install.sh first"
    printf '\n%sinstallation not found%s\n' "$_C_RED" "$_C_RESET"
    exit 1
fi

if [ -n "${WAYLAND_DISPLAY:-}" ]; then
    fails "Wayland session detected — this rice targets X11"
else
    pass "X11 session"
fi

# ---------------------------------------------------------------------------
section "Panels"
active=$(xfconf_get_flat "$RICE_CHANNEL_PANEL" /panels "int[]" 2>/dev/null || true)
if [ -z "$active" ]; then
    fails "/panels is empty — no panel is active"
else
    pass "active panels: ${active//|/, }"
fi

panel_ok=1
for spec in "left:${PANEL_LEFT:-}:${RICE_GEO_XL:-}:${RICE_GEO_LW:-}" \
            "center:${PANEL_CENTER:-}:${RICE_GEO_XC:-}:${RICE_GEO_CW:-}" \
            "right:${PANEL_RIGHT:-}:${RICE_GEO_XR:-}:${RICE_GEO_RW:-}"; do
    IFS=: read -r name id want_x want_w <<<"$spec"
    if [ -z "$id" ]; then
        fails "$name panel id missing from state"
        panel_ok=0
        continue
    fi
    case " |$active| " in
        *"|$id|"*) : ;;
        *) fails "$name panel (panel-$id) is not in the active /panels list"; panel_ok=0 ;;
    esac

    position=$(xfconf_get "$RICE_CHANNEL_PANEL" "/panels/panel-$id/position" 2>/dev/null || true)
    if [ -z "$position" ]; then
        fails "$name panel (panel-$id) has no position"
        panel_ok=0
        continue
    fi
    actual_x=$(printf '%s' "$position" | sed -n 's/.*x=\(-\{0,1\}[0-9]\+\).*/\1/p')
    actual_y=$(printf '%s' "$position" | sed -n 's/.*y=\(-\{0,1\}[0-9]\+\).*/\1/p')
    if [ "${actual_x:-}" = "$want_x" ]; then
        pass "$name panel at x=${actual_x}, y=${actual_y}"
    else
        fails "$name panel at x=${actual_x:-?} (expected ${want_x})"
        panel_ok=0
    fi

    size=$(xfconf_get "$RICE_CHANNEL_PANEL" "/panels/panel-$id/size" 2>/dev/null || true)
    iconsize=$(xfconf_get "$RICE_CHANNEL_PANEL" "/panels/panel-$id/icon-size" 2>/dev/null || true)
    ids=$(xfconf_get_flat "$RICE_CHANNEL_PANEL" "/panels/panel-$id/plugin-ids" "int[]" 2>/dev/null || true)
    if [ -n "$ids" ]; then
        pass "$name panel: size=${size}px icon-size=${iconsize}px plugins=${ids//|/, }"
    else
        fails "$name panel has no plugins"
        panel_ok=0
    fi

    # /length is a percentage of the monitor width; compare it with the pixel
    # width the geometry calculation produced.
    length=$(xfconf_get "$RICE_CHANNEL_PANEL" "/panels/panel-$id/length" 2>/dev/null || true)
    if [ -n "$length" ] && [ -n "${want_w:-}" ]; then
        expected_pct=$(awk -v w="$want_w" -v sw="${RICE_SCREEN_W:-1920}" 'BEGIN { printf "%.2f", 100 * w / sw }')
        if awk -v a="$length" -v b="$expected_pct" 'BEGIN { d = a - b; if (d < 0) d = -d; exit !(d <= 0.5) }'; then
            pass "$name panel length ${length}% (=${want_w}px)"
        else
            fails "$name panel length ${length}% differs from ${expected_pct}% (=${want_w}px)"
            panel_ok=0
        fi
    fi
done

# overlap / centring invariants
if [ "$panel_ok" = 1 ]; then
    if [ $((RICE_GEO_XL + RICE_GEO_XR)) -eq "${RICE_SCREEN_W:-1920}" ]; then
        pass "left and right panels are balanced around the screen centre"
    else
        fails "left/right panels are not symmetric (${RICE_GEO_XL} + ${RICE_GEO_XR} != ${RICE_SCREEN_W:-1920})"
    fi
    if [ "${RICE_GEO_XC:-0}" -eq $(( ${RICE_SCREEN_W:-1920} / 2 )) ]; then
        pass "centre panel is horizontally centred"
    else
        warns "centre panel x=${RICE_GEO_XC} differs from screen centre $(( ${RICE_SCREEN_W:-1920} / 2 )) (odd screen width?)"
    fi
    left_edge=$((RICE_GEO_XL + RICE_GEO_LW / 2))
    center_edge=$((RICE_GEO_XC - RICE_GEO_CW / 2))
    center_right=$((RICE_GEO_XC + RICE_GEO_CW / 2))
    right_edge=$((RICE_GEO_XR - RICE_GEO_RW / 2))
    if [ "$left_edge" -lt "$center_edge" ] && [ "$center_right" -lt "$right_edge" ]; then
        pass "panels do not overlap (gaps: $((center_edge - left_edge))px, $((right_edge - center_right))px)"
    else
        fails "panels overlap — check layout.conf / --screen-width"
    fi
fi

# ---------------------------------------------------------------------------
section "Panel plugins"
if [ -n "${RICE_PLUGIN_IDS:-}" ]; then
    IFS=',' read -r -a plugin_ids <<<"$RICE_PLUGIN_IDS"
    missing=0
    for pid in "${plugin_ids[@]}"; do
        module=$(xfconf_get "$RICE_CHANNEL_PANEL" "/plugins/plugin-$pid" 2>/dev/null || true)
        if [ -z "$module" ]; then
            fails "plugin-$pid is referenced by a panel but has no configuration"
            missing=$((missing + 1))
            continue
        fi
        case $module in
            separator|clock|pager) : ;;
            *)
                found=0
                IFS=: read -r -a data_dirs <<<"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
                for d in "${data_dirs[@]}" "$HOME/.local/share"; do
                    [ -f "$d/xfce4/panel/plugins/$module.desktop" ] && found=1 && break
                done
                if [ "$found" = 0 ]; then
                    fails "plugin-$pid needs '$module' but its desktop file is missing"
                    missing=$((missing + 1))
                fi
                ;;
        esac
    done
    [ "$missing" -eq 0 ] && pass "${#plugin_ids[@]} plugin configuration blocks complete, all modules installed"
else
    fails "no plugin ids in state"
fi

# ---------------------------------------------------------------------------
section "Stylesheet"
if [ -f "$RICE_GTK3_CSS" ]; then
    pass "gtk.css exists ($RICE_GTK3_CSS)"
    if grep -q '@ID_[A-Z_]*@' "$RICE_GTK3_CSS"; then
        fails "gtk.css still contains unreplaced @ID_…@ placeholders"
    else
        pass "widget ids substituted"
    fi
    if grep -q 'xfce4-panel-rice: managed-block:begin' "$RICE_GTK3_CSS"; then
        pass "managed block markers present"
    else
        warns "managed block markers missing — uninstall cannot remove the block cleanly"
    fi
    for probe in panel-accent-color panel-bg-color panel-fg-color; do
        if grep -q "@define-color[[:space:]]\+$probe" "$RICE_GTK3_CSS"; then
            pass "colour variable $probe defined"
        else
            fails "colour variable $probe missing (wallpaper colours would stop working)"
        fi
    done
    for id in "${PLUG_PAGER:-}" "${PLUG_SYSTRAY:-}" "${PLUG_CLIPMAN:-}"; do
        [ -n "$id" ] || continue
        css_pat="#[a-z-]*${id}[[:space:]{,]"
        if grep -q "$css_pat" "$RICE_GTK3_CSS"; then
            pass "CSS targets widget id $id"
        else
            warns "no CSS rule mentions widget id $id"
        fi
    done
else
    fails "gtk.css missing at $RICE_GTK3_CSS"
fi

# ---------------------------------------------------------------------------
section "Widgets"
genmon_cmd=$(xfconf_get "$RICE_CHANNEL_PANEL" "/plugins/plugin-${PLUG_GENMON:-0}/command" 2>/dev/null || true)
if [ -n "$genmon_cmd" ] && [ -x "$genmon_cmd" ]; then
    pass "genmon command executable: $genmon_cmd"
    out=$(timeout 5 "$genmon_cmd" 2>/dev/null || true)
    if grep -q '<txt>' <<<"$out"; then
        pass "genmon output looks valid: $(printf '%s' "$out" | head -1)"
    else
        fails "genmon script produced no <txt> element"
    fi
else
    fails "genmon command missing or not executable (${genmon_cmd:-unset})"
fi

weather_cmd=$(xfconf_get "$RICE_CHANNEL_PANEL" "/plugins/plugin-${PLUG_GENMON_WEATHER:-0}/command" 2>/dev/null || true)
if [ -n "$weather_cmd" ] && [ -x "$weather_cmd" ]; then
    pass "temperature genmon executable: $weather_cmd"
    if grep -q '<txt>' <<<"$(timeout 10 "$weather_cmd" 2>/dev/null || true)"; then
        pass "temperature genmon emits valid markup"
    else
        fails "temperature genmon produced no <txt> element"
    fi
else
    fails "temperature genmon missing or not executable (${weather_cmd:-unset})"
fi

clock_format=$(xfconf_get "$RICE_CHANNEL_PANEL" "/plugins/plugin-${PLUG_CLOCK:-0}/digital-time-format" 2>/dev/null || true)
if [ -n "$clock_format" ]; then
    pass "clock format: $clock_format"
else
    fails "clock format not configured"
fi

wm_title=$(xfconf_get "$RICE_CHANNEL_PANEL" "/plugins/plugin-${PLUG_WHISKERMENU:-0}/button-title" 2>/dev/null || true)
if [ -n "$wm_title" ]; then
    pass "application menu button title set"
else
    fails "application menu button title not configured"
fi

# ---------------------------------------------------------------------------
section "Wallpaper colours"
state_file="$RICE_ACCENT_STATE_FILE"
if [ -f "$state_file" ]; then
    pass "colour toggle state: $(cat "$state_file")"
else
    warns "colour toggle state file missing (created on first watcher start)"
fi
if [ -x "$(command -v python3 2>/dev/null)" ] && python3 -c 'import PIL' 2>/dev/null; then
    pass "python3 + Pillow available"
else
    fails "python3/Pillow missing — wallpaper colours cannot run"
fi
autostart="$RICE_XDG_CONFIG_HOME/autostart/xfce4-panel-rice-colors.desktop"
if [ -f "$autostart" ]; then
    exec_line=$(sed -n 's/^Exec=//p' "$autostart" | head -1)
    if [ -x "$exec_line" ]; then
        pass "colour watcher autostart entry -> $exec_line"
    else
        fails "colour watcher autostart points to a missing file: $exec_line"
    fi
else
    fails "colour watcher autostart entry missing ($autostart)"
fi
if pgrep -u "$UID" -f 'wallpaper-watcher.sh' >/dev/null 2>&1; then
    pass "colour watcher is running"
else
    warns "colour watcher is not running (starts at next login)"
fi

# ---------------------------------------------------------------------------
section "Shortcuts"
if [ "${RICE_SHORTCUTS_APPLIED:-0}" != "0" ]; then
    shortcut_fail=0
    while IFS=$'\t' read -r accel provider action _; do
        [ -n "${accel:-}" ] || continue
        case $provider in
            command) path="/commands/custom/$accel" ;;
            *) path="/xfwm4/custom/$accel" ;;
        esac
        current=$(xfconf_get "$RICE_CHANNEL_KEYS" "$path" 2>/dev/null || true)
        if [ "$current" = "$action" ]; then
            pass "$accel -> $action"
        else
            other=$path
            case $provider in
                command) other="/xfwm4/custom/$accel" ;;
                *) other="/commands/custom/$accel" ;;
            esac
            other_value=$(xfconf_get "$RICE_CHANNEL_KEYS" "$other" 2>/dev/null || true)
            if [ -n "$current" ] || [ -n "$other_value" ]; then
                warns "$accel keeps an existing binding (${current:-$other_value}) — not overridden"
            else
                fails "$accel is not bound to $action"
                shortcut_fail=$((shortcut_fail + 1))
            fi
        fi
    done < <(grep -vE '^[[:space:]]*(#|$)' "$RICE_ROOT/config/shortcuts/super-keys.tsv")
    [ "$shortcut_fail" -eq 0 ] || true
else
    warns "shortcuts were not applied by this installation (--no-shortcuts?)"
fi

ws_count=$(xfconf_get "$RICE_CHANNEL_WM" /general/workspace_count 2>/dev/null || true)
if [ "${ws_count:-0}" -ge 5 ] 2>/dev/null; then
    pass "$ws_count workspaces available (one pager dot each)"
else
    fails "only ${ws_count:-0} workspace(s) exist — the reference's pager shows 5 dots and Super+1..5 need 5"
fi

# ---------------------------------------------------------------------------
section "Theme, icons, fonts"
theme=$(xfconf_get "$RICE_CHANNEL_XSETTINGS" /Net/ThemeName 2>/dev/null || true)
icontheme=$(xfconf_get "$RICE_CHANNEL_XSETTINGS" /Net/IconThemeName 2>/dev/null || true)
theme_dir=""
for d in "$HOME/.themes" "$HOME/.local/share/themes" /usr/share/themes; do
    if [ -n "$theme" ] && { [ -f "$d/$theme/gtk-3.0/gtk.css" ] || [ -f "$d/$theme/gtk-2.0/gtkrc" ]; }; then
        theme_dir="$d/$theme"; break
    fi
done
if [ -n "$theme_dir" ]; then
    pass "GTK theme: $theme ($theme_dir)"
elif [ -n "$theme" ]; then
    warns "GTK theme '$theme' is configured but not installed (no gtk-3.0/gtk.css) — GTK falls back to a default theme"
else
    warns "no GTK theme configured"
fi
for d in "$HOME/.icons" "$HOME/.local/share/icons" /usr/share/icons; do
    if [ -n "$icontheme" ] && [ -f "$d/$icontheme/index.theme" ]; then icons_found=1; break; fi
done
if [ "${icons_found:-0}" = 1 ]; then
    pass "icon theme: $icontheme"
elif [ -n "$icontheme" ]; then
    warns "icon theme '$icontheme' is configured but not installed"
else
    warns "no icon theme configured"
fi
if have_cmd fc-list && grep -qi 'FiraCode Nerd Font' < <(fc-list 2>/dev/null); then
    pass "FiraCode Nerd Font installed"
else
    fails "FiraCode Nerd Font missing — glyphs will not render"
fi
compositing=$(xfconf_get "$RICE_CHANNEL_WM" /general/use_compositing 2>/dev/null || echo true)
if [ "$compositing" = "true" ]; then
    pass "xfwm4 compositing enabled (panel transparency/rounded corners)"
else
    fails "xfwm4 compositing disabled — the panel will not be translucent"
fi

# ---------------------------------------------------------------------------
section "Dock"
if [ "${RICE_DOCK_INSTALLED:-0}" = 1 ]; then
    if have_cmd plank; then
        pass "plank present ($(command -v plank))"
    else
        fails "state says the dock was configured but plank is gone"
    fi
    schema="net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/"
    if have_cmd gsettings; then
        dock_pos=$(gsettings get "$schema" position 2>/dev/null || true)
        dock_align=$(gsettings get "$schema" alignment 2>/dev/null || true)
        dock_theme=$(gsettings get "$schema" theme 2>/dev/null || true)
        dock_icon=$(gsettings get "$schema" icon-size 2>/dev/null || true)
        if [ -n "$dock_pos" ]; then
            pass "dock settings: position=${dock_pos} alignment=${dock_align} icon-size=${dock_icon} theme=${dock_theme}"
        else
            fails "cannot read the dock settings (schema missing?)"
        fi
    fi
    if [ -n "${RICE_DOCK_ITEMS:-}" ]; then
        count=0
        IFS='|' read -r -a items <<<"$RICE_DOCK_ITEMS"
        for item in "${items[@]}"; do
            [ -f "$RICE_XDG_CONFIG_HOME/plank/dock1/launchers/$item" ] && count=$((count + 1))
        done
        if [ "$count" -eq "${#items[@]}" ]; then
            pass "${count} dock launcher(s) present"
        else
            warns "only ${count}/${#items[@]} dock launchers present"
        fi
    fi
    if pgrep -u "$UID" -x plank >/dev/null 2>&1; then
        pass "plank is running"
    else
        warns "plank is not running (starts at next login)"
    fi
else
    warns "dock was not configured (plank missing or --no-dock)"
fi

# ---------------------------------------------------------------------------
printf '\n%s%d checks: %s%d failed%s, %s%d warning(s)%s\n' \
    "$_C_BOLD" "$CHECKS" \
    "${FAILS:+$_C_RED}" "$FAILS" "$_C_RESET" \
    "$_C_YELLOW" "$WARNS" "$_C_RESET"

if [ "$FAILS" -gt 0 ]; then
    printf '%svalidation FAILED%s — see docs/troubleshooting.md\n' "$_C_RED" "$_C_RESET"
    exit 1
fi
printf '%svalidation passed%s\n' "$_C_GREEN" "$_C_RESET"
exit 0
