#!/usr/bin/env bash
#
# Enable / disable the dynamic wallpaper colours.
#
#   xfce4-panel-rice-watcher-toggle            # toggle
#   xfce4-panel-rice-watcher-toggle status     # print current state
#   xfce4-panel-rice-watcher-toggle on|off     # set explicitly
#
# Port of Wal-Color/wal-watcher-toggle.sh from
# https://github.com/zFlowy/xfce4-panel-rice (MIT).

set -u

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

find_colors_script() {
    local candidate
    for candidate in \
        "${RICE_DATA_DIR:-}" \
        "$HOME/.local/share/xfce4-panel-rice" \
        "$SELF_DIR" \
        "$SELF_DIR/.."
    do
        [ -n "$candidate" ] || continue
        if [ -x "$candidate/scripts/wallpaper-colors.py" ]; then
            printf '%s\n' "$candidate/scripts/wallpaper-colors.py"
            return 0
        fi
        if [ -x "$candidate/wallpaper-colors.py" ]; then
            printf '%s\n' "$candidate/wallpaper-colors.py"
            return 0
        fi
    done
    return 1
}

COLORS_SCRIPT="$(find_colors_script || true)"
PYTHON="${RICE_PYTHON:-python3}"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/wallpaper-accent"
STATE_FILE="$STATE_DIR/watcher.state"
mkdir -p "$STATE_DIR"

[ -f "$STATE_FILE" ] || printf 'enabled\n' >"$STATE_FILE"

notify() {
    command -v notify-send >/dev/null 2>&1 || return 0
    notify-send "Wallpaper Accent" "$1" -i "${2:-dialog-information}" >/dev/null 2>&1 || true
}

current() { cat "$STATE_FILE" 2>/dev/null || printf 'enabled\n'; }

enable() {
    printf 'enabled\n' >"$STATE_FILE"
    notify "Dynamic panel colours ENABLED" dialog-information
    if [ -n "$COLORS_SCRIPT" ]; then
        "$PYTHON" "$COLORS_SCRIPT" >/dev/null 2>&1 &
    fi
}

disable() {
    printf 'disabled\n' >"$STATE_FILE"
    notify "Dynamic panel colours DISABLED" dialog-warning
}

case "${1:-toggle}" in
    status)
        printf '%s\n' "$(current)"
        ;;
    on|enable|enabled|true|1)
        enable
        ;;
    off|disable|disabled|false|0)
        disable
        ;;
    toggle|'')
        if [ "$(current)" = "enabled" ]; then disable; else enable; fi
        ;;
    -h|--help|help)
        sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
        ;;
    *)
        printf 'usage: %s [status|on|off|toggle]\n' "$(basename -- "$0")" >&2
        exit 2
        ;;
esac
