#!/usr/bin/env bash
#
# Configure the Super-key navigation shortcuts and make sure five workspaces
# exist.
#
# * bindings live in config/shortcuts/super-keys.tsv
# * xfsettingsd handles /commands/custom/<accel> (launch commands)
# * xfwm4 handles /xfwm4/custom/<accel> (window/workspace actions)
# * existing bindings are never overwritten silently: a conflicting
#   accelerator is reported and skipped unless --force is given
# * the values that were there before this script ran are recorded in
#   <state>/xfconf-previous.tsv so uninstall.sh can restore them exactly
#
# Usage: scripts/apply-shortcuts.sh [--dry-run] [--force] [--verbose]

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$(cd -- "$SELF_DIR/.." && pwd -P)"
# shellcheck source=../lib/common.sh
. "$RICE_ROOT/lib/common.sh"

DRY_RUN=0
FORCE=0

while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        --force) FORCE=1 ;;
        --verbose) export RICE_VERBOSE=1 ;;
        -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

[ -n "${RICE_STATE_DIR:-}" ] || RICE_STATE_DIR="$RICE_STATE_DIR_DEFAULT"
export RICE_STATE_DIR
mkdir -p -- "$RICE_STATE_DIR"

SHORTCUTS_FILE="$RICE_ROOT/config/shortcuts/super-keys.tsv"
WORKSPACES_FILE="$RICE_ROOT/config/shortcuts/workspaces.conf"
# shellcheck source=../config/shortcuts/workspaces.conf
. "$WORKSPACES_FILE"

record_previous() { xfconf_record_previous "$1" "$2" "${3:-string}"; }

# ---------------------------------------------------------------------------
# Workspaces
# ---------------------------------------------------------------------------
step "Workspaces"
if [ "$DRY_RUN" = 1 ]; then
    log "  [dry-run] $RICE_CHANNEL_WM /general/workspace_count = $RICE_WORKSPACE_COUNT"
else
    record_previous "$RICE_CHANNEL_WM" "/general/workspace_count" int
    record_previous "$RICE_CHANNEL_WM" "/general/workspace_names" "string[]"
    xfconf_set "$RICE_CHANNEL_WM" "/general/workspace_count" "int" "$RICE_WORKSPACE_COUNT"
    names=""
    i=1
    for name in $RICE_WORKSPACE_NAMES; do
        names="${names:+$names|}$name"
        i=$((i + 1))
    done
    xfconf_set "$RICE_CHANNEL_WM" "/general/workspace_names" "string[]" "$names"
    ok "$RICE_WORKSPACE_COUNT workspaces configured"
fi

# ---------------------------------------------------------------------------
# Shortcuts
# ---------------------------------------------------------------------------
step "Super-key shortcuts"

applied=0
skipped=0
conflicts=()

check_conflict() { # check_conflict <channel> <path> <value>
    local channel=$1 path=$2 value=$3 existing
    if existing=$(xfconf_get "$channel" "$path"); then
        [ -n "$existing" ] || return 0
        [ "$existing" = "$value" ] && return 0   # idempotent re-run
        printf '%s' "$existing"
        return 1
    fi
    return 0
}

while IFS=$'\t' read -r accel provider action _; do
    [ -n "${accel:-}" ] || continue
    case $provider in
        command) channel="$RICE_CHANNEL_KEYS"; path="/commands/custom/$accel" ;;
        xfwm4)   channel="$RICE_CHANNEL_KEYS"; path="/xfwm4/custom/$accel" ;;
        *) die "unknown provider '$provider' for $accel" ;;
    esac
    # the matching path in the other namespace
    if [ "$provider" = "command" ]; then
        other="/xfwm4/custom/$accel"
    else
        other="/commands/custom/$accel"
    fi

    conflict=$(check_conflict "$channel" "$path" "$action") || true
    other_conflict=$(check_conflict "$channel" "$other" "$action") || true

    if [ -n "$conflict" ] || [ -n "$other_conflict" ]; then
        detail=""
        [ -n "$conflict" ] && detail="$(basename -- "$path") -> $conflict"
        [ -n "$other_conflict" ] && detail="${detail:+$detail; }$(basename -- "$other") -> $other_conflict"
        if [ "$FORCE" = 1 ]; then
            warn "$accel is already bound ($detail) — overriding (--force)"
        else
            warn "$accel is already bound ($detail) — keeping the existing binding"
            conflicts+=("$accel ($detail)")
            skipped=$((skipped + 1))
            continue
        fi
    fi

    if [ "$DRY_RUN" = 1 ]; then
        log "  [dry-run] $path = $action"
        applied=$((applied + 1))
        continue
    fi

    record_previous "$channel" "$path" string
    xfconf_set "$channel" "$path" "string" "$action"
    applied=$((applied + 1))
    if [ "${RICE_VERBOSE:-0}" = 1 ]; then
        dim "  $accel -> $action"
    fi
done < <(grep -vE '^[[:space:]]*(#|$)' "$SHORTCUTS_FILE")

ok "$applied shortcut(s) configured, $skipped skipped"
if [ ${#conflicts[@]} -gt 0 ] && [ "$DRY_RUN" = 0 ]; then
    warn "kept existing bindings for: ${conflicts[*]}"
    warn "re-run with --force to override them"
fi

if [ "$DRY_RUN" = 0 ]; then
    save_state "RICE_SHORTCUTS_APPLIED=$applied"
fi

# xfsettingsd watches the channel, but a nudge makes sure the grabs are
# re-registered immediately on X11.
if [ "$DRY_RUN" = 0 ] && have_cmd xfsettingsd; then
    if ! pgrep -u "$UID" -x xfsettingsd >/dev/null 2>&1; then
        (xfsettingsd --daemon >/dev/null 2>&1 &) || true
    fi
fi
