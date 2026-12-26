#!/usr/bin/env bash
#
# Render config/gtk/gtk.css.in into ~/.config/gtk-3.0/gtk.css with the REAL
# widget ids of this installation.
#
# xfce4-panel assigns widget ids at runtime ("pager-19", "systray-4", …);
# they differ between installations and change when plugins are re-added.
# Hard-coding them (as the upstream reference does) breaks the CSS sooner or
# later, so we substitute them at install time instead.
#
# Behaviour with an existing gtk.css:
#   * default: the rice block (between the two marker comments) is replaced
#     in place, everything above/below it is preserved,
#   * --replace: the file is overwritten with the rice block only,
#   * no marker present: the rice block is appended.
#
# Usage: scripts/render-css.sh [--dry-run] [--replace] [--output PATH]

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$(cd -- "$SELF_DIR/.." && pwd -P)"
# shellcheck source=../lib/common.sh
. "$RICE_ROOT/lib/common.sh"

DRY_RUN=0
REPLACE=0
OUTPUT=""

while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        --replace) REPLACE=1 ;;
        --verbose) export RICE_VERBOSE=1 ;;
        --output) shift; OUTPUT="${1:?--output needs a value}" ;;
        -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

[ -n "${RICE_STATE_DIR:-}" ] || RICE_STATE_DIR="$RICE_STATE_DIR_DEFAULT"
export RICE_STATE_DIR

load_state 2>/dev/null || true

target=${OUTPUT:-$RICE_GTK3_CSS}
template="$RICE_ROOT/config/gtk/gtk.css.in"
[ -f "$template" ] || die "missing template: $template"

# Fallback selector for plugins that are not part of this layout: an id that
# cannot exist, so the rule simply never matches.
never="xfce4-panel-rice-unused"

rendered=$(mktemp)
trap 'rm -f "$rendered"' EXIT

render_template "$template" "$rendered" \
    "ID_SYSTRAY=${PLUG_SYSTRAY:-$never}" \
    "ID_PAGER=${PLUG_PAGER:-$never}" \
    "ID_CLIPMAN=${PLUG_CLIPMAN:-$never}" \
    "ID_CLOCK=${PLUG_CLOCK:-$never}" \
    "ID_GENMON=${PLUG_GENMON:-$never}" \
    "ID_WHISKERMENU=${PLUG_WHISKERMENU:-$never}" \
    "ID_PULSEAUDIO=${PLUG_PULSEAUDIO:-$never}"

# Fail instead of shipping a stylesheet GTK would silently throw away.
css_validate "$rendered" ||
    die "refusing to install a stylesheet GTK would discard" \
        "(fix $template / the install state, then rerun)"

step "Rendering panel stylesheet"
dim "  pager=${PLUG_PAGER:-none} systray=${PLUG_SYSTRAY:-none} clipman=${PLUG_CLIPMAN:-none}"

if [ "$DRY_RUN" = 1 ]; then
    log "  [dry-run] would write $target"
    cat "$rendered"
    exit 0
fi

mkdir -p -- "$(dirname -- "$target")"

BEGIN_MARK='xfce4-panel-rice: managed-block:begin'
END_MARK='xfce4-panel-rice: managed-block:end'
merged=$(mktemp)
trap 'rm -f "$rendered" "$merged"' EXIT

if [ -f "$target" ] && [ "$REPLACE" = 0 ]; then
    # Remove a previous managed block (wherever it is), keep everything else.
    awk -v begin="$BEGIN_MARK" -v end="$END_MARK" '
        index($0, begin) { skip = 1; next }
        index($0, end)   { skip = 0; next }
        !skip { print }
    ' "$target" >"$merged"

    # Drop trailing blank lines left behind by the removed block, then add
    # exactly one separator line — this keeps repeated runs byte-identical.
    awk '
        { lines[NR] = $0 }
        END {
            last = NR
            while (last > 0 && lines[last] ~ /^[[:space:]]*$/) last--
            for (i = 1; i <= last; i++) print lines[i]
        }
    ' "$merged" >"$merged.trim"
    mv -f "$merged.trim" "$merged"
    if [ -s "$merged" ]; then
        printf '\n' >>"$merged"
    fi
    cat "$rendered" >>"$merged"
else
    cat "$rendered" >"$merged"
fi

install -m 0644 -- "$merged" "$target"
ok "stylesheet written to $target"
dim "  edit it freely — the colour lines are the only part the watcher rewrites"
