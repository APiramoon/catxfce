#!/usr/bin/env bash
#
# xfce4-panel-rice — uninstaller
#
# Removes exactly what install.sh introduced:
#   * the three-panel layout and every panel plugin it created
#     (previous values are replayed from <state>/xfconf-previous.tsv)
#   * the managed block in ~/.config/gtk-3.0/gtk.css
#   * the colour watcher autostart entry and running watcher process
#   * the dock launchers / dock settings it created
#   * the files in ~/.local/share/xfce4-panel-rice and the command wrappers
#
# It does not touch anything else.  Backups stay in
# ~/.local/state/xfce4-panel-rice/backups (use --purge to delete them too).
#
# Usage: ./uninstall.sh [--dry-run] [--yes] [--purge] [--keep-files]

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$SELF_DIR"
# shellcheck source=lib/common.sh
. "$RICE_ROOT/lib/common.sh"

DRY_RUN=0
ASSUME_YES=0
PURGE=0
KEEP_FILES=0

while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        -y|--yes) ASSUME_YES=1 ;;
        --purge) PURGE=1 ;;
        --keep-files) KEEP_FILES=1 ;;
        --verbose) RICE_VERBOSE=1; export RICE_VERBOSE ;;
        -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

[ -n "${RICE_STATE_DIR:-}" ] || RICE_STATE_DIR="$RICE_STATE_DIR_DEFAULT"
export RICE_STATE_DIR
[ -n "${RICE_DATA_DIR:-}" ] || RICE_DATA_DIR="$RICE_DATA_DIR_DEFAULT"
export RICE_DATA_DIR

confirm() {
    [ "$ASSUME_YES" = 1 ] && return 0
    [ -t 0 ] || return 1
    local answer
    read -r -p "$1 [y/N] " answer
    case ${answer:-n} in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

step "xfce4-panel-rice — uninstall"

if ! load_state 2>/dev/null; then
    warn "no install state found in $RICE_STATE_DIR"
    warn "nothing to uninstall (or the state file was removed)"
    if [ "$PURGE" = 1 ] && [ -d "$RICE_DATA_DIR" ]; then
        warn "removing leftover files in $RICE_DATA_DIR"
        [ "$DRY_RUN" = 0 ] && rm -rf -- "$RICE_DATA_DIR"
    fi
    exit 0
fi

if ! confirm "Remove the rice and restore the previous XFCE panel configuration?"; then
    log "aborted"
    exit 1
fi

# ---------------------------------------------------------------------------
# 1. Stop the background pieces we started
# ---------------------------------------------------------------------------
step "Stopping background processes"
if [ "$DRY_RUN" = 1 ]; then
    dim "  [dry-run] stop wallpaper watcher / plank"
else
    pkill -u "$UID" -f 'wallpaper-watcher.sh' >/dev/null 2>&1 || true
    ok "wallpaper watcher stopped"
    if [ "${RICE_DOCK_INSTALLED:-0}" = 1 ] && pgrep -u "$UID" -x plank >/dev/null 2>&1; then
        pkill -u "$UID" -x plank >/dev/null 2>&1 || true
        ok "plank stopped"
    fi
fi

# ---------------------------------------------------------------------------
# 2. Autostart entries
# ---------------------------------------------------------------------------
step "Autostart entries"
for entry in "$RICE_AUTOSTART_DIR/xfce4-panel-rice-colors.desktop" \
             "$RICE_AUTOSTART_DIR/xfce4-panel-rice-dock.desktop"; do
    if [ -f "$entry" ]; then
        if [ "$DRY_RUN" = 1 ]; then
            dim "  [dry-run] remove $entry"
        else
            rm -f -- "$entry"
            ok "removed $entry"
        fi
    fi
done

# ---------------------------------------------------------------------------
# 3. Stylesheet
# ---------------------------------------------------------------------------
step "Panel stylesheet"
if [ -f "$RICE_GTK3_CSS" ]; then
    if grep -q 'xfce4-panel-rice: managed-block:begin' "$RICE_GTK3_CSS"; then
        if [ "$DRY_RUN" = 1 ]; then
            dim "  [dry-run] strip managed block from $RICE_GTK3_CSS"
        else
            tmp=$(mktemp)
            awk '
                /xfce4-panel-rice: managed-block:begin/ { skip = 1; next }
                /xfce4-panel-rice: managed-block:end/   { skip = 0; next }
                !skip { print }
            ' "$RICE_GTK3_CSS" >"$tmp"
            if [ -n "$(tr -d '[:space:]' <"$tmp")" ]; then
                install -m 0644 -- "$tmp" "$RICE_GTK3_CSS"
                ok "managed block removed from gtk.css (your own rules are kept)"
            else
                rm -f -- "$RICE_GTK3_CSS"
                ok "gtk.css removed (it only contained the managed block)"
            fi
            rm -f -- "$tmp"
        fi
    else
        dim "  no managed block present"
    fi
else
    dim "  gtk.css does not exist"
fi

# ---------------------------------------------------------------------------
# 4. Dock
# ---------------------------------------------------------------------------
step "Dock"
if [ "${RICE_DOCK_INSTALLED:-0}" = 1 ]; then
    if [ -n "${RICE_DOCK_ITEMS:-}" ]; then
        IFS='|' read -r -a dock_items <<<"$RICE_DOCK_ITEMS"
        for item in "${dock_items[@]}"; do
            [ -n "$item" ] || continue
            target="$RICE_XDG_CONFIG_HOME/plank/dock1/launchers/$item"
            if [ -f "$target" ]; then
                if [ "$DRY_RUN" = 1 ]; then
                    dim "  [dry-run] remove $target"
                else
                    rm -f -- "$target"
                    ok "removed dock launcher $item"
                fi
            fi
        done
    fi
    if [ "$DRY_RUN" = 1 ]; then
        dock_restore_gsettings --dry-run || true
    elif dock_restore_gsettings; then
        ok "dock preferences restored"
    else
        dim "  no recorded dock preferences to restore"
    fi
else
    dim "  dock was not managed by this installation"
fi

# ---------------------------------------------------------------------------
# 5. xfconf properties
# ---------------------------------------------------------------------------
step "Restoring xfconf properties"
snapshot=$(xfconf_snapshot_file)
if [ -f "$snapshot" ]; then
    import_args=()
    [ "$DRY_RUN" = 1 ] && import_args+=(--dry-run)
    if python3 "$RICE_ROOT/scripts/xfconf-restore.py" --snapshot "$snapshot" "${import_args[@]}"; then
        ok "panel, shortcut, theme and workspace settings restored"
    else
        warn "some properties could not be restored — see the messages above"
    fi
else
    warn "no property snapshot found ($snapshot)"
    warn "fall back to ./restore-backup.sh to restore the XML backups"
fi

# ---------------------------------------------------------------------------
# 6. Files
# ---------------------------------------------------------------------------
step "Files"
if [ "$KEEP_FILES" = 1 ]; then
    dim "  keeping $RICE_DATA_DIR (--keep-files)"
elif [ -d "$RICE_DATA_DIR" ]; then
    if [ "$DRY_RUN" = 1 ]; then
        dim "  [dry-run] remove $RICE_DATA_DIR"
    else
        rm -rf -- "$RICE_DATA_DIR"
        ok "removed $RICE_DATA_DIR"
    fi
fi

for name in xfce4-panel-rice-colors xfce4-panel-rice-watcher \
            xfce4-panel-rice-watcher-toggle xfce4-panel-rice-diagnose; do
    for dir in "${RICE_BIN_DIR:-$RICE_BIN_DIR_DEFAULT}" "$HOME/.local/bin"; do
        [ -L "$dir/$name" ] || continue
        if [ "$DRY_RUN" = 1 ]; then
            dim "  [dry-run] remove $dir/$name"
        else
            rm -f -- "$dir/$name"
            ok "removed $dir/$name"
        fi
    done
done

# ---------------------------------------------------------------------------
# 7. Restart + state
# ---------------------------------------------------------------------------
step "Restarting the panel"
if [ "$DRY_RUN" = 1 ]; then
    dim "  [dry-run] xfce4-panel --restart"
else
    restart_panel && ok "panel restarted with the restored configuration"
fi

if [ "$DRY_RUN" = 0 ]; then
    stamp=$(date -u +%Y%m%dT%H%M%SZ)
    mv -f -- "$(rice_state_file)" "$RICE_STATE_DIR/install.env.uninstalled-$stamp" 2>/dev/null || true
    if [ "$PURGE" = 1 ]; then
        rm -rf -- "$RICE_STATE_DIR"
        ok "state and backups removed (--purge)"
    else
        ok "state archived; backups kept in $RICE_STATE_DIR/backups"
    fi
fi

log ""
ok "uninstall finished"
cat <<EOF

Notes
  * Your wallpapers, themes, fonts and applications were not touched.
  * If something still looks off, restore the XML backups taken at install
    time with: ./restore-backup.sh --latest
  * Log out and back in once so that every XFCE daemon picks up the restored
    configuration.

EOF
