#!/usr/bin/env bash
#
# Generic Monitor widget: CPU + RAM usage
# Port of genmon-scripts/cpu-ram-mon.sh from
# https://github.com/zFlowy/xfce4-panel-rice (MIT) to XFCE 4.20 / CachyOS.
#
# Output format matches the upstream widget:
#     <cpu glyph>  <arrow> ##% | <memory glyph>  <arrow> ##%
# A click opens the system monitor — only if one is actually installed, so
# the widget never shows a broken click action.
#
# Refresh interval: 5 s (configured in
# config/panel/props/genmon.tsv).  The script samples /proc/stat for 0.5 s,
# which keeps the CPU cost negligible.

set -u
export LC_ALL=C.UTF-8

# Nerd Font glyphs (indices from the upstream script):
#   U+F4BC  nf-oct-cpu       CPU
#   U+F0DA  nf-fa-*          arrow
#   U+EFC5  nf-cod-chip      memory
CPU_GLYPH=$(printf '\uf4bc')
ARROW_GLYPH=$(printf '\uf0da')
MEM_GLYPH=$(printf '\uefc5')

# --- CPU -------------------------------------------------------------------
if ! read -r _ u1 n1 s1 i1 w1 irq1 sirq1 st1 _ < /proc/stat 2>/dev/null; then
    printf '<txt>cpu: n/a</txt>\n<tool>cannot read /proc/stat</tool>\n'
    exit 0
fi
sleep 0.5
if ! read -r _ u2 n2 s2 i2 w2 irq2 sirq2 st2 _ < /proc/stat 2>/dev/null; then
    printf '<txt>cpu: n/a</txt>\n<tool>cannot read /proc/stat</tool>\n'
    exit 0
fi

cpu_pct=$(awk -v u1="$u1" -v n1="$n1" -v s1="$s1" -v i1="$i1" -v w1="$w1" \
    -v irq1="$irq1" -v sirq1="$sirq1" -v st1="$st1" \
    -v u2="$u2" -v n2="$n2" -v s2="$s2" -v i2="$i2" -v w2="$w2" \
    -v irq2="$irq2" -v sirq2="$sirq2" -v st2="$st2" '
BEGIN {
  idle  = (i2 + w2) - (i1 + w1)
  total = (u2 + n2 + s2 + i2 + w2 + irq2 + sirq2 + st2) \
        - (u1 + n1 + s1 + i1 + w1 + irq1 + sirq1 + st1)
  if (total <= 0) { print "0"; exit }
  printf "%3.0f", (1 - idle / total) * 100
}')

# --- RAM -------------------------------------------------------------------
mem_pct=$(awk '
/^MemTotal:/     { total = $2 }
/^MemAvailable:/ { available = $2 }
END {
  if (total <= 0) { print "0"; exit }
  printf "%3.0f", (total - available) / total * 100
}' /proc/meminfo 2>/dev/null)

printf '<txt>%s  %s %s%% | %s  %s %s%%</txt>\n' \
    "$CPU_GLYPH" "$ARROW_GLYPH" "${cpu_pct:-0}" \
    "$MEM_GLYPH" "$ARROW_GLYPH" "${mem_pct:-0}"

# --- click action (only when the target exists) ----------------------------
if command -v xfce4-taskmanager >/dev/null 2>&1; then
    printf '<txtclick>xfce4-taskmanager</txtclick>\n'
elif command -v lxtask >/dev/null 2>&1; then
    printf '<txtclick>lxtask</txtclick>\n'
fi

printf '<tool>CPU %s%% · RAM %s%%</tool>\n' "${cpu_pct:-0}" "${mem_pct:-0}"
