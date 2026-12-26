#!/usr/bin/env bash
#
# Generic Monitor widget: outdoor temperature
#
# Reproduces the temperature widget of the reference screenshot: a thermometer
# glyph followed by a locale-formatted value, e.g.
#
#     <thermometer> 13,0°
#
# Where the value comes from
# --------------------------
# The screenshot only shows the value, not its source.  This script reads an
# optional location from
#
#     ~/.config/catxfce/weather.conf        (LAT=… / LON=…)
#
# and, when it is present, asks Open-Meteo (no API key, no account) for the
# current 2 m temperature.  The reply is cached for 15 minutes so a panel
# refresh never turns into a network storm.
#
# Privacy / safety rules:
#   * no location configured  -> no network request is made at all, the widget
#     shows the glyph and a placeholder instead of inventing a value,
#   * nothing but the coordinates is sent — no identifiers, no host data,
#   * a failed request keeps the previous cached value (or the placeholder) and
#     never blocks the panel,
#   * the value is formatted with the session locale, which is what produces
#     the decimal comma seen in the screenshot.
#
# Output: genmon markup (<txt>, <tool>), exit code always 0.

set -u

# Nerd Font glyph, emitted as a Unicode escape.  bash's printf only encodes
# non-ASCII code points when the locale is UTF-8, so the escape is evaluated
# under C.UTF-8 explicitly; everything else in this script keeps the session
# locale, which is what produces the decimal comma of the reference
# ("13,0°").
GLYPH=$(LC_ALL=C.UTF-8 printf '\U000f050f')          # nf-md-thermometer
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/catxfce/weather.conf"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/catxfce"
CACHE="$CACHE_DIR/weather.cache"
TTL=900                                # seconds a cached value stays valid

LAT=""
LON=""

# --- configuration ---------------------------------------------------------
if [ -r "$CONF" ]; then
    # Only plain KEY=value lines are honoured; the file is read, never sourced,
    # so a stray command cannot run from it.
    while IFS= read -r line; do
        case $line in ''|'#'*) continue ;; esac
        key=${line%%=*}
        value=${line#*=}
        key=$(printf '%s' "$key" | tr -d '[:space:]')
        # strip whitespace, double quotes and single quotes around the value
        value=$(printf '%s' "$value" | tr -d "[:space:]\"'")
        case $key in
            LAT|lat) LAT=$value ;;
            LON|lon) LON=$value ;;
        esac
    done <"$CONF"
fi

is_number() { # is_number <string>
    case ${1:-} in
        ''|*[!0-9.+-]*) return 1 ;;
        *) return 0 ;;
    esac
}

temperature=""
source_label=""

# --- cached value ----------------------------------------------------------
if [ -r "$CACHE" ]; then
    read -r cached_value cached_epoch <"$CACHE" || true
    now=$(date +%s)
    if [ -n "${cached_value:-}" ] && [ -n "${cached_epoch:-}" ] \
        && [ $((now - cached_epoch)) -lt "$TTL" ]; then
        temperature=$cached_value
        source_label="cached"
    fi
fi

# --- fetch -----------------------------------------------------------------
if [ -z "$temperature" ] && is_number "$LAT" && is_number "$LON" \
    && command -v curl >/dev/null 2>&1; then
    payload=$(curl -fsS --max-time 8 \
        "https://api.open-meteo.com/v1/forecast?latitude=${LAT}&longitude=${LON}&current=temperature_2m" \
        2>/dev/null) || payload=""
    if [ -n "$payload" ]; then
        temperature=$(printf '%s' "$payload" \
            | sed -n 's/.*"temperature_2m":\(-\{0,1\}[0-9][0-9.]*\).*/\1/p' \
            | head -n 1)
        if is_number "$temperature"; then
            mkdir -p -- "$CACHE_DIR" 2>/dev/null || true
            printf '%s %s\n' "$temperature" "$(date +%s)" >"$CACHE" 2>/dev/null || true
            source_label="Open-Meteo"
        else
            temperature=""
        fi
    fi
fi

# --- output ----------------------------------------------------------------
if [ -n "$temperature" ] && is_number "$temperature"; then
    value=$(printf '%.1f' "$temperature" 2>/dev/null) || value=$temperature
    printf '<txt>%s %s°</txt>\n' "$GLYPH" "$value"
    printf '<tool>%s °C · %s</tool>\n' "$value" "${source_label:-Open-Meteo}"
    exit 0
fi

printf '<txt>%s --°</txt>\n' "$GLYPH"
if is_number "$LAT" && is_number "$LON"; then
    printf '<tool>Temperature unavailable — check your network connection</tool>\n'
else
    printf '<tool>Set LAT= and LON= in %s to show the temperature</tool>\n' "$CONF"
fi
exit 0
