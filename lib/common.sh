#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034  # most of these are consumed by sourcing scripts
#
# Shared helpers for the xfce4-panel-rice installer, uninstaller and
# maintenance scripts.
#
# Everything in this file is user-scope only: it never touches system
# configuration, never runs as root and never talks to the network.
#
# Upstream design: https://github.com/zFlowy/xfce4-panel-rice (MIT)

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------

# Repository root (…/lib/..)
RICE_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"

RICE_XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
RICE_XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
RICE_XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

RICE_DATA_DIR_DEFAULT="$RICE_XDG_DATA_HOME/xfce4-panel-rice"
RICE_STATE_DIR_DEFAULT="$RICE_XDG_STATE_HOME/xfce4-panel-rice"
RICE_BIN_DIR_DEFAULT="$HOME/.local/bin"

# Colour-watcher state (kept at the upstream path on purpose so that people
# migrating from the original project keep their enabled/disabled toggle).
RICE_ACCENT_STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/wallpaper-accent"
RICE_ACCENT_STATE_FILE="$RICE_ACCENT_STATE_DIR/watcher.state"

RICE_GTK3_CSS="$RICE_XDG_CONFIG_HOME/gtk-3.0/gtk.css"
RICE_XFCONF_DIR="$RICE_XDG_CONFIG_HOME/xfce4/xfconf/xfce-perchannel-xml"
RICE_AUTOSTART_DIR="$RICE_XDG_CONFIG_HOME/autostart"

RICE_CHANNEL_PANEL="xfce4-panel"
RICE_CHANNEL_KEYS="xfce4-keyboard-shortcuts"
RICE_CHANNEL_WM="xfwm4"
RICE_CHANNEL_XSETTINGS="xsettings"
RICE_CHANNEL_DESKTOP="xfce4-desktop"

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    _C_RESET=$'\033[0m'; _C_BOLD=$'\033[1m'; _C_DIM=$'\033[2m'
    _C_RED=$'\033[31m'; _C_GREEN=$'\033[32m'; _C_YELLOW=$'\033[33m'
    _C_BLUE=$'\033[34m'; _C_MAGENTA=$'\033[35m'
else
    _C_RESET=''; _C_BOLD=''; _C_DIM=''
    _C_RED=''; _C_GREEN=''; _C_YELLOW=''; _C_BLUE=''; _C_MAGENTA=''
fi

log()   { printf '%s\n' "$*"; }
info()  { printf '%s::%s %s\n' "$_C_BLUE$_C_BOLD" "$_C_RESET" "$*"; }
ok()    { printf '%s ok %s %s\n' "$_C_GREEN$_C_BOLD" "$_C_RESET" "$*"; }
warn()  { printf '%swarn%s %s\n' "$_C_YELLOW$_C_BOLD" "$_C_RESET" "$*" >&2; }
err()   { printf '%sfail%s %s\n' "$_C_RED$_C_BOLD" "$_C_RESET" "$*" >&2; }
step()  { printf '\n%s==>%s %s%s%s\n' "$_C_MAGENTA$_C_BOLD" "$_C_RESET" "$_C_BOLD" "$*" "$_C_RESET"; }
dim()   { printf '%s%s%s\n' "$_C_DIM" "$*" "$_C_RESET"; }
# Verbose-only output; RICE_VERBOSE=1 (or --verbose) enables it.
vlog()  { if [ "${RICE_VERBOSE:-0}" = 1 ]; then dim "$*"; fi; }

die() { err "$*"; exit 1; }

# A stylesheet that GTK cannot parse is discarded *as a whole* and without a
# visible error: that is how a bare "#6" selector once left the panel fully
# transparent.  Refuse to install a file we can already tell is broken.
css_validate() { # css_validate <file>
    local file=$1 bad open close
    if [ ! -f "$file" ]; then
        err "css_validate: no such file: $file"
        return 1
    fi
    bad=$(grep -n '@ID_[A-Z_]*@' "$file" || true)
    if [ -n "$bad" ]; then
        err "unresolved widget-id marker in $file:" >&2
        printf '%s\n' "$bad" >&2
        return 1
    fi
    # xfce4-panel names plugin widgets "<module>-<id>" (panel-plugin.c:
    # g_strdup_printf ("%s-%d", name, id)); a bare "#6" is not a valid CSS id.
    # Only rule headers are inspected, so hex colours (#090e15) never trip it.
    # grep -n prefixes "N:", so ':' is part of the allowed prefix as well
    bad=$(grep -nE '\{' "$file" | grep -E '(^|[[:space:],>+~:])#[0-9]+([[:space:]{,.:]|$)' || true)
    if [ -n "$bad" ]; then
        err "invalid CSS selector in $file (an id cannot start with a digit):" >&2
        printf '%s\n' "$bad" >&2
        err "panel plugin widgets are named #<module>-<id>, e.g. #pager-6" >&2
        return 1
    fi
    open=$(tr -cd '{' <"$file" | wc -c)
    close=$(tr -cd '}' <"$file" | wc -c)
    if [ "$open" != "$close" ]; then
        err "unbalanced braces in $file (${open} '{', ${close} '}')" >&2
        return 1
    fi
    return 0
}

# ---------------------------------------------------------------------------
# Small utilities
# ---------------------------------------------------------------------------

have_cmd() { command -v "$1" >/dev/null 2>&1; }

# require_cmd <cmd> <hint>
require_cmd() {
    have_cmd "$1" || die "missing required command '$1'${2:+ — $2}"
}

# True when we run inside an interactive graphical X11 session.
have_x11_session() {
    [ -n "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ] &&
        have_cmd xfconf-query
}

abspath() {
    # Portable "realpath -m": does not require the file to exist.
    local p=$1
    case $p in
        /*) printf '%s\n' "$p" ;;
        *)  printf '%s/%s\n' "$PWD" "$p" ;;
    esac
}

# Nerd Font glyphs used by the reference design.
#   ICON_MOON       nf-md-weather_night   (U+F0904) — upstream action button title
#   ICON_CALENDAR   nf-fa-calendar        (U+F073)  — clock prefix
#   ICON_CPU        nf-oct-cpu            (U+F4BC)  — upstream cpu-ram-mon.sh
#   ICON_ARROW      nf-fa-arrow_...       (U+F0DA)  — upstream cpu-ram-mon.sh
#   ICON_MEMORY     nf-cod-chip           (U+EFC5)  — upstream cpu-ram-mon.sh
# Expressed as printf escapes so the repository stays ASCII-safe for the
# shells/editors that mangle raw glyphs.  bash only encodes non-ASCII code
# points when the locale is UTF-8, so each escape is evaluated under C.UTF-8 —
# without this the panel would show the literal text "\U000f0904" when the
# installer is started from a non-UTF-8 environment (e.g. LANG=C in cron or a
# minimal tty).
icon_glyph()    { LC_ALL=C.UTF-8 printf '%b' "$1"; }
icon_moon()     { icon_glyph '\U000f0904'; }
icon_calendar() { icon_glyph '\uf073'; }
icon_cpu()      { icon_glyph '\uf4bc'; }
icon_arrow()    { icon_glyph '\uf0da'; }
icon_memory()   { icon_glyph '\uefc5'; }

# Expand @TOKEN@ placeholders in a template file.
#   render_template <src> <dst> TOKEN=value [TOKEN=value ...]
render_template() {
    local src=$1 dst=$2; shift 2
    [ -r "$src" ] || die "template not found: $src"
    local content pair key value
    content=$(cat -- "$src") || die "cannot read $src"
    for pair in "$@"; do
        key=${pair%%=*}
        value=${pair#*=}
        # escape sed replacement metacharacters
        value=$(printf '%s' "$value" | sed -e 's/[\\&|]/\\&/g')
        content=$(printf '%s' "$content" | sed -e "s|@${key}@|${value}|g")
    done
    mkdir -p -- "$(dirname -- "$dst")"
    printf '%s\n' "$content" >"$dst"
}

# ---------------------------------------------------------------------------
# xfconf helpers
# ---------------------------------------------------------------------------

xfconf_has() { # xfconf_has <channel> <path>
    xfconf-query -c "$1" -p "$2" >/dev/null 2>&1
}

xfconf_get() { # xfconf_get <channel> <path>
    xfconf-query -c "$1" -p "$2" 2>/dev/null
}

# List property paths of a channel (sorted, without values).
xfconf_paths() { # xfconf_paths <channel>
    xfconf-query -c "$1" -l 2>/dev/null | LC_ALL=C sort -u
}

# Set a property, creating it when needed.  Arrays are passed as
# "int[]" / "string[]" with the items separated by '|'.
#
# Array handling, precisely -- this is what used to break installations:
#   * xfconf-query has **no `-f` option**.  Forcing an array is `-a`
#     (--force-array).  This helper used to emit `-f`, so every array write
#     (`/panels`, `/panels/panel-N/plugin-ids`, the Whisker Menu `favorites`
#     and `xfwm4/general/workspace_names`) failed on a real system with
#     "Unknown option -f"; only the mocked CLI in tests/ accepted it.
#   * `-a` is also what keeps a **one-element array** an array instead of
#     letting xfconf collapse it into a scalar.
#   * xfconf-query determines the type **per value**, so every `-s` needs its
#     own `-t`.  One `-t` for several values fails on the real CLI with
#     "There are 3 new values, but only 1 types could be determined.":
#         xfconf-query -c CH -p PATH -a \
#             -t string -s one -t string -s two -n
#   * an **empty array cannot be expressed** on the command line (there is no
#     value that could carry the type).  Writing one is refused loudly;
#     restoring/uninstalling an empty array resets the property instead
#     (see xfconf-restore.py and xfconf_record_previous).
#
# A failed write is fatal on purpose: a half-applied panel configuration is
# worse than a stopped installer, and install.sh must not report success
# afterwards.  The message names the property, quotes xfconf's own error text
# and shows the command that was run.
xfconf_set() { # xfconf_set <channel> <path> <type> <value>
    local channel=$1 path=$2 type=$3 value=$4
    local -a args=(-c "$channel" -p "$path") retry=()
    local -a items=() clean=()
    local base item out

    case $type in
        *'[]')
            base=${type%'[]'}
            IFS='|' read -r -a items <<<"$value"
            for item in "${items[@]}"; do
                [ -n "$item" ] && clean+=("$item")
            done
            if [ ${#clean[@]} -eq 0 ]; then
                die "refusing to write an empty array to ${channel}${path}" \
                    "(${type}: xfconf-query cannot create an array without a value;" \
                    "reset the property instead)"
            fi
            args+=(-a)
            for item in "${clean[@]}"; do
                # one -t per value: xfconf-query matches types to values by
                # position, a single -t cannot describe several values
                args+=(-t "$base" -s "$item")
            done
            ;;
        *)
            args+=(-t "$type" -s "$value")
            ;;
    esac

    args+=(-n)
    vlog "  xfconf-query ${args[*]}"
    if out=$(xfconf-query "${args[@]}" 2>&1); then
        return 0
    fi

    # Retry without --create: some xfconf versions reject -n on properties
    # that already exist with an array type.
    for item in "${args[@]}"; do
        [ "$item" = "-n" ] || retry+=("$item")
    done
    if out=$(xfconf-query "${retry[@]}" 2>&1); then
        return 0
    fi

    # Keep xfconf's own diagnosis: it says *why* the write failed.
    out=${out//$'\n'/ }
    [ -n "$out" ] || out="no output from xfconf-query"
    die "xfconf-query failed: ${channel}${path} (${type}): ${out}" \
        "[command: xfconf-query ${retry[*]}]"
}

xfconf_reset() { # xfconf_reset <channel> <path> [recursive]
    local args=(-c "$1" -p "$2" -r)
    if [ "${3:-}" = "recursive" ]; then args+=(-R); fi
    xfconf-query "${args[@]}" >/dev/null 2>&1 || true
}

# Restart the panel so that GTK CSS / layout changes are picked up.
restart_panel() {
    if have_cmd xfce4-panel; then
        xfce4-panel --restart >/dev/null 2>&1 || true
        sleep 0.6
        return 0
    fi
    return 1
}

# ---------------------------------------------------------------------------
# Screen geometry
# ---------------------------------------------------------------------------

# Print the width of the primary screen in pixels.
detect_screen_width() {
    local width=""

    if [ -n "${RICE_SCREEN_WIDTH:-}" ]; then
        printf '%s\n' "$RICE_SCREEN_WIDTH"
        return 0
    fi

    if have_cmd xdpyinfo; then
        width=$(xdpyinfo 2>/dev/null | awk '/dimensions:/ {print $2; exit}' | cut -dx -f1)
    fi
    if [ -z "$width" ] && have_cmd xrandr; then
        width=$(xrandr --current 2>/dev/null |
            awk '/ connected/ {found=1} found && /\*/ {print $1; exit}' | cut -dx -f1)
    fi
    if [ -z "$width" ] && [ -n "${DISPLAY:-}" ] && have_cmd xprop; then
        width=$(xprop -root 2>/dev/null | sed -n 's/^_NET_WORKAREA.*= \(.*\)/\1/p' |
            cut -d, -f1 | tr -d ' ')
    fi

    case $width in
        ''|*[!0-9]*) width=1920 ;;
    esac
    printf '%s\n' "$width"
}

# ---------------------------------------------------------------------------
# Desktop entry / application resolution
# ---------------------------------------------------------------------------

# Print the first existing .desktop id (without path) from a candidate list.
resolve_desktop_id() {
    local candidate dir
    local -a dirs=(
        "$RICE_XDG_DATA_HOME/applications"
        "$HOME/.local/share/applications"
        /usr/local/share/applications
        /usr/share/applications
    )
    for candidate in "$@"; do
        for dir in "${dirs[@]}"; do
            if [ -f "$dir/$candidate" ]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        done
    done
    return 1
}

# Default web browser desktop id, as configured by the user (xdg-mime).
default_web_browser_desktop_id() {
    local id=""
    if have_cmd xdg-mime; then
        id=$(xdg-mime query default x-scheme-handler/https 2>/dev/null || true)
        [ -n "$id" ] || id=$(xdg-mime query default x-scheme-handler/http 2>/dev/null || true)
    fi
    if [ -n "$id" ]; then
        printf '%s\n' "$id"
        return 0
    fi
    return 1
}

# ---------------------------------------------------------------------------
# Install state
# ---------------------------------------------------------------------------

rice_state_file() { printf '%s/install.env\n' "${RICE_STATE_DIR:-$RICE_STATE_DIR_DEFAULT}"; }
rice_is_installed() { [ -f "$(rice_state_file)" ]; }

# shellcheck disable=SC1090
load_state() {
    if rice_is_installed; then
        . "$(rice_state_file)"
        return 0
    fi
    return 1
}

save_state() { # save_state KEY=VALUE [KEY=VALUE ...]
    local file pair
    file=$(rice_state_file)
    mkdir -p -- "$(dirname -- "$file")"
    {
        printf '# xfce4-panel-rice install state — generated, do not edit by hand\n'
        printf '# shellcheck shell=bash\n'
        if [ -f "$file" ]; then
            # keep previous keys, replace the ones we are given
            while IFS= read -r line; do
                case $line in
                    ''|'#'*) continue ;;
                esac
                local key=${line%%=*}
                local replaced=0
                for pair in "$@"; do
                    [ "${pair%%=*}" = "$key" ] && replaced=1 && break
                done
                [ "$replaced" = 1 ] || printf '%s\n' "$line"
            done <"$file"
        fi
        for pair in "$@"; do
            printf '%s=%q\n' "${pair%%=*}" "${pair#*=}"
        done
    } >"$file.tmp"
    mv -f -- "$file.tmp" "$file"
}

# ---------------------------------------------------------------------------
# xfconf snapshots (granular undo of the properties we change)
# ---------------------------------------------------------------------------

RICE_XFCONF_SNAPSHOT_DEFAULT="$RICE_STATE_DIR_DEFAULT/xfconf-previous.tsv"

xfconf_snapshot_file() { printf '%s\n' "${RICE_XFCONF_SNAPSHOT:-$RICE_XFCONF_SNAPSHOT_DEFAULT}"; }

# Current value of a property, as a plain string (arrays joined with '|').
xfconf_get_flat() { # xfconf_get_flat <channel> <path> <type>
    local channel=$1 path=$2 type=$3 raw
    raw=$(xfconf_get "$channel" "$path") || return 1
    case $type in
        *'[]')
            printf '%s\n' "$raw" | tail -n +3 | paste -sd'|' -
            ;;
        *)
            printf '%s\n' "$raw"
            ;;
    esac
}

# Record the current value of a property once (the first snapshot wins), so
# that uninstall.sh can restore exactly what existed before the rice.
# Snapshot format: channel <TAB> path <TAB> type <TAB> state <TAB> value
xfconf_record_previous() { # xfconf_record_previous <channel> <path> [type]
    local channel=$1 path=$2 type=${3:-string} file content state value
    file=$(xfconf_snapshot_file)
    mkdir -p -- "$(dirname -- "$file")"
    [ -f "$file" ] || printf '# channel\tpath\ttype\tstate\tvalue\n' >"$file"
    if grep -qF "$(printf '%s\t%s\t' "$channel" "$path")" "$file" 2>/dev/null; then
        return 0
    fi
    if content=$(xfconf_get_flat "$channel" "$path" "$type"); then
        state="present"; value=$content
    else
        state="absent"; value=""
    fi
    value=${value//$'\t'/ }
    value=${value//$'\n'/ }
    printf '%s\t%s\t%s\t%s\t%s\n' "$channel" "$path" "$type" "$state" "$value" >>"$file"
}

# ---------------------------------------------------------------------------
# Dock (plank) helpers
# ---------------------------------------------------------------------------

RICE_PLANK_SCHEMA="net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/"

# Put back the plank preferences that setup-dock.sh recorded before changing
# them.  Keys that did not exist before are reset to their schema default.
dock_restore_gsettings() { # dock_restore_gsettings [--dry-run]
    local dry=0 prev key state value failures=0
    [ "${1:-}" = "--dry-run" ] && dry=1
    prev="${RICE_STATE_DIR:-$RICE_STATE_DIR_DEFAULT}/dock-previous.tsv"
    if [ ! -f "$prev" ]; then
        return 2
    fi
    if ! have_cmd gsettings; then
        return 3
    fi
    while IFS=$'\t' read -r key state value; do
        case ${key:-} in ''|'#'*) continue ;; esac
        if [ "$state" = "present" ]; then
            if [ "$dry" = 1 ]; then
                log "  [dry-run] gsettings set $RICE_PLANK_SCHEMA $key $value"
            elif ! gsettings set "$RICE_PLANK_SCHEMA" "$key" "$value" >/dev/null 2>&1; then
                warn "could not restore dock key '$key'"
                failures=$((failures + 1))
            fi
        else
            if [ "$dry" = 1 ]; then
                log "  [dry-run] gsettings reset $RICE_PLANK_SCHEMA $key"
            elif ! gsettings reset "$RICE_PLANK_SCHEMA" "$key" >/dev/null 2>&1; then
                failures=$((failures + 1))
            fi
        fi
    done <"$prev"
    return $((failures > 0))
}

# ---------------------------------------------------------------------------
# Backup helpers
# ---------------------------------------------------------------------------

new_backup_dir() {
    local base=${RICE_STATE_DIR:-$RICE_STATE_DIR_DEFAULT}
    local stamp dir
    stamp=$(date -u +%Y%m%dT%H%M%SZ)
    dir="$base/backups/$stamp"
    mkdir -p -- "$dir"
    printf '%s\n' "$dir"
}

# backup_file <backup-dir> <absolute-path> [tag]
backup_file() {
    local dir=$1 src=$2 tag=${3:-}
    local relname
    [ -e "$src" ] || return 0
    relname=${src#"$HOME"/}
    relname=${relname//\//__}
    if [ -n "$tag" ]; then relname="$tag.$relname"; fi
    cp -a -- "$src" "$dir/$relname"
    printf '%s\t%s\n' "$src" "$relname" >>"$dir/files.tsv"
}

# Restore a file recorded in files.tsv by its original path.
restore_file_from_backup() { # restore_file_from_backup <backup-dir> <original-path>
    local dir=$1 src=$2 relname
    [ -f "$dir/files.tsv" ] || return 1
    relname=$(awk -F'\t' -v s="$src" '$1 == s {print $2; exit}' "$dir/files.tsv")
    [ -n "$relname" ] || return 1
    [ -e "$dir/$relname" ] || return 1
    mkdir -p -- "$(dirname -- "$src")"
    cp -a -- "$dir/$relname" "$src"
}
