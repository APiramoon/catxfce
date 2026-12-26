#!/usr/bin/env bash
#
# Apply the Catppuccin Mocha GTK theme, the YAMIS icon theme and make sure
# xfwm4 compositing is enabled (the panel's alpha background and rounded
# corners need a compositor).
#
# This script does NOT install packages — install.sh does that (and prints
# manual instructions when a theme only exists in the AUR).  If a theme is
# missing here, the current setting is left untouched.
#
# Only three desktop-wide values are touched, all recorded for `uninstall.sh`:
#   xsettings /Net/ThemeName
#   xsettings /Net/IconThemeName
#   xfwm4      /general/use_compositing
#
# The global GTK font is deliberately left alone: the panel font is set from
# the rendered gtk.css, so the rest of the desktop keeps the user's font.
#
# Usage: scripts/apply-theme.sh [--dry-run] [--theme NAME] [--icons NAME]
#                               [--no-theme] [--no-icons] [--verbose]

set -Eeuo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
RICE_ROOT="$(cd -- "$SELF_DIR/.." && pwd -P)"
# shellcheck source=../lib/common.sh
. "$RICE_ROOT/lib/common.sh"

DRY_RUN=0
WANT_THEME="auto"
WANT_ICONS="auto"

while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        --verbose) export RICE_VERBOSE=1 ;;
        --theme) shift; WANT_THEME="${1:?--theme needs a value}" ;;
        --icons) shift; WANT_ICONS="${1:?--icons needs a value}" ;;
        --no-theme) WANT_THEME="none" ;;
        --no-icons) WANT_ICONS="none" ;;
        -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

[ -n "${RICE_STATE_DIR:-}" ] || RICE_STATE_DIR="$RICE_STATE_DIR_DEFAULT"
export RICE_STATE_DIR

theme_dirs() {
    printf '%s\n' \
        "$HOME/.themes" \
        "$HOME/.local/share/themes" \
        "/usr/local/share/themes" \
        "/usr/share/themes" | awk '!seen[$0]++'
}
icon_dirs() {
    printf '%s\n' \
        "$HOME/.icons" \
        "$HOME/.local/share/icons" \
        "/usr/local/share/icons" \
        "/usr/share/icons" | awk '!seen[$0]++'
}

list_themes() { local d; theme_dirs | while read -r d; do [ -d "$d" ] && ls -1 "$d" 2>/dev/null; done; }
list_icons()  { local d; icon_dirs  | while read -r d; do [ -d "$d" ] && ls -1 "$d" 2>/dev/null; done; }

# A theme directory only counts when it actually carries a GTK3 stylesheet -
# a directory whose name merely looks right proves nothing (and setting
# xsettings to a half-installed theme falls back to Adwaita at runtime).
theme_dir() {
    local d
    for d in $(theme_dirs); do
        if [ -d "$d/$1" ] && { [ -f "$d/$1/gtk-3.0/gtk.css" ] || [ -f "$d/$1/gtk-2.0/gtkrc" ]; }; then
            printf '%s\n' "$d/$1"
            return 0
        fi
    done
    return 1
}
theme_exists() { theme_dir "$1" >/dev/null 2>&1; }

# Same for icon themes: an icon theme is a directory with an index.theme.
icon_dir() {
    local d
    for d in $(icon_dirs); do
        if [ -d "$d/$1" ] && [ -f "$d/$1/index.theme" ]; then
            printf '%s\n' "$d/$1"
            return 0
        fi
    done
    return 1
}
icon_exists() { icon_dir "$1" >/dev/null 2>&1; }

# Candidate preference: the exact variant the reference runs
# (Catppuccin-Mocha-Standard-Mauve-Dark), then any Mocha variant.
detect_theme() {
    local candidate found
    # Both naming schemes are in the wild:
    #   * catppuccin/gtk v1.0.3 release zips and the AUR package
    #     `catppuccin-gtk-theme-mocha` install `catppuccin-mocha-<accent>-
    #     standard+default` (lowercase, '+', no "Dark" suffix) into
    #     /usr/share/themes;
    #   * the older builds (and the reference screenshot's fastfetch output)
    #     use `Catppuccin-Mocha-Standard-Mauve-Dark`.
    for candidate in \
        catppuccin-mocha-mauve-standard+default \
        catppuccin-mocha-blue-standard+default \
        Catppuccin-Mocha-Standard-Mauve-Dark \
        Catppuccin-Mocha-Mauve-Dark \
        Catppuccin-Mocha-Standard-Mauve \
        Catppuccin-Mocha-Dark \
        Catppuccin-Mocha-Standard-Dark \
        Catppuccin-Mocha
    do
        if theme_exists "$candidate"; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    found=$(list_themes | grep -i 'catppuccin' | grep -i 'mocha' | grep -i 'dark' | head -1 || true)
    if [ -z "$found" ]; then
        found=$(list_themes | grep -i 'catppuccin' | grep -i 'mocha' | head -1 || true)
    fi
    # only trust a name that resolves to a directory with a real stylesheet
    if [ -n "$found" ] && theme_exists "$found"; then
        printf '%s\n' "$found"
    fi
    return 0
}

detect_icons() {
    # YAMIS (Yet Another Monochrome Icon Set) installs as
    # `yet-another-monochrome-icon-set` (verified in the AUR PKGBUILD of
    # yamis-icon-theme-git); some repackagings use `YAMIS`.  xsettings needs
    # the *directory* name, so every candidate is checked against index.theme.
    local candidate found
    for candidate in yet-another-monochrome-icon-set YAMIS yamis \
                     YAMIS-icon-theme yamis-icon-theme; do
        if icon_exists "$candidate"; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    found=$(list_icons | grep -i 'yamis\|monochrome' | head -1 || true)
    if [ -n "$found" ] && icon_exists "$found"; then
        printf '%s\n' "$found"
    fi
    return 0
}

set_value() { # set_value <channel> <path> <type> <value> <label>
    local channel=$1 path=$2 type=$3 value=$4 label=$5
    if [ "$DRY_RUN" = 1 ]; then
        log "  [dry-run] $label: $channel $path = $value"
        return 0
    fi
    xfconf_record_previous "$channel" "$path" "$type"
    xfconf_set "$channel" "$path" "$type" "$value"
    ok "$label -> $value"
}

# ---------------------------------------------------------------------------
# Compositing (needed for the transparent, rounded panels)
# ---------------------------------------------------------------------------
step "Window manager"
if [ "$(xfconf_get "$RICE_CHANNEL_WM" /general/use_compositing 2>/dev/null || echo true)" != "true" ]; then
    set_value "$RICE_CHANNEL_WM" "/general/use_compositing" "bool" "true" "xfwm4 compositing"
else
    dim "  xfwm4 compositing already enabled"
fi

# ---------------------------------------------------------------------------
# GTK theme
# ---------------------------------------------------------------------------
step "GTK theme"
current_theme=$(xfconf_get "$RICE_CHANNEL_XSETTINGS" /Net/ThemeName 2>/dev/null || true)
if [ "$WANT_THEME" = "none" ]; then
    dim "  skipped (--no-theme)"
elif [ "$WANT_THEME" != "auto" ]; then
    if theme_exists "$WANT_THEME"; then
        set_value "$RICE_CHANNEL_XSETTINGS" "/Net/ThemeName" "string" "$WANT_THEME" "GTK theme"
    else
        warn "theme '$WANT_THEME' not found — leaving the current theme ($current_theme) alone"
    fi
else
    detected=$(detect_theme)
    if [ -n "$detected" ]; then
        dim "  theme directory: $(theme_dir "$detected")"
        if [ "$detected" = "$current_theme" ]; then
            dim "  already using $detected"
        else
            set_value "$RICE_CHANNEL_XSETTINGS" "/Net/ThemeName" "string" "$detected" "GTK theme"
        fi
    else
        warn "Catppuccin Mocha is not installed — keeping the current theme ($current_theme)"
        warn "install it from the AUR: yay -S catppuccin-gtk-theme-mocha   (or catppuccin-gtk-theme-git)"
    fi
fi

# ---------------------------------------------------------------------------
# Icon theme
# ---------------------------------------------------------------------------
step "Icon theme"
current_icons=$(xfconf_get "$RICE_CHANNEL_XSETTINGS" /Net/IconThemeName 2>/dev/null || true)
if [ "$WANT_ICONS" = "none" ]; then
    dim "  skipped (--no-icons)"
elif [ "$WANT_ICONS" != "auto" ]; then
    if icon_exists "$WANT_ICONS"; then
        set_value "$RICE_CHANNEL_XSETTINGS" "/Net/IconThemeName" "string" "$WANT_ICONS" "icon theme"
    else
        warn "icon theme '$WANT_ICONS' not found — leaving the current one ($current_icons) alone"
    fi
else
    detected=$(detect_icons)
    if [ -n "$detected" ]; then
        dim "  icon directory: $(icon_dir "$detected")"
        if [ "$detected" = "$current_icons" ]; then
            dim "  already using $detected"
        else
            set_value "$RICE_CHANNEL_XSETTINGS" "/Net/IconThemeName" "string" "$detected" "icon theme"
        fi
    else
        warn "YAMIS is not installed — keeping the current icon theme ($current_icons)"
        warn "install it from the AUR: yay -S yamis-icon-theme-git"
    fi
fi

# ---------------------------------------------------------------------------
# Font availability
# ---------------------------------------------------------------------------
step "Typography"
if have_cmd fc-list && grep -qi 'FiraCode Nerd Font' < <(fc-list 2>/dev/null); then
    ok "FiraCode Nerd Font available (used by the panel CSS)"
else
    warn "FiraCode Nerd Font not found — panel glyphs would render as boxes"
    warn "install it with: sudo pacman -S --needed ttf-firacode-nerd"
fi
dim "  global GTK font left untouched (panel font is set in gtk.css)"

if [ "$DRY_RUN" = 0 ]; then
    save_state "RICE_THEME_MANAGED=1"
fi
