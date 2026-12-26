#!/usr/bin/env bash
#
# Wallpaper colour watcher — port of Wal-Color/wallpaper-watcher.sh from
# https://github.com/zFlowy/xfce4-panel-rice (MIT).
#
# Waits (event driven, no polling) for
#   * a wallpaper change in the xfce4-desktop channel, or
#   * a workspace switch (every workspace can have its own wallpaper)
# and then re-runs wallpaper-colors.py after a short debounce.
#
# Cost when idle: zero.  Two xfconf/x11 listeners block on events.
#
# Started automatically at login by
#   ~/.config/autostart/xfce4-panel-rice-colors.desktop
# Toggle with: xfce4-panel-rice-watcher-toggle

set -u

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# When installed, the python script sits next to this file; in the repository
# it does too. Prefer the installed data dir, then the source tree.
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

COLORS_SCRIPT="$(find_colors_script)" || {
    printf 'wallpaper-watcher: wallpaper-colors.py not found\n' >&2
    exit 1
}
PYTHON="${RICE_PYTHON:-python3}"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/wallpaper-accent"
STATE_FILE="$STATE_DIR/watcher.state"
LOG_FILE="$STATE_DIR/watcher.log"
LOCK_FILE="${XDG_RUNTIME_DIR:-$STATE_DIR}/xfce4-panel-rice-watcher.lock"
DEBOUNCE_SECONDS="${RICE_DEBOUNCE:-2}"

mkdir -p "$STATE_DIR"

# --- logging (kept small: truncated above 256 KiB) --------------------------
log() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$LOG_FILE" 2>/dev/null || true
    if [ -t 1 ]; then printf '%s\n' "$*"; fi
}
rotate_log() {
    if [ -f "$LOG_FILE" ] && [ "$(wc -c <"$LOG_FILE" 2>/dev/null || echo 0)" -gt 262144 ]; then
        tail -n 400 "$LOG_FILE" >"$LOG_FILE.tmp" 2>/dev/null && mv -f "$LOG_FILE.tmp" "$LOG_FILE"
    fi
}

if [ ! -f "$STATE_FILE" ]; then
    printf 'enabled\n' >"$STATE_FILE"
fi

is_enabled() { [ -f "$STATE_FILE" ] && [ "$(cat "$STATE_FILE" 2>/dev/null)" = "enabled" ]; }

# --- single instance --------------------------------------------------------
mkdir -p "$(dirname -- "$LOCK_FILE")" 2>/dev/null || true
if command -v flock >/dev/null 2>&1; then
    exec 9>"$LOCK_FILE"
    if ! flock -n 9; then
        log "another watcher instance is already running — exiting"
        exit 0
    fi
fi

MONITOR_PID=""
FIFO=""
cleanup() {
    [ -n "$MONITOR_PID" ] && kill "$MONITOR_PID" 2>/dev/null || true
    [ -n "$FIFO" ] && rm -f "$FIFO" 2>/dev/null || true
    exec 3<&- 2>/dev/null || true
    exit 0
}
trap cleanup EXIT INT TERM

run_colors() {
    rotate_log
    if "$PYTHON" "$COLORS_SCRIPT" >>"$LOG_FILE" 2>&1; then
        log "colours refreshed from wallpaper"
    else
        log "colour refresh failed (see lines above)"
    fi
}

# --- initial run -----------------------------------------------------------
if is_enabled; then
    log "starting XFCE wallpaper colour watcher (debounce ${DEBOUNCE_SECONDS}s)"
    run_colors
else
    log "watcher started but dynamic colours are disabled — idling"
fi

FIFO="${XDG_RUNTIME_DIR:-$STATE_DIR}/xfce4-panel-rice-watcher.fifo"
rm -f "$FIFO" 2>/dev/null || true
if ! mkfifo "$FIFO" 2>/dev/null; then
    FIFO="$STATE_DIR/watcher.fifo"
    rm -f "$FIFO" 2>/dev/null || true
    mkfifo "$FIFO" 2>/dev/null || { log "cannot create FIFO — exiting"; exit 1; }
fi

start_monitors() {
    (
        if command -v xfconf-query >/dev/null 2>&1; then
            xfconf-query -c xfce4-desktop -m 2>/dev/null |
                grep --line-buffered -E 'last-image|image-style|image-path' &
        fi
        if command -v xprop >/dev/null 2>&1; then
            xprop -root -spy _NET_CURRENT_DESKTOP 2>/dev/null &
        fi
        wait
    ) >"$FIFO" 2>/dev/null &
    MONITOR_PID=$!
}

start_monitors
exec 3<"$FIFO" || { log "cannot open watcher FIFO — exiting"; exit 1; }

pending=0
last_event=0
while :; do
    if read -r -t 1 -u 3 line; then
        case $line in
            *last-image*|*image-style*|*image-path*|*_NET_CURRENT_DESKTOP*)
                pending=1
                last_event=$SECONDS
                ;;
        esac
    else
        status=$?
        if [ "$status" -le 128 ]; then
            # EOF or read error: the monitors died (xfconfd restart, session
            # teardown, …) — reconnect after a short pause.
            exec 3<&- 2>/dev/null || true
            [ -n "$MONITOR_PID" ] && kill "$MONITOR_PID" 2>/dev/null || true
            sleep 3
            start_monitors
            exec 3<"$FIFO" 2>/dev/null || exit 1
            pending=0
            continue
        fi
        # timeout: apply the debounce
        if [ "$pending" -eq 1 ] && [ $((SECONDS - last_event)) -ge "$DEBOUNCE_SECONDS" ]; then
            pending=0
            is_enabled && run_colors
        fi
    fi
done
