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
#                              [--icon-size N] [--gap-size N] [--no-start]
#                              [--dock-variant auto|reloaded|classic] [--verbose]
#
# Plank vs Plank Reloaded: both install the binary `plank` and use the same
# GSettings schema, so the variant is detected from the package name, the
# Reloaded-only `anchor-docklets` key and the shipped `Minimal` theme.  Only
# Plank Reloaded supports the reference's floating dock offset (gap-size).

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$(cd -- "$SELF_DIR/.." && pwd -P)"
# shellcheck source=../lib/common.sh
. "$RICE_ROOT/lib/common.sh"

DRY_RUN=0
START_DOCK=1
ICON_SIZE=""
DOCK_APPS=""
DOCK_VARIANT="auto"
DOCK_GAP_SIZE=""

while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        --verbose) export RICE_VERBOSE=1 ;;
        --apps) shift; DOCK_APPS="${1:?--apps needs a value}" ;;
        --icon-size) shift; ICON_SIZE="${1:?--icon-size needs a value}" ;;
        --dock-variant) shift; DOCK_VARIANT="${1:?--dock-variant needs auto|reloaded|classic}" ;;
        --gap-size) shift; DOCK_GAP_SIZE="${1:?--gap-size needs a value}" ;;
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
# Float offset: every supplied screenshot crops the desktop *below* the dock
# icons (the Reddit caption bar starts at y~921-1004), so the reference's
# distance to the screen edge cannot be measured - 19 px is a deliberate
# choice that keeps the dock visually detached, not a measurement
# (docs/visual-specification.md §6).  Plank Reloaded exposes the offset as
# `gap-size` ("the size of the gap between the dock and the screen edge",
# verified against its data/net.launchpad.plank.gschema.xml, default 0).
# Pass --gap-size 0 for a dock that sits flush on the screen edge.
DOCK_GAP_SIZE="${DOCK_GAP_SIZE:-19}"
LAUNCHER_TABLE="$RICE_ROOT/config/dock/launchers.conf"

step "Plank dock"

# Plank Reloaded installs its binary as `plank` too ("the command to use is
# simply plank"), so the binary name alone cannot tell the two docks apart -
# detect_dock_variant() below looks at the package, the GSettings schema and
# the shipped themes instead.
PLANK_BIN=""
for candidate in plank plank-reloaded; do
    if have_cmd "$candidate"; then PLANK_BIN=$candidate; break; fi
done

if [ -z "$PLANK_BIN" ]; then
    warn "plank is not installed — skipping the dock"
    warn "install it with: yay -S plank-reloaded   (AUR; plank-reloaded-git is in Chaotic-AUR)"
    warn "classic 'plank' from extra conflicts with it and cannot reproduce the"
    warn "reference dock — this installer never installs or substitutes it."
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
# Which dock is this?
# ---------------------------------------------------------------------------
# Plank Reloaded and classic Plank share the binary name (`plank`), the user
# data directories and even the GSettings schema id, so neither the command
# name nor the schema id can distinguish them.  Reloaded-only signals:
#   * the package name (AUR `plank-reloaded` / `plank-reloaded-git`, which
#     `Conflicts: plank` and `Provides: plank`),
#   * the `anchor-docklets` GSettings key (Reloaded only, verified against
#     data/net.launchpad.plank.gschema.xml upstream),
#   * the shipped `Minimal` theme directory (Reloaded only).
detect_dock_variant() {
    local keys
    if have_cmd pacman; then
        if [ -n "$(pacman -Qq plank-reloaded 2>/dev/null)" ] \
            || [ -n "$(pacman -Qq plank-reloaded-git 2>/dev/null)" ]; then
            printf 'reloaded\n'
            return 0
        fi
        if [ -n "$(pacman -Qq plank 2>/dev/null)" ]; then
            printf 'classic\n'
            return 0
        fi
    fi
    keys=$(gsettings list-keys net.launchpad.plank.dock.settings 2>/dev/null || true)
    if [ -n "$keys" ]; then
        if grep -qx 'anchor-docklets' <<<"$keys"; then
            printf 'reloaded\n'
        else
            printf 'classic\n'
        fi
        return 0
    fi
    if [ -d /usr/share/plank/themes/Minimal ]; then
        printf 'reloaded\n'
        return 0
    fi
    printf 'unknown\n'
}

if [ "$DOCK_VARIANT" = "auto" ]; then
    DOCK_VARIANT=$(detect_dock_variant)
fi
case $DOCK_VARIANT in
    reloaded) ok "dock: Plank Reloaded (binary: $PLANK_BIN)" ;;
    classic)
        warn "dock: classic Plank detected (binary: $PLANK_BIN)"
        warn "  classic Plank cannot reproduce the reference's floating pill:"
        warn "  its gap-size key does not mean 'gap to the screen edge' and it has"
        warn "  no anchor-docklets/Minimal-theme support."
        warn "  Plank Reloaded is the upstream the reference uses:"
        warn "    sudo pacman -Rns plank && yay -S plank-reloaded"
        warn "  (see docs/installation.md section 4.1 - the packages conflict, so the"
        warn "   classic one has to go first; classic Plank is kept as it is"
        warn "   until you do this yourself.)"
        warn "  Do not install both: the packages conflict."
        ;;
    *)
        warn "dock: could not tell classic Plank from Plank Reloaded"
        warn "  assuming classic behaviour; pass --dock-variant reloaded if you know"
        warn "  better (verify with: gsettings list-keys net.launchpad.plank.dock.settings)"
        DOCK_VARIANT="unknown"
        ;;
esac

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
# install.sh creates the state tree; running this script on its own (as the
# docs allow) must not fail on a missing directory.
if [ "$DRY_RUN" = 0 ]; then
    mkdir -p -- "$RICE_STATE_DIR" 2>/dev/null || true
fi
dock_previous="$RICE_STATE_DIR/dock-previous.tsv"
if [ "$DRY_RUN" = 0 ] && [ ! -f "$dock_previous" ]; then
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

# gap-size: the reference pill floats 19 px above the bottom edge.  Only
# Plank Reloaded interprets the key that way, so classic/unknown builds get the
# neutral 0 instead of a value with an unknown meaning.
case $DOCK_VARIANT in
    reloaded) want_gap=$DOCK_GAP_SIZE ;;
    *)        want_gap=0 ;;
esac
if [ "$DRY_RUN" = 1 ]; then
    log "  [dry-run] gsettings set $SCHEMA_PATH gap-size $want_gap (variant: $DOCK_VARIANT)"
else
    record_dock_previous "gap-size"
    if gsettings set "$SCHEMA_PATH" "gap-size" "$want_gap" 2>/dev/null; then
        if [ "$DOCK_VARIANT" = "reloaded" ]; then
            ok "dock gap (float above the screen edge) -> ${want_gap}px"
        else
            dim "  gap-size left at ${want_gap}px (variant: ${DOCK_VARIANT})"
        fi
    else
        warn "could not set gap-size (schema without that key?)"
    fi
fi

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
    save_state "RICE_DOCK_INSTALLED=1" \
        "RICE_DOCK_VARIANT=$DOCK_VARIANT" \
        "RICE_DOCK_BIN=$PLANK_BIN" \
        "RICE_DOCK_ITEMS=$written_items"
fi
ok "dock configured"
