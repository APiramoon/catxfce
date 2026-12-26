#!/usr/bin/env bash
#
# xfce4-panel-rice — restore a configuration backup
#
# install.sh copies the XFCE XML channels, gtk.css and the plank
# configuration into ~/.local/state/xfce4-panel-rice/backups/<stamp>/.
# This script puts them back.
#
# xfconf XML files cannot simply be copied back while xfconfd is running, so
# the channels are re-applied through xfconf-query (scripts/xfconf-import.py).
# The panel is quit for that moment and started again afterwards.
#
# Usage:
#   ./restore-backup.sh --list            # show available backups
#   ./restore-backup.sh --latest          # restore the newest one
#   ./restore-backup.sh --dir <path>      # restore a specific backup
#   options: --dry-run  --yes  --no-restart  --only files|channels|dock

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$SELF_DIR"
# shellcheck source=lib/common.sh
. "$RICE_ROOT/lib/common.sh"

BACKUP_ROOT="${RICE_STATE_DIR:-$RICE_STATE_DIR_DEFAULT}/backups"
BACKUP_DIR=""
MODE=""
DRY_RUN=0
ASSUME_YES=0
NO_RESTART=0
ONLY="all"

while [ $# -gt 0 ]; do
    case $1 in
        --list) MODE="list" ;;
        --latest) MODE="restore" ;;
        --dir) shift; BACKUP_DIR=${1:-}; MODE="restore"; [ -n "$BACKUP_DIR" ] || die "--dir needs a path" ;;
        --dir=*) BACKUP_DIR=${1#*=}; MODE="restore" ;;
        --only) shift; ONLY=${1:-all} ;;
        --only=*) ONLY=${1#*=} ;;
        --dry-run) DRY_RUN=1 ;;
        -y|--yes) ASSUME_YES=1 ;;
        --no-restart) NO_RESTART=1 ;;
        --verbose) RICE_VERBOSE=1; export RICE_VERBOSE ;;
        -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

confirm() {
    [ "$ASSUME_YES" = 1 ] && return 0
    [ -t 0 ] || return 1
    local answer
    read -r -p "$1 [y/N] " answer
    case ${answer:-n} in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

list_backups() {
    local dir
    if [ ! -d "$BACKUP_ROOT" ]; then
        log "no backups found ($BACKUP_ROOT does not exist)"
        return 1
    fi
    log "backups in $BACKUP_ROOT:"
    for dir in "$BACKUP_ROOT"/*/; do
        [ -d "$dir" ] || continue
        dir=${dir%/}
        local stamp host os files
        stamp=$(basename -- "$dir")
        host=$(sed -n 's/^host=//p' "$dir/meta.env" 2>/dev/null || true)
        os=$(sed -n 's/^os=//p' "$dir/meta.env" 2>/dev/null || true)
        files=$(wc -l <"$dir/files.tsv" 2>/dev/null || echo 0)
        printf '  %-18s %5s file(s)  %s %s\n' "$stamp" "$files" "${os:-?}" "${host:+on $host}"
    done
    log ""
    log "restore with: ./restore-backup.sh --latest   (or --dir <stamp>)"
}

step "xfce4-panel-rice — restore backup"

if [ "$MODE" = "list" ] || { [ -z "$MODE" ] && [ -z "$BACKUP_DIR" ]; }; then
    if list_backups; then
        [ "$MODE" = "list" ] || log "nothing restored"
        exit 0
    fi
    exit 1
fi

if [ -z "$BACKUP_DIR" ]; then
    # --latest: the lexicographically last UTC timestamp directory
    BACKUP_DIR=$(find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1 || true)
    [ -n "$BACKUP_DIR" ] || die "no backup directory found in $BACKUP_ROOT"
fi

[ -d "$BACKUP_DIR" ] || die "backup directory not found: $BACKUP_DIR"

log "  backup: $BACKUP_DIR"
if [ -f "$BACKUP_DIR/meta.env" ]; then
    sed 's/^/  /' "$BACKUP_DIR/meta.env"
fi
if [ ! -f "$BACKUP_DIR/files.tsv" ]; then
    warn "this backup has no files.tsv — only channel XML files can be restored"
fi

if ! confirm "Restore this backup? Current configuration will be overwritten."; then
    log "aborted"
    exit 1
fi

# ---------------------------------------------------------------------------
# Files (gtk.css, plank configuration, …)
# ---------------------------------------------------------------------------
if [ "$ONLY" = "all" ] || [ "$ONLY" = "files" ]; then
    step "Restoring files"
    restored=0
    if [ -f "$BACKUP_DIR/files.tsv" ]; then
        while IFS=$'\t' read -r src relname; do
            [ -n "${src:-}" ] || continue
            case $src in
                "$RICE_XFCONF_DIR"/*) continue ;;  # handled through xfconf below
            esac
            if [ ! -e "$BACKUP_DIR/$relname" ]; then
                warn "missing backup payload: $relname"
                continue
            fi
            if [ "$DRY_RUN" = 1 ]; then
                log "  [dry-run] restore $src"
                continue
            fi
            # Stop plank before its directory is replaced, otherwise the running
            # dock writes its own settings back on exit.
            case $src in
                */plank|*/plank/) pkill -u "$UID" -x plank >/dev/null 2>&1 || true ;;
            esac
            mkdir -p -- "$(dirname -- "$src")"
            if [ -d "$BACKUP_DIR/$relname" ]; then
                rm -rf -- "$src"
                cp -a -- "$BACKUP_DIR/$relname" "$src"
            else
                cp -a -- "$BACKUP_DIR/$relname" "$src"
            fi
            ok "restored $src"
            restored=$((restored + 1))
        done <"$BACKUP_DIR/files.tsv"
    fi
    if [ "$restored" = 0 ] && [ "$DRY_RUN" = 0 ]; then
        dim "  nothing to restore"
    fi

    # gtk.css did not exist before the installation: remove the managed block
    # if it is still there.
    if [ -f "$RICE_GTK3_CSS" ] && grep -q 'xfce4-panel-rice: managed-block:begin' "$RICE_GTK3_CSS"; then
        if ! awk -F'\t' -v s="$RICE_GTK3_CSS" '$1 == s {found=1} END {exit !found}' \
                "$BACKUP_DIR/files.tsv" 2>/dev/null; then
            if [ "$DRY_RUN" = 1 ]; then
                log "  [dry-run] strip managed block from $RICE_GTK3_CSS (no backup existed)"
            else
                tmp=$(mktemp)
                awk '
                    /xfce4-panel-rice: managed-block:begin/ { skip = 1; next }
                    /xfce4-panel-rice: managed-block:end/   { skip = 0; next }
                    !skip { print }
                ' "$RICE_GTK3_CSS" >"$tmp"
                if [ -n "$(tr -d '[:space:]' <"$tmp")" ]; then
                    install -m 0644 -- "$tmp" "$RICE_GTK3_CSS"
                else
                    rm -f -- "$RICE_GTK3_CSS"
                fi
                rm -f -- "$tmp"
                ok "removed the rice stylesheet ($RICE_GTK3_CSS had no backup)"
            fi
        fi
    fi
fi

# ---------------------------------------------------------------------------
# xfconf channels
# ---------------------------------------------------------------------------
if [ "$ONLY" = "all" ] || [ "$ONLY" = "channels" ]; then
    step "Restoring xfconf channels"
    panel_xml="$BACKUP_DIR/xfce4-panel.xml"
    if [ -f "$panel_xml" ] && have_cmd xfce4-panel && [ "$DRY_RUN" = 0 ] && [ "$NO_RESTART" = 0 ]; then
        xfce4-panel --quit >/dev/null 2>&1 || true
        sleep 1
        ok "panel stopped for the import"
    fi

    imported=0
    for xml in "$BACKUP_DIR"/*.xml; do
        [ -f "$xml" ] || continue
        channel=""
        base=$(basename -- "$xml" .xml)
        case $base in
            xfce-perchannel-xml-*) channel=${base#xfce-perchannel-xml-} ;;
        esac
        args=("--file" "$xml" "--reset")
        [ -n "$channel" ] && args+=("--channel" "$channel")
        [ "$DRY_RUN" = 1 ] && args+=("--dry-run")
        if python3 "$RICE_ROOT/scripts/xfconf-import.py" "${args[@]}"; then
            imported=$((imported + 1))
        else
            warn "import failed for $(basename -- "$xml")"
        fi
    done
    if [ "$imported" = 0 ]; then
        warn "no channel XML files in this backup"
    fi

    if [ "$NO_RESTART" = 0 ] && [ "$DRY_RUN" = 0 ]; then
        step "Restarting the panel"
        restart_panel && ok "panel restarted"
    fi
fi

# ---------------------------------------------------------------------------
# Dock preferences
# ---------------------------------------------------------------------------
if [ "$ONLY" = "all" ] || [ "$ONLY" = "dock" ]; then
    step "Restoring dock preferences"
    if [ "$DRY_RUN" = 1 ]; then
        dock_restore_gsettings --dry-run || true
    elif dock_restore_gsettings; then
        ok "dock preferences restored"
    else
        dim "  no recorded dock preferences (dock was not managed)"
    fi
fi

log ""
if [ "$DRY_RUN" = 1 ]; then
    log "dry run finished — nothing was changed"
else
    ok "backup restored"
fi
cat <<'EOF'

Notes
  * Log out and back in once so that every XFCE daemon re-reads its channel
    (the window manager and the settings daemon keep values in memory).
  * The dock comes back through its autostart entry on the next login.
  * Wallpaper images and personal files are never part of the backup.

EOF
