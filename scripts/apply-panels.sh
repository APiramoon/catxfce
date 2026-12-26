#!/usr/bin/env bash
#
# Create / update the three floating top panels.
#
# Everything is written through xfconf-query (never by editing the XML files
# behind xfconfd's back — it would overwrite them on its next save).  The
# script is idempotent: panel ids and plugin ids are remembered in the install
# state, so running it again updates the existing layout instead of piling up
# new panels.
#
# Geometry is computed from the *actual* screen width with the formulas
# documented by the upstream reference:
#
#   center: x = W / 2
#   left  : x = ((W - Cw) / 2) - P - (Lw / 2)
#   right : x = ((W + Cw) / 2) + P + (Rw / 2)
#   y     : y = (h / 2) + P
#
# Usage: scripts/apply-panels.sh [--dry-run] [--keep-extra-panels]
#                                [--screen-width N] [--verbose]

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$(cd -- "$SELF_DIR/.." && pwd -P)"
# shellcheck source=../lib/common.sh
. "$RICE_ROOT/lib/common.sh"

DRY_RUN=0
KEEP_EXTRA=0

while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        --keep-extra-panels) KEEP_EXTRA=1 ;;
        --verbose) export RICE_VERBOSE=1 ;;
        --screen-width)
            shift
            RICE_SCREEN_WIDTH="${1:?--screen-width needs a value}"
            export RICE_SCREEN_WIDTH
            ;;
        -h|--help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

[ -n "${RICE_DATA_DIR:-}" ] || RICE_DATA_DIR="$RICE_DATA_DIR_DEFAULT"
[ -n "${RICE_STATE_DIR:-}" ] || RICE_STATE_DIR="$RICE_STATE_DIR_DEFAULT"
export RICE_DATA_DIR RICE_STATE_DIR
mkdir -p -- "$RICE_STATE_DIR"

# shellcheck source=../config/panel/layout.conf
. "$RICE_ROOT/config/panel/layout.conf"

CONF_DIR="$RICE_ROOT/config/panel"


apply() { # apply <channel> <path> <type> <value>
    if [ "$DRY_RUN" = 1 ]; then
        printf '  [dry-run] %s %s = %s (%s)\n' "$1" "$2" "$4" "$3"
        return 0
    fi
    xfconf_record_previous "$1" "$2" "$3"
    xfconf_set "$1" "$2" "$3" "$4"
    vlog "  $1 $2 = $4"
}

join_by() { local sep=$1; shift; local out="" item; for item in "$@"; do out="${out:+$out$sep}$item"; done; printf '%s' "$out"; }

# ---------------------------------------------------------------------------
# Geometry
# ---------------------------------------------------------------------------
W=$(detect_screen_width)
case $W in ''|*[!0-9]*) W=1920 ;; esac
if [ "$W" -lt 800 ]; then W=1920; fi

geometry=$(awk -v W="$W" -v ref="$RICE_REF_WIDTH" \
    -v refL="$RICE_LEN_LEFT" -v refC="$RICE_LEN_CENTER" -v refR="$RICE_LEN_RIGHT" \
    -v refGap="$RICE_PANEL_GAP" -v top="$RICE_PANEL_TOP" -v size="$RICE_PANEL_SIZE" '
BEGIN {
  scale = W / ref
  Lw = int(refL * scale + 0.5)
  Cw = int(refC * scale + 0.5)
  Rw = int(refR * scale + 0.5)
  P  = int(refGap * scale + 0.5); if (P < 6) P = 6
  if (Lw + Cw + Rw + 2 * P > W - 2 * P) {
    shrink = (W - 4 * P) / (Lw + Cw + Rw)
    Lw = int(Lw * shrink); Cw = int(Cw * shrink); Rw = int(Rw * shrink)
  }
  xc = int(W / 2 + 0.5)
  xl = int(xc - Cw / 2 - P - Lw / 2 + 0.5)
  xr = int(xc + Cw / 2 + P + Rw / 2 + 0.5)
  y  = int(size / 2 + top + 0.5)
  printf "%d %d %d %d %d %d %d %.6f %.6f %.6f %d\n", Lw, Cw, Rw, xl, xc, xr, y, \
      100.0 * Lw / W, 100.0 * Cw / W, 100.0 * Rw / W, P
}')
read -r LW CW RW X_LEFT X_CENTER X_RIGHT Y LEN_LEFT_PCT LEN_CENTER_PCT LEN_RIGHT_PCT P <<<"$geometry"

step "Panel geometry (screen width ${W}px)"
dim "  left   ${LW}px, centre x=${X_LEFT}"
dim "  center ${CW}px, centre x=${X_CENTER} (screen centre $((W / 2)))"
dim "  right  ${RW}px, centre x=${X_RIGHT}"
dim "  y=${Y}, height ${RICE_PANEL_SIZE}px, gaps ${P}px"

if [ $((X_LEFT - LW / 2)) -lt 0 ] || [ $((X_RIGHT + RW / 2)) -gt "$W" ]; then
    warn "computed panel positions fall outside the screen — check --screen-width"
fi

# ---------------------------------------------------------------------------
# Id allocation
# ---------------------------------------------------------------------------
list_panel_ids() {
    xfconf_paths "$RICE_CHANNEL_PANEL" |
        sed -n 's|^/panels/panel-\([0-9]\+\)\(/.*\)\{0,1\}$|\1|p' | sort -n -u
}
list_plugin_ids() {
    xfconf_paths "$RICE_CHANNEL_PANEL" |
        sed -n 's|^/plugins/plugin-\([0-9]\+\)\(/.*\)\{0,1\}$|\1|p' | sort -n -u
}
plugin_module() { xfconf_get "$RICE_CHANNEL_PANEL" "/plugins/plugin-$1" 2>/dev/null || true; }

max_id() {
    local max=0 v
    for v in "$@"; do
        case $v in ''|*[!0-9]*) continue ;; esac
        [ "$v" -gt "$max" ] && max=$v
    done
    printf '%s\n' "$max"
}

mapfile -t EXISTING_PANELS < <(list_panel_ids)
mapfile -t EXISTING_PLUGINS < <(list_plugin_ids)

# Remembered state of a previous run (may be empty).
OLD_PANEL_LEFT="" OLD_PANEL_CENTER="" OLD_PANEL_RIGHT="" OLD_PLUGIN_IDS=""
if load_state 2>/dev/null; then
    OLD_PANEL_LEFT=${PANEL_LEFT:-}
    OLD_PANEL_CENTER=${PANEL_CENTER:-}
    OLD_PANEL_RIGHT=${PANEL_RIGHT:-}
    OLD_PLUGIN_IDS=${RICE_PLUGIN_IDS:-}
fi

panel_exists() { # panel_exists <id>
    local pid
    for pid in "${EXISTING_PANELS[@]}"; do
        [ "$pid" = "$1" ] && return 0
    done
    return 1
}

PANEL_LEFT="" PANEL_CENTER="" PANEL_RIGHT=""
if [ -n "$OLD_PANEL_LEFT" ] && panel_exists "$OLD_PANEL_LEFT"; then PANEL_LEFT=$OLD_PANEL_LEFT; fi
if [ -n "$OLD_PANEL_CENTER" ] && panel_exists "$OLD_PANEL_CENTER"; then PANEL_CENTER=$OLD_PANEL_CENTER; fi
if [ -n "$OLD_PANEL_RIGHT" ] && panel_exists "$OLD_PANEL_RIGHT"; then PANEL_RIGHT=$OLD_PANEL_RIGHT; fi

next_panel_id=$(($(max_id "${EXISTING_PANELS[@]:-}") + 1))
for slot in LEFT CENTER RIGHT; do
    var="PANEL_$slot"
    if [ -z "${!var}" ]; then
        for pid in "${EXISTING_PANELS[@]}"; do
            [ -n "$pid" ] || continue
            case " $PANEL_LEFT $PANEL_CENTER $PANEL_RIGHT " in
                *" $pid "*) continue ;;
            esac
            printf -v "$var" '%s' "$pid"
            break
        done
    fi
    if [ -z "${!var}" ]; then
        printf -v "$var" '%s' "$next_panel_id"
        next_panel_id=$((next_panel_id + 1))
        vlog "creating panel-${!var}"
    fi
done

# Panels that are not part of the rice are detached from the /panels array
# (their properties stay in xfconf, so --restore / uninstall brings them back).
DISABLED_PANELS=""
for pid in "${EXISTING_PANELS[@]}"; do
    [ -n "$pid" ] || continue
    case " $PANEL_LEFT $PANEL_CENTER $PANEL_RIGHT " in
        *" $pid "*) continue ;;
    esac
    DISABLED_PANELS="${DISABLED_PANELS:+$DISABLED_PANELS }$pid"
done
if [ -n "$DISABLED_PANELS" ]; then
    if [ "$KEEP_EXTRA" = 1 ]; then
        # keep the list: it is appended to /panels below, otherwise the
        # option would silently detach the very panels it promises to keep
        warn "extra panel(s) ${DISABLED_PANELS} left active (--keep-extra-panels)"
    else
        warn "panel(s) ${DISABLED_PANELS} are not part of the rice and will be hidden"
        warn "their configuration is preserved; uninstall.sh restores them"
    fi
fi

# --- plugins ---------------------------------------------------------------
mapfile -t ITEM_ROWS < <(grep -vE '^[[:space:]]*(#|$)' "$CONF_DIR/items.conf")

declare -A MODULE_OF=()
while IFS=$'\t' read -r ptype pmodule; do
    case $ptype in ''|'#'*) continue ;; esac
    MODULE_OF["$ptype"]=$pmodule
done < <(grep -vE '^[[:space:]]*(#|$)' "$CONF_DIR/plugin-modules.tsv")

REUSE_IDS=()
if [ -n "$OLD_PLUGIN_IDS" ]; then
    IFS=',' read -r -a REUSE_IDS <<<"$OLD_PLUGIN_IDS"
fi

# Plugin ids that belong to a panel which is *not* part of the rice and stays
# active (--keep-extra-panels, multi-monitor setups): reusing one of those would
# repurpose a plugin the user still sees, so they are excluded from the reuse
# pool below.
plugin_ids_of_panel() { # plugin_ids_of_panel <panel-id>
    local raw item
    raw=$(xfconf_get "$RICE_CHANNEL_PANEL" "/panels/panel-$1/plugin-ids" 2>/dev/null || true)
    # an array read is "Value is an array with N items:", an empty line, items
    printf '%s\n' "$raw" | tail -n +3 | while read -r item; do
        case ${item:-} in ''|*[!0-9]*) continue ;; esac
        printf '%s\n' "$item"
    done
}

declare -A RESERVED_PLUGIN=()
for pid in "${EXISTING_PANELS[@]}"; do
    [ -n "$pid" ] || continue
    case " $PANEL_LEFT $PANEL_CENTER $PANEL_RIGHT " in
        *" $pid "*) continue ;;
    esac
    while read -r id; do
        if [ -n "$id" ]; then RESERVED_PLUGIN[$id]=1; fi
    done < <(plugin_ids_of_panel "$pid")
done

# Reuse pool for the case where no install state exists -- i.e. the usual
# "first run failed halfway, run it again" situation.  Without this, every
# retry would allocate fresh plugin ids and leave the previous ones orphaned.
# A plugin is reusable when its module matches, the id is not reserved and it is
# not claimed twice.
declare -A POOL_BY_MODULE=()
for pid in "${EXISTING_PLUGINS[@]}"; do
    [ -n "$pid" ] || continue
    [ -n "${RESERVED_PLUGIN[$pid]:-}" ] && continue
    module=$(plugin_module "$pid")
    [ -n "$module" ] || continue
    POOL_BY_MODULE[$module]="${POOL_BY_MODULE[$module]:-} $pid"
done

declare -A CLAIMED_PLUGIN=()

# pop_reusable <module> -> prints an unused plugin id of that module, or nothing
pop_reusable() {
    local module=$1 id
    local -a ids=()
    read -r -a ids <<<"${POOL_BY_MODULE[$module]:-}"
    for id in "${ids[@]}"; do
        if [ -n "${CLAIMED_PLUGIN[$id]:-}" ]; then continue; fi
        CLAIMED_PLUGIN[$id]=1
        printf '%s\n' "$id"
        return 0
    done || true
    return 1
}

PLUGIN_LIST=() ROW_PANEL=() ROW_TYPE=() ROW_PRESET=() ROW_MODULE=()
next_plugin_id=$(($(max_id "${EXISTING_PLUGINS[@]:-}") + 1))
row_index=0
for row in "${ITEM_ROWS[@]}"; do
    IFS=$'\t' read -r ppanel ptype ppreset <<<"$row"
    ppreset=${ppreset:--}
    module=${MODULE_OF[$ptype]:-}
    [ -n "$module" ] || die "no module mapping for plugin type '$ptype'"

    pid=""
    if [ ${#REUSE_IDS[@]} -gt 0 ] && [ -n "${REUSE_IDS[$row_index]:-}" ]; then
        candidate=${REUSE_IDS[$row_index]}
        # a plugin of a kept extra panel must never be adopted, not even when
        # an older install state still lists it for this row
        if [ -n "${RESERVED_PLUGIN[$candidate]:-}" ]; then
            candidate=""
        fi
        if [ -n "$candidate" ] && [ "$(plugin_module "$candidate")" = "$module" ]; then
            pid=$candidate
            CLAIMED_PLUGIN[$pid]=1
        fi
    fi
    if [ -z "$pid" ]; then
        # no (matching) id from the previous run: take an existing plugin of
        # the same module that no other panel needs, so a retry after a failed
        # installation does not duplicate what is already configured.
        if pid=$(pop_reusable "$module"); then
            vlog "reusing plugin-$pid for $module"
        else
            pid=""
            while [ -n "${CLAIMED_PLUGIN[$next_plugin_id]:-}" ] \
                || [ -n "${RESERVED_PLUGIN[$next_plugin_id]:-}" ]; do
                next_plugin_id=$((next_plugin_id + 1))
            done
            pid=$next_plugin_id
            CLAIMED_PLUGIN[$pid]=1
            next_plugin_id=$((next_plugin_id + 1))
        fi
    fi

    PLUGIN_LIST[row_index]=$pid
    ROW_PANEL[row_index]=$ppanel
    ROW_TYPE[row_index]=$ptype
    ROW_PRESET[row_index]=$ppreset
    ROW_MODULE[row_index]=$module
    row_index=$((row_index + 1))
done

# A plugin *type* may occur more than once as long as each occurrence has its
# own preset (the reference uses two genmon widgets: the CPU/RAM readout in the
# right pill and the temperature in the left pill).  VARIANT_ID keys those by
# "type/preset"; TYPE_ID keeps pointing at the first instance of a type so the
# existing CSS tokens and state keys stay valid.
declare -A TYPE_ID=()
declare -A VARIANT_ID=()
for i in "${!PLUGIN_LIST[@]}"; do
    t=${ROW_TYPE[$i]}
    [ "$t" = "separator" ] && continue
    preset=${ROW_PRESET[$i]:--}
    vkey=$t
    [ "$preset" != "-" ] && vkey="$t/$preset"
    if [ -n "${VARIANT_ID[$vkey]:-}" ]; then
        warn "plugin '$vkey' appears more than once in items.conf"
    fi
    VARIANT_ID[$vkey]=${PLUGIN_LIST[$i]}
    : "${TYPE_ID[$t]:=${PLUGIN_LIST[$i]}}"
done

step "Panel widgets"
for i in "${!PLUGIN_LIST[@]}"; do
    dim "  ${ROW_PANEL[$i]}/${ROW_TYPE[$i]} -> plugin-${PLUGIN_LIST[$i]}"
done

# ---------------------------------------------------------------------------
# Rendering helpers
# ---------------------------------------------------------------------------
render_line() { # render_line <text> KEY=VALUE...
    local text=$1; shift
    local pair key value
    for pair in "$@"; do
        key=${pair%%=*}
        value=${pair#*=}
        value=$(printf '%s' "$value" | sed -e 's/[\\&|]/\\&/g')
        text=$(printf '%s' "$text" | sed -e "s|@${key}@|${value}|g")
    done
    printf '%s' "$text"
}

apply_props() { # apply_props <channel> <base-path> <props-file> KEY=VALUE...
    local channel=$1 base=$2 file=$3; shift 3
    local line path type value rendered_path rendered_value
    while IFS= read -r line; do
        case $line in ''|'#'*) continue ;; esac
        IFS=$'\t' read -r path type value <<<"$line"
        [ -n "${path:-}" ] || continue
        rendered_path=$(render_line "$path" "$@")
        rendered_value=$(render_line "${value:-}" "$@")
        apply "$channel" "$base$rendered_path" "$type" "$rendered_value"
    done <"$file"
}

# ---------------------------------------------------------------------------
# Plugins
# ---------------------------------------------------------------------------
step "Applying panel plugins"
for i in "${!PLUGIN_LIST[@]}"; do
    pid=${PLUGIN_LIST[$i]}
    ptype=${ROW_TYPE[$i]}
    preset=${ROW_PRESET[$i]}
    module=${ROW_MODULE[$i]}

    apply "$RICE_CHANNEL_PANEL" "/plugins/plugin-$pid" string "$module"

    case $ptype in
        separator)
            case $preset in
                expand) sep_style=0; sep_expand=true ;;
                *)      sep_style=0; sep_expand=false ;;
            esac
            apply_props "$RICE_CHANNEL_PANEL" "/plugins/plugin-$pid" \
                "$CONF_DIR/props/separator.tsv" "SEP_STYLE=$sep_style" "SEP_EXPAND=$sep_expand"
            ;;
        genmon)
            genmon_props="$CONF_DIR/props/genmon-cpu-ram.tsv"
            if [ "$preset" != "-" ] && [ -f "$CONF_DIR/props/genmon-$preset.tsv" ]; then
                genmon_props="$CONF_DIR/props/genmon-$preset.tsv"
            fi
            apply_props "$RICE_CHANNEL_PANEL" "/plugins/plugin-$pid" \
                "$genmon_props" \
                "GENMON_CPU_CMD=$RICE_DATA_DIR/genmon/cpu-ram-mon.sh" \
                "GENMON_WEATHER_CMD=$RICE_DATA_DIR/genmon/weather-mon.sh"
            ;;
        clock)
            apply_props "$RICE_CHANNEL_PANEL" "/plugins/plugin-$pid" \
                "$CONF_DIR/props/clock.tsv" "ICON_CALENDAR=$(icon_calendar)"
            ;;
        whiskermenu)
            apply_props "$RICE_CHANNEL_PANEL" "/plugins/plugin-$pid" \
                "$CONF_DIR/props/whiskermenu.tsv" "ICON_MOON=$(icon_moon)"
            FAVS=()
            if fav=$(resolve_desktop_id org.xfce.TerminalEmulator.desktop xfce4-terminal.desktop \
                    alacritty.desktop kitty.desktop foot.desktop gnome-terminal.desktop 2>/dev/null); then
                FAVS+=("$fav")
            fi
            if fav=$(resolve_desktop_id thunar.desktop org.xfce.Thunar.desktop 2>/dev/null); then
                FAVS+=("$fav")
            fi
            if fav=$(default_web_browser_desktop_id 2>/dev/null); then
                if resolve_desktop_id "$fav" >/dev/null 2>&1; then
                    FAVS+=("$fav")
                fi
            fi
            if [ ${#FAVS[@]} -gt 0 ]; then
                apply "$RICE_CHANNEL_PANEL" "/plugins/plugin-$pid/favorites" "string[]" \
                    "$(join_by '|' "${FAVS[@]}")"
            fi
            ;;
        *)
            if [ -f "$CONF_DIR/props/$ptype.tsv" ]; then
                apply_props "$RICE_CHANNEL_PANEL" "/plugins/plugin-$pid" "$CONF_DIR/props/$ptype.tsv"
            fi
            ;;
    esac
done

# ---------------------------------------------------------------------------
# Panels
# ---------------------------------------------------------------------------
step "Applying panels"
for slot in LEFT CENTER RIGHT; do
    case $slot in
        LEFT)   pmid=$PANEL_LEFT;   x=$X_LEFT;   len=$LEN_LEFT_PCT ;;
        CENTER) pmid=$PANEL_CENTER; x=$X_CENTER; len=$LEN_CENTER_PCT ;;
        RIGHT)  pmid=$PANEL_RIGHT;  x=$X_RIGHT;  len=$LEN_RIGHT_PCT ;;
    esac
    slot_lc=$(printf '%s' "$slot" | tr '[:upper:]' '[:lower:]')

    ids=()
    for i in "${!PLUGIN_LIST[@]}"; do
        [ "${ROW_PANEL[$i]}" = "$slot_lc" ] || continue
        ids+=("${PLUGIN_LIST[$i]}")
    done
    [ ${#ids[@]} -gt 0 ] || die "panel '$slot' has no plugins configured"

    apply_props "$RICE_CHANNEL_PANEL" "/panels/panel-$pmid" "$CONF_DIR/panel.tsv" \
        "X=$x" "Y=$Y" "SIZE=$RICE_PANEL_SIZE" "LENGTH=$len" \
        "ICON_SIZE=$RICE_ICON_SIZE" "PLUGIN_IDS=$(join_by '|' "${ids[@]}")"
done

while IFS= read -r line; do
    case $line in ''|'#'*) continue ;; esac
    IFS=$'\t' read -r path type value <<<"$line"
    apply "$RICE_CHANNEL_PANEL" "$path" "$type" "$value"
done <"$CONF_DIR/panel-global.tsv"

# Activate the panels last: this is what makes xfce4-panel create the windows,
# which then read the properties written above.
ACTIVE_PANELS="$PANEL_LEFT|$PANEL_CENTER|$PANEL_RIGHT"
if [ "$KEEP_EXTRA" = 1 ] && [ -n "$DISABLED_PANELS" ]; then
    ACTIVE_PANELS="$ACTIVE_PANELS|$(printf '%s' "$DISABLED_PANELS" | tr ' ' '|')"
fi
apply "$RICE_CHANNEL_PANEL" "/panels" "int[]" "$ACTIVE_PANELS"

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
if [ "$DRY_RUN" = 0 ]; then
    save_state \
        "PANEL_LEFT=$PANEL_LEFT" \
        "PANEL_CENTER=$PANEL_CENTER" \
        "PANEL_RIGHT=$PANEL_RIGHT" \
        "RICE_PLUGIN_IDS=$(join_by ',' "${PLUGIN_LIST[@]}")" \
        "PLUG_WHISKERMENU=${TYPE_ID[whiskermenu]:-}" \
        "PLUG_PAGER=${TYPE_ID[pager]:-}" \
        "PLUG_CLOCK=${TYPE_ID[clock]:-}" \
        "PLUG_GENMON=${VARIANT_ID[genmon/cpu-ram]:-${TYPE_ID[genmon]:-}}" \
        "PLUG_GENMON_WEATHER=${VARIANT_ID[genmon/weather]:-}" \
        "PLUG_SYSTRAY=${TYPE_ID[systray]:-}" \
        "PLUG_CLIPMAN=${TYPE_ID[clipman]:-}" \
        "PLUG_PULSEAUDIO=${TYPE_ID[pulseaudio]:-}" \
        "RICE_DISABLED_PANELS=$DISABLED_PANELS" \
        "RICE_SCREEN_W=$W" \
        "RICE_GEO_LW=$LW" "RICE_GEO_CW=$CW" "RICE_GEO_RW=$RW" \
        "RICE_GEO_XL=$X_LEFT" "RICE_GEO_XC=$X_CENTER" "RICE_GEO_XR=$X_RIGHT" \
        "RICE_GEO_Y=$Y" "RICE_GEO_GAP=$P" \
        "RICE_GEOMETRY=left:${LW}px@${X_LEFT} center:${CW}px@${X_CENTER} right:${RW}px@${X_RIGHT} y:${Y}"
fi

ok "panel layout applied (left=panel-${PANEL_LEFT}, center=panel-${PANEL_CENTER}, right=panel-${PANEL_RIGHT})"
