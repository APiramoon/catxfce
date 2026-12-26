#!/usr/bin/env bash
#
# Configure the Plank dock shown at the bottom of the reference screenshot.
#
# Works with both packages that provide /usr/bin/plank:
#   * plank           (official Arch/CachyOS repository, 0.11.89)
#   * plank-reloaded  (AUR / Chaotic-AUR — preferred, still "Stupidly Simple")
# Since Plank 0.11.0 dock preferences live in GSettings
# (net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/),
# the .dockitem launchers stay plain files in ~/.config/plank/dock1/launchers.
#
# Only files/settings created by this script are recorded, so uninstall.sh
# can remove exactly those.
#
# Usage: scripts/setup-dock.sh [--dry-run] [--apps a.desktop,b.desktop]
#                              [--icon-size N] [--no-start] [--verbose]

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$(cd -- "$SELF_DIR/.." && pwd -P)"
# shellcheck source=../lib/common.sh
. "$RICE_ROOT/lib/common.sh"

DRY_RUN=0
START_DOCK=1
ICON_SIZE=""
DOCK_APPS=""

while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        --verbose) export RICE_VERBOSE=1 ;;
        --apps) shift; DOCK_APPS="${1:?--apps needs a value}" ;;
        --icon-size) shift; ICON_SIZE="${1:?--icon-size needs a value}" ;;
        --no-start) START_DOCK=0 ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

[ -n "${RICE_STATE_DIR:-}" ] || RICE_STATE_DIR="$RICE_STATE_DIR_DEFAULT"
export RICE_STATE_DIR

SCHEMA_PATH="net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/"
PLANK_CONFIG_DIR="$RICE_XDG_CONFIG_HOME/plank/dock1"
LAUNCHERS_DIR="$PLANK_CONFIG_DIR/launchers"
DOCK_TABLE="$RICE_ROOT/config/dock/gsettings.tsv"
LAUNCHER_TABLE="$RICE_ROOT/config/dock/launchers.conf"

step "Plank dock"

PLANK_BIN=""
for candidate in plank plank-reloaded; do
    if have_cmd "$candidate"; then PLANK_BIN=$candidate; break; fi
done

if [ -z "$PLANK_BIN" ]; then
    warn "plank is not installed — skipping the dock"
    warn "install it with: sudo pacman -S --needed plank     (or plank-reloaded from the AUR/Chaotic-AUR)"
    save_state "RICE_DOCK_INSTALLED=0"
    exit 0
fi
dim "  using $PLANK_BIN ($(command -v "$PLANK_BIN"))"

if ! have_cmd gsettings; then
    warn "gsettings not available (glib2) — cannot configure the dock"
    save_state "RICE_DOCK_INSTALLED=0"
    exit 0
fi

dock_schema_present() {
    grep -qx 'net.launchpad.plank.dock.settings' < <(gsettings list-schemas 2>/dev/null)
}
if ! dock_schema_present; then
    warn "the Plank GSettings schema is missing — the dock cannot be configured"
    warn "reinstall plank (or plank-reloaded) so that its schema is registered"
    save_state "RICE_DOCK_INSTALLED=0"
    exit 0
fi

# ---------------------------------------------------------------------------
# Launchers
# ---------------------------------------------------------------------------

# Marker used in the launcher table for Plank's separator item.
DOCK_SEPARATOR="__separator__"

# raw_slot <slot> -> prints the candidate list of that slot, verbatim
raw_slot() {
    local slot=$1
    grep -vE '^[[:space:]]*(#|$)' "$LAUNCHER_TABLE" \
        | awk -F'\t' -v s="$slot" '$1 == s {print $2; exit}'
}

# resolve_launcher <slot> -> prints the absolute .desktop path
resolve_launcher() {
    local slot=$1 line candidates candidate dir id
    line=$(grep -vE '^[[:space:]]*(#|$)' "$LAUNCHER_TABLE" | awk -F'\t' -v s="$slot" '$1 == s {print $2; exit}')
    [ -n "$line" ] || return 1

    if [ "$line" = "__xdg_default__" ]; then
        id=$(default_web_browser_desktop_id || true)
        if [ -n "$id" ]; then
            candidates=$id
        else
            candidates="firefox.desktop,chromium.desktop,brave-browser.desktop,google-chrome.desktop"
        fi
    else
        candidates=$line
    fi

    for candidate in ${candidates//,/ }; do
        for dir in "$RICE_XDG_DATA_HOME/applications" "$HOME/.local/share/applications" \
                   /usr/local/share/applications /usr/share/applications; do
            if [ -f "$dir/$candidate" ]; then
                printf '%s\n' "$dir/$candidate"
                return 0
            fi
        done
    done
    return 1
}

desired=()      # "<name as .dockitem>" list
if [ -n "$DOCK_APPS" ]; then
    for id in ${DOCK_APPS//,/ }; do
        for dir in "$RICE_XDG_DATA_HOME/applications" "$HOME/.local/share/applications" \
                   /usr/local/share/applications /usr/share/applications; do
            if [ -f "$dir/$id" ]; then
                desired+=("$dir/$id")
                break
            fi
        done
    done
else
    # Slots are taken from the table in file order, so the dock reproduces the
    # reference sequence (terminal, files, separator, browser, ...) without a
    # second hard-coded list here.
    mapfile -t SLOTS < <(grep -vE '^[[:space:]]*(#|$)' "$LAUNCHER_TABLE" | cut -f1)
    for slot in "${SLOTS[@]}"; do
        if [ "$(raw_slot "$slot")" = "--separator--" ]; then
            desired+=("$DOCK_SEPARATOR")
            continue
        fi
        if path=$(resolve_launcher "$slot"); then
            desired+=("$path")
        fi
    done
fi

if [ ${#desired[@]} -eq 0 ]; then
    warn "no launchers could be resolved — the dock will start empty"
fi

written_items=""
if [ "$DRY_RUN" = 0 ]; then
    mkdir -p -- "$LAUNCHERS_DIR"
fi

idx=0
for path in "${desired[@]}"; do
    if [ "$path" = "$DOCK_SEPARATOR" ]; then
        name="separator.dockitem"
        if [ "$DRY_RUN" = 1 ]; then
            log "  [dry-run] launcher ${LAUNCHERS_DIR}/${name} (separator)"
        else
            {
                printf '[PlankDockItemPreferences]\n'
                printf 'Launcher=separator\n'
            } >"$LAUNCHERS_DIR/$name"
            written_items="${written_items:+$written_items|}$name"
            idx=$((idx + 1))
        fi
        continue
    fi
    base=$(basename -- "$path")
    name="${base%.desktop}.dockitem"
    uri="file://$path"
    if [ "$DRY_RUN" = 1 ]; then
        log "  [dry-run] launcher ${LAUNCHERS_DIR}/${name} -> ${uri}"
    else
        {
            printf '[PlankDockItemPreferences]\n'
            printf 'Launcher=%s\n' "$uri"
        } >"$LAUNCHERS_DIR/$name"
        written_items="${written_items:+$written_items|}$name"
        idx=$((idx + 1))
    fi
done
if [ "$DRY_RUN" = 0 ] && [ "$idx" -gt 0 ]; then
    ok "$idx dock launcher(s) written to $LAUNCHERS_DIR"
fi

# Remove launchers that this project created earlier but no longer wants.
if [ "$DRY_RUN" = 0 ] && load_state 2>/dev/null && [ -n "${RICE_DOCK_ITEMS:-}" ]; then
    IFS='|' read -r -a old_items <<<"$RICE_DOCK_ITEMS"
    IFS='|' read -r -a new_items <<<"$written_items"
    for old in "${old_items[@]}"; do
        [ -n "$old" ] || continue
        keep=0
        for new in "${new_items[@]}"; do
            if [ "$old" = "$new" ]; then keep=1; fi
        done
        if [ "$keep" = 0 ] && [ -f "$LAUNCHERS_DIR/$old" ]; then
            rm -f -- "$LAUNCHERS_DIR/$old"
            dim "  removed stale launcher $old"
        fi
    done
fi

# ---------------------------------------------------------------------------
# Preferences (GSettings)
# ---------------------------------------------------------------------------
dock_previous="$RICE_STATE_DIR/dock-previous.tsv"
if [ ! -f "$dock_previous" ]; then
    printf '# key\tstate\tvalue\n' >"$dock_previous"
fi

record_dock_previous() { # record_dock_previous <key>
    local key=$1 value state
    if grep -qF "$(printf '%s\t' "$key")" "$dock_previous" 2>/dev/null; then return 0; fi
    if value=$(gsettings get "$SCHEMA_PATH" "$key" 2>/dev/null); then
        state="present"
    else
        state="absent"; value=""
    fi
    printf '%s\t%s\t%s\n' "$key" "$state" "$value" >>"$dock_previous"
}

while IFS=$'\t' read -r key value; do
    case ${key:-} in ''|'#'*) continue ;; esac
    [ -n "${value:-}" ] || continue
    if [ "$key" = "icon-size" ] && [ -n "$ICON_SIZE" ]; then
        value=$ICON_SIZE
    fi
    if [ "$DRY_RUN" = 1 ]; then
        log "  [dry-run] gsettings set $SCHEMA_PATH $key $value"
        continue
    fi
    record_dock_previous "$key"
    if ! gsettings set "$SCHEMA_PATH" "$key" "$value" 2>/dev/null; then
        # Older/newer schemas may use the numeric enum instead of the nick.
        case $value in
            bottom) gsettings set "$SCHEMA_PATH" "$key" 3 2>/dev/null || \
                    warn "gsettings set $key $value failed" ;;
            center) gsettings set "$SCHEMA_PATH" "$key" 3 2>/dev/null || \
                    warn "gsettings set $key $value failed" ;;
            intelligent) gsettings set "$SCHEMA_PATH" "$key" 1 2>/dev/null || \
                    warn "gsettings set $key $value failed" ;;
            *) warn "gsettings set $key $value failed" ;;
        esac
    fi
done < <(grep -vE '^[[:space:]]*(#|$)' "$DOCK_TABLE")

# dock-items: deterministic first start
if [ "$DRY_RUN" = 0 ] && [ -n "$written_items" ]; then
    item_array="["
    sep=""
    IFS='|' read -r -a items <<<"$written_items"
    for item in "${items[@]}"; do
        item_array="${item_array}${sep}'${item}'"
        sep=", "
    done
    item_array="${item_array}]"
    record_dock_previous "dock-items"
    gsettings set "$SCHEMA_PATH" "dock-items" "$item_array" 2>/dev/null || \
        warn "could not preset dock-items (the dock fills this itself)"
fi

# ---------------------------------------------------------------------------
# Autostart + start
# ---------------------------------------------------------------------------
system_autostart=""
for f in /etc/xdg/autostart/*plank*.desktop "$HOME/.config/autostart/"*plank*.desktop; do
    if [ -f "$f" ]; then system_autostart=$f; break; fi
done

if [ -z "$system_autostart" ]; then
    entry="$RICE_AUTOSTART_DIR/xfce4-panel-rice-dock.desktop"
    if [ "$DRY_RUN" = 1 ]; then
        log "  [dry-run] autostart entry $entry"
    else
        mkdir -p -- "$RICE_AUTOSTART_DIR"
        render_template "$RICE_ROOT/config/autostart/dock.desktop.in" "$entry" \
            "PLANK_BIN=$(command -v "$PLANK_BIN")"
        ok "dock autostart entry installed"
    fi
else
    dim "  autostart already provided by $system_autostart"
fi

if [ "$START_DOCK" = 1 ] && [ "$DRY_RUN" = 0 ] && have_x11_session; then
    if pgrep -u "$UID" -x plank >/dev/null 2>&1; then
        # restart so the new preferences are picked up immediately
        pkill -u "$UID" -x plank >/dev/null 2>&1 || true
        sleep 1
    fi
    if ! pgrep -u "$UID" -x plank >/dev/null 2>&1; then
        (setsid "$PLANK_BIN" >/dev/null 2>&1 &) || warn "could not start $PLANK_BIN"
        sleep 1
    fi
fi

if [ "$DRY_RUN" = 0 ]; then
    save_state "RICE_DOCK_INSTALLED=1" "RICE_DOCK_ITEMS=$written_items" "RICE_DOCK_BIN=$PLANK_BIN"
fi
ok "dock configured"
