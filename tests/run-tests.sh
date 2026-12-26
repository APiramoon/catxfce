#!/usr/bin/env bash
#
# Self-contained test harness for xfce4-panel-rice.
#
# It runs the real installer, the real uninstaller and the real validator
# against *mock* xfconf-query / gsettings / xfce4-panel / plank binaries, in a
# throw-away HOME.  Nothing outside tests/tmp is touched and no real XFCE
# session is needed.
#
# Usage: tests/run-tests.sh [-v]
#        tests/run-tests.sh --keep     # keep the temporary HOME for inspection
#
# Exit code 0 = every check passed.

set -uo pipefail

TESTS_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd -- "$TESTS_DIR/.." && pwd -P)"
MOCK_BIN="$TESTS_DIR/mock-bin"
WORK_ROOT="$TESTS_DIR/tmp"

VERBOSE=0
KEEP=0
while [ $# -gt 0 ]; do
    case $1 in
        -v|--verbose) VERBOSE=1 ;;
        --keep) KEEP=1 ;;
        -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

PASS=0
FAIL=0
FAILED_NAMES=()

# An interpreter that can `import PIL` (the colour system needs Pillow).  The
# sandbox used for development keeps Pillow in a virtualenv, so look there too.
TEST_PYTHON=""
for candidate in "${TEST_PYTHON:-}" "$(command -v python3 || true)" /tmp/venv/bin/python; do
    if [ -n "$candidate" ] && "$candidate" -c 'import PIL' >/dev/null 2>&1; then
        TEST_PYTHON=$candidate
        break
    fi
done
if [ -n "$TEST_PYTHON" ] && ! "$TEST_PYTHON" -c 'import PIL' >/dev/null 2>&1; then
    TEST_PYTHON=""
fi
export TEST_PYTHON

ok()   { PASS=$((PASS + 1)); printf '  \033[32mPASS\033[0m %s\n' "$*"; }
bad()  { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$*"); printf '  \033[31mFAIL\033[0m %s\n' "$*"; }
group() { printf '\n\033[1m%s\033[0m\n' "$*"; }

check() { # check <description> <command...>
    local desc=$1; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

check_eq() { # check_eq <description> <expected> <actual>
    local desc=$1 want=$2 got=$3
    if [ "$want" = "$got" ]; then
        ok "$desc"
    else
        bad "$desc (expected '$want', got '$got')"
    fi
}

check_contains() { # check_contains <description> <file> <pattern>
    local desc=$1 file=$2 pattern=$3
    if [ -f "$file" ] && grep -qF -- "$pattern" "$file"; then
        ok "$desc"
    else
        bad "$desc (no '$pattern' in ${file#"$SANDBOX_HOME"/})"
    fi
}

check_absent() { # check_absent <description> <path>
    local desc=$1 path=$2
    if [ -e "$path" ]; then bad "$desc (still exists: ${path#"$SANDBOX_HOME"/})"; else ok "$desc"; fi
}

# ---------------------------------------------------------------------------
# Sandbox helpers
# ---------------------------------------------------------------------------

new_sandbox() { # new_sandbox <name>
    local name=$1
    SANDBOX_HOME="$WORK_ROOT/$name/home"
    MOCK_STATE="$WORK_ROOT/$name/mock"
    rm -rf -- "${WORK_ROOT:?}/$name"
    mkdir -p -- "$SANDBOX_HOME" "$MOCK_STATE"
    export HOME="$SANDBOX_HOME"
    export XDG_DATA_HOME="$HOME/.local/share"
    export XDG_STATE_HOME="$HOME/.local/state"
    export XDG_CONFIG_HOME="$HOME/.config"
    unset XDG_DATA_DIRS 2>/dev/null || true
    export MOCK_STATE_DIR="$MOCK_STATE"
    export MOCK_XFCONF_STORE="$MOCK_STATE/xfconf.json"
    export MOCK_GSETTINGS_STORE="$MOCK_STATE/gsettings.json"
    export DISPLAY=":0"
    export RICE_TEST_MODE=1
    export PATH="$MOCK_BIN:$PATH"
    export RICE_VERBOSE=${RICE_VERBOSE:-}
    unset WAYLAND_DISPLAY RICE_SCREEN_WIDTH 2>/dev/null || true
    if [ -n "${TEST_PYTHON:-}" ]; then
        # a python3 that can import PIL, so the colour tests can run
        mkdir -p -- "$MOCK_STATE/pybin"
        printf '#!/bin/sh\nexec "%s" "$@"\n' "$TEST_PYTHON" >"$MOCK_STATE/pybin/python3"
        chmod +x "$MOCK_STATE/pybin/python3"
        export PATH="$MOCK_STATE/pybin:$PATH"
    fi

    # applications the installer looks for
    mkdir -p -- "$HOME/.local/share/applications" \
              "$HOME/.local/share/xfce4/panel/plugins" \
              "$HOME/.config/gtk-3.0"
    local app
    for app in thunar.desktop org.xfce.TerminalEmulator.desktop firefox.desktop; do
        printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\n' "${app%.desktop}" \
            >"$HOME/.local/share/applications/$app"
    done
    local plugin
    # genmon/whiskermenu/clipman/pulseaudio come from extra packages; clock,
    # pager, separator and systray ship with xfce4-panel itself.
    for plugin in genmon.desktop whiskermenu.desktop xfce4-clipman-plugin.desktop \
                  pulseaudio.desktop clock.desktop pager.desktop separator.desktop systray.desktop; do
        printf '[Xfce Panel Plugin]\nName=%s\n' "${plugin%.desktop}" \
            >"$HOME/.local/share/xfce4/panel/plugins/$plugin"
    done
}

# Seed a "stock XFCE" configuration: one bottom panel with a single clock.
seed_stock_xfce() {
    local store=$MOCK_XFCONF_STORE
    python3 - "$store" <<'PY'
import json, sys
path, = sys.argv[1:]
data = {
    "xfce4-panel": {
        "/panels": {"type": "int", "items": ["1"]},
        "/panels/panel-1/position": {"type": "string", "value": "p=8;x=0;y=0"},
        "/panels/panel-1/size": {"type": "uint", "value": "30"},
        "/panels/panel-1/mode": {"type": "uint", "value": "0"},
        "/panels/panel-1/length": {"type": "double", "value": "100.000000"},
        "/panels/panel-1/length-adjust": {"type": "bool", "value": "true"},
        "/panels/panel-1/plugin-ids": {"type": "int", "items": ["7"]},
        "/plugins/plugin-7": {"type": "string", "value": "clock"},
        "/plugins/plugin-7/digital-format": {"type": "string", "value": "%H:%M"},
    },
    "xfce4-keyboard-shortcuts": {
        "/commands/custom/<Super>e": {"type": "string", "value": "exo-open --launch FileManager"},
    },
    "xsettings": {
        "/Net/ThemeName": {"type": "string", "value": "Adwaita"},
        "/Net/IconThemeName": {"type": "string", "value": "Adwaita"},
    },
}
with open(path, "w") as fh:
    json.dump(data, fh, indent=1, sort_keys=True)
PY
    printf '/* user stylesheet */\n.xfce4-panel { -XfcePanelWindow-border-radius: 6px; }\n' \
        >"$XDG_CONFIG_HOME/gtk-3.0/gtk.css"
}

store_get() { # store_get <channel> <path>    (prints items joined by | or the value)
    python3 - "$MOCK_XFCONF_STORE" "$1" "$2" <<'PY'
import json, sys
path, channel, prop = sys.argv[1:4]
try:
    data = json.load(open(path))
except (FileNotFoundError, json.JSONDecodeError):
    raise SystemExit(1)
entry = data.get(channel, {}).get(prop)
if entry is None:
    raise SystemExit(1)
if "items" in entry:
    print("|".join(entry["items"]))
else:
    print(entry["value"])
PY
}

store_set() { # store_set <channel> <path> <type> <value>
    python3 - "$MOCK_XFCONF_STORE" "$1" "$2" "$3" "$4" <<'PY'
import json, sys
store, channel, prop, kind, value = sys.argv[1:6]
try:
    data = json.load(open(store))
except (FileNotFoundError, json.JSONDecodeError):
    data = {}
data.setdefault(channel, {})[prop] = {"type": kind, "value": value}
json.dump(data, open(store, "w"), indent=1, sort_keys=True)
PY
}

store_len() { # store_len <channel> <path>
    python3 - "$MOCK_XFCONF_STORE" "$1" "$2" <<'PY'
import json, sys
path, channel, prop = sys.argv[1:4]
try:
    data = json.load(open(path))
except (FileNotFoundError, json.JSONDecodeError):
    print(0)
    raise SystemExit(0)
entry = data.get(channel, {}).get(prop)
if entry is None:
    print(0)
elif "items" in entry:
    print(len(entry["items"]))
else:
    print(1)
PY
}

run_step() { # run_step <label> <command...>
    local label=$1; shift
    local out rc
    out=$("$@" 2>&1)
    rc=$?
    if [ "$VERBOSE" = 1 ] || [ "$rc" -ne 0 ]; then
        printf '\n--- %s (exit %s) ---\n%s\n--- end ---\n' "$label" "$rc" "$out"
    fi
    return "$rc"
}

# ---------------------------------------------------------------------------
# Unit tests: the helper scripts on their own
# ---------------------------------------------------------------------------
unit_tests() {
    group "Unit: xfconf-import.py"
    new_sandbox unit-import
    local xml="$MOCK_STATE/channel.xml"
    cat >"$xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="panels" type="int" value="1">
    <property name="panel-1" type="empty">
      <property name="size" type="uint" value="40"/>
      <property name="position" type="string" value="p=0;x=960;y=30"/>
      <property name="plugin-ids" type="array">
        <value type="int" value="5"/>
        <value type="int" value="6"/>
      </property>
    </property>
  </property>
</channel>
XML
    check "import runs" python3 "$REPO_ROOT/scripts/xfconf-import.py" --file "$xml"
    check_eq "string property imported" "p=0;x=960;y=30" \
        "$(store_get xfce4-panel /panels/panel-1/position)"
    check_eq "uint property imported" "40" "$(store_get xfce4-panel /panels/panel-1/size)"
    check_eq "array property imported" "5|6" "$(store_get xfce4-panel /panels/panel-1/plugin-ids)"
    check "_reset clears stale keys" bash -c \
        "python3 '$REPO_ROOT/scripts/xfconf-import.py' --file '$xml' --reset >/dev/null &&
         ! xfconf-query -c xfce4-panel -p /panels/panel-9 >/dev/null 2>&1"

    group "Unit: xfconf-restore.py"
    new_sandbox unit-restore
    export MOCK_XFCONF_STORE="$MOCK_STATE/xfconf.json"
    xfconf-query -c xfce4-panel -p /panels/panel-1/size -t uint -s 30 -n
    local snap="$MOCK_STATE/snapshot.tsv"
    {
        printf '# channel\tpath\ttype\tstate\tvalue\n'
        printf 'xfce4-panel\t/panels/panel-1/size\tuint\tpresent\t30\n'
        printf 'xfce4-panel\t/panels/panel-1/position\tstring\tabsent\t\n'
        printf 'xfce4-keyboard-shortcuts\t/commands/custom/<Super>e\tstring\tpresent\texo-open --launch FileManager\n'
    } >"$snap"
    check "snapshot replay runs" python3 "$REPO_ROOT/scripts/xfconf-restore.py" --snapshot "$snap"
    check_eq "existing property restored" "30" "$(store_get xfce4-panel /panels/panel-1/size)"
    check "absent property stays absent" bash -c \
        "! xfconf-query -c xfce4-panel -p /panels/panel-1/position >/dev/null 2>&1"
    check_eq "shortcut restored" "exo-open --launch FileManager" \
        "$(store_get xfce4-keyboard-shortcuts '/commands/custom/<Super>e')"
    check "restore is idempotent" python3 "$REPO_ROOT/scripts/xfconf-restore.py" --snapshot "$snap"
    check "--dry-run changes nothing" bash -c \
        "before=\$(md5sum < '$MOCK_XFCONF_STORE'); python3 '$REPO_ROOT/scripts/xfconf-restore.py' \
         --snapshot '$snap' --dry-run >/dev/null; after=\$(md5sum < '$MOCK_XFCONF_STORE'); [ \"\$before\" = \"\$after\" ]"

    group "Unit: render-css.sh"
    new_sandbox unit-css
    local css="$XDG_CONFIG_HOME/gtk-3.0/gtk.css"
    printf '/* user stylesheet */\n.xfce4-panel { color: red; }\n' >"$css"
    check "first render" "$REPO_ROOT/scripts/render-css.sh"
    check "second render (idempotent)" "$REPO_ROOT/scripts/render-css.sh"
    check_eq "managed block appears exactly once" "1" \
        "$(grep -c 'xfce4-panel-rice: managed-block:begin' "$css")"
    check_contains "colour tokens rendered" "$css" "@define-color panel-accent-color"
    check_contains "user rule preserved" "$css" ".xfce4-panel { color: red; }"
    check "no unrendered tokens left" bash -c "! grep -q '@ID_[A-Z_]*@' '$css'"
    # xfce4-panel names plugin widgets "<module>-<id>"; a bare "#6" is not a
    # valid CSS identifier and makes GTK discard the whole stylesheet, which
    # left the panel transparent and the pager looking default on a real box.
    check_contains "pager selector carries the module name" "$css" "#pager-"
    check_contains "systray selector carries the module name" "$css" "#systray-"
    check_contains "clipman selector carries the module name" "$css" "#xfce4-clipman-plugin-"
    check "the rendered stylesheet passes css_validate" bash -c \
        ". '$REPO_ROOT/lib/common.sh'; css_validate '$css'"
    # an id selector outranks .xfce4-panel.background: `transparent` on the
    # panel window erases the pill fill (that was bug 12 on a real desktop)
    check "nothing makes the panel window transparent" bash -c \
        "! awk '/^#XfcePanelWindow/,/^\\}/' '$css' | grep -q 'transparent'"
    check_contains "the pill fill targets the panel window class" "$css" ".xfce4-panel.background,"
    check_contains "the pill fill also targets the window id" "$css" "#XfcePanelWindow {"
    check_contains "the pill fill uses the wallpaper token" "$css" \
        "alpha(@panel-bg-color, 0.8)"

    group "Unit: css_validate — GTK drops an unparsable stylesheet whole"
    local good="$MOCK_STATE/good.css" bad_css="$MOCK_STATE/bad.css"
    local unbal="$MOCK_STATE/unbal.css" marker="$MOCK_STATE/marker.css"
    printf '.xfce4-panel { color: red; }\n#pager-4 button { color: blue; }\n' >"$good"
    printf '#6 button { color: red; }\n' >"$bad_css"
    printf '#pager-4 button {\n' >"$unbal"
    printf '#pager-@ID_PAGER@ button {}\n' >"$marker"
    check "a valid stylesheet passes" bash -c \
        ". '$REPO_ROOT/lib/common.sh'; css_validate '$good'"
    check "a bare numeric id is rejected" bash -c \
        ". '$REPO_ROOT/lib/common.sh'; ! css_validate '$bad_css'"
    check "an unresolved marker is rejected" bash -c \
        ". '$REPO_ROOT/lib/common.sh'; ! css_validate '$marker'"
    check "unbalanced braces are rejected" bash -c \
        ". '$REPO_ROOT/lib/common.sh'; ! css_validate '$unbal'"

    group "Unit: Nerd Font glyphs"
    # A non-UTF-8 locale used to make printf emit the escape literally, which
    # put the text "\U000f0904" on the panel instead of a moon.  Assert the
    # bytes, not the intent.
    check_eq "moon glyph is real UTF-8 (U+F0904)" "f3b0a484" \
        "$(LC_ALL=C bash -c '. "$0/lib/common.sh"; icon_moon' "$REPO_ROOT" | od -An -tx1 | tr -d ' \n')"
    check_eq "calendar glyph is real UTF-8 (U+F073)" "ef81b3" \
        "$(LC_ALL=C bash -c '. "$0/lib/common.sh"; icon_calendar' "$REPO_ROOT" | od -An -tx1 | tr -d ' \n')"

    group "Unit: genmon script"
    new_sandbox unit-genmon
    local out
    out=$("$REPO_ROOT/genmon/cpu-ram-mon.sh" 2>&1)
    check_eq "genmon exits 0" "0" "$?"
    check "genmon emits markup" bash -c "printf '%s' \"\$0\" | grep -q '<txt>'" "$out"
    check "genmon shows CPU and RAM" bash -c "printf '%s' \"\$0\" | grep -qi 'ram'" "$out"

    group "Unit: weather genmon script"
    new_sandbox unit-weather
    local wout wconf
    wout=$("$REPO_ROOT/genmon/weather-mon.sh" 2>&1)
    check_eq "weather genmon exits 0" "0" "$?"
    check "weather genmon emits markup" bash -c "printf '%s' \"\$0\" | grep -q '<txt>'" "$wout"
    check "weather genmon shows a placeholder without a location" \
        bash -c "printf '%s' \"\$0\" | grep -q -- '--°'" "$wout"
    check "weather genmon asks for a location in its tooltip" \
        bash -c "printf '%s' \"\$0\" | grep -q 'weather.conf'" "$wout"
    wconf="$XDG_CONFIG_HOME/catxfce/weather.conf"
    mkdir -p -- "$(dirname -- "$wconf")"
    printf 'LAT=50.1109\nLON=8.6821\n' >"$wconf"
    wout=$("$REPO_ROOT/genmon/weather-mon.sh" 2>&1)
    check_eq "weather genmon still exits 0 when the request fails" "0" "$?"
    check "weather genmon falls back to the placeholder offline" \
        bash -c "printf '%s' \"\$0\" | grep -q -- '--°'" "$wout"
    check "weather genmon accepts a configured location" \
        bash -c "printf '%s' \"\$0\" | grep -q 'unavailable'" "$wout"

    group "Unit: wallpaper-colors.py"
    new_sandbox unit-colors
    local py=""
    if python3 -c 'import PIL' >/dev/null 2>&1; then
        py=python3
    elif [ -n "${TEST_PYTHON:-}" ] && "$TEST_PYTHON" -c 'import PIL' >/dev/null 2>&1; then
        py=$TEST_PYTHON
    fi
    if [ -z "$py" ]; then
        printf '  \033[33mSKIP\033[0m Pillow is not available in this sandbox\n'
    else
        local css="$XDG_CONFIG_HOME/gtk-3.0/gtk.css"

        # the colour system edits the stylesheet, so render it first (install
        # does the same; without it the script refuses with exit code 3)
        check "stylesheet rendered before the colour tests" "$REPO_ROOT/scripts/render-css.sh"

        # 1. no wallpaper configured: documented exit code 2, defaults written
        local rc=0
        "$py" "$REPO_ROOT/scripts/wallpaper-colors.py" --no-restart >/dev/null 2>&1 || rc=$?
        check_eq "missing wallpaper exits with the documented code" "2" "$rc"
        check_contains "missing wallpaper falls back to the Catppuccin defaults" \
            "$css" "#cba6f7"

        # 2. a real wallpaper: colours must come from the image
        local img="$MOCK_STATE/wall.png"
        "$py" - "$img" <<'PY'
import sys
from PIL import Image
img = Image.new("RGB", (128, 96), (24, 24, 37))       # dark background
for x in range(56):
    for y in range(40):
        img.putpixel((x, y), (166, 227, 161))          # strong green accent
img.save(sys.argv[1])
PY
        store_set xfce4-desktop \
            /backdrop/screen0/monitoreDP-1/workspace0/last-image string "$img"
        store_set xfce4-desktop \
            /backdrop/screen0/monitoreDP-1/workspace0/image-style int 5
        rc=0
        "$py" "$REPO_ROOT/scripts/wallpaper-colors.py" --no-restart >/dev/null 2>&1 || rc=$?
        check_eq "valid wallpaper exits 0" "0" "$rc"
        local accent
        accent=$(sed -n 's/.*@define-color panel-accent-color \(#[0-9a-fA-F]*\).*/\1/p' "$css" | head -1)
        if [ -n "$accent" ] && [ "$accent" != "#cba6f7" ]; then
            ok "accent colour derived from the wallpaper ($accent)"
        else
            bad "accent colour not derived from the wallpaper (got '${accent:-none}')"
        fi
        # unchanged colours must not trigger a panel restart (no flicker)
        local out
        out=$("$py" "$REPO_ROOT/scripts/wallpaper-colors.py" 2>&1 || true)
        if ! grep -q -- '--restart' "$MOCK_STATE/xfce4-panel.log" 2>/dev/null; then
            ok "unchanged colours do not restart the panel"
        else
            bad "unchanged colours restarted the panel"
        fi
        if grep -Eqi 'up to date|skipped' <<<"$out"; then
            ok "unchanged colours are reported, not re-applied"
        else
            bad "no report for unchanged colours (got: ${out%%$'\n'*})"
        fi

        # 3. a corrupt image: warning + defaults, never a crash
        printf 'not a png' >"$MOCK_STATE/broken.png"
        store_set xfce4-desktop \
            /backdrop/screen0/monitoreDP-1/workspace0/last-image string \
            "$MOCK_STATE/broken.png"
        rc=0
        "$py" "$REPO_ROOT/scripts/wallpaper-colors.py" --no-restart >/dev/null 2>&1 || rc=$?
        check_eq "corrupt wallpaper still exits cleanly" "0" "$rc"
        check_contains "corrupt wallpaper falls back to the defaults" "$css" "#cba6f7"

        # 4. the rendered stylesheet must not contain template tokens
        local rendered="$MOCK_STATE/rendered.css"
        check "css render with derived colours" "$REPO_ROOT/scripts/render-css.sh" --output "$rendered"
        check "no unrendered tokens" bash -c "! grep -q '@[A-Z_]*@' '$rendered'"
    fi
}

# ---------------------------------------------------------------------------
# Recovery: rerunning the installer after a partial failure
# ---------------------------------------------------------------------------
#
# The realistic aftermath of the "Unknown option -f" bug: several plugin
# blocks were written, the install state never got saved and the user simply
# runs ./install.sh again.  A retry must adopt what is already there instead of
# allocating a second set of plugin ids.

integration_recovery() {
    local state_dir

    group "Integration: retry after a partial installation"
    new_sandbox recovery
    state_dir="$XDG_STATE_HOME/xfce4-panel-rice"
    python3 - "$MOCK_XFCONF_STORE" <<'PY'
import json, sys
store = sys.argv[1]
data = {
    "xfce4-panel": {
        "/panels": {"type": "int", "items": ["1", "2"]},
        "/panels/panel-1/position": {"type": "string", "value": "p=8;x=0;y=0"},
        "/panels/panel-1/plugin-ids": {"type": "int", "items": ["4", "6"]},
        "/panels/panel-2/position": {"type": "string", "value": "p=8;x=0;y=20"},
        "/panels/panel-2/plugin-ids": {"type": "int", "items": ["9"]},
        "/plugins/plugin-4": {"type": "string", "value": "whiskermenu"},
        "/plugins/plugin-6": {"type": "string", "value": "clock"},
        "/plugins/plugin-9": {"type": "string", "value": "tasklist"},
    },
}
json.dump(data, open(store, "w"), indent=1, sort_keys=True)
PY
    run_step "retry install" "$REPO_ROOT/install.sh" --no-packages -y --screen-width 1920
    check_eq "the retry after a partial run exits cleanly" "0" "$?"
    check_contains "install state written by the retry" "$state_dir/install.env" "PLUG_CLOCK=6"
    check_contains "the existing whisker menu plugin was adopted" "$state_dir/install.env" \
        "PLUG_WHISKERMENU=4"
    check_eq "the hidden panel's plugin is untouched" "tasklist" \
        "$(store_get xfce4-panel /plugins/plugin-9)"
    check_eq "no module is configured twice" "1" \
        "$(python3 - "$MOCK_XFCONF_STORE" <<'PY'
import json, sys
from collections import Counter
data = json.load(open(sys.argv[1]))
modules = [v["value"] for k, v in data["xfce4-panel"].items()
           if k.startswith("/plugins/plugin-") and k.count("/") == 2]
dupes = [m for m, n in Counter(modules).items() if n > 1 and m != "separator"]
print(len(dupes))
PY
)"
    check_eq "the panels keep exactly three plugin-ids arrays" "3" \
        "$(python3 - "$MOCK_XFCONF_STORE" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
ids = [k for k in data["xfce4-panel"] if k.endswith("/plugin-ids")]
print(len(ids))
PY
)"

    group "Integration: a failed configuration step stops the installer"
    new_sandbox failure
    state_dir="$XDG_STATE_HOME/xfce4-panel-rice"
    local out rc=0
    out=$(MOCK_XFCONF_FAIL=/plugins/plugin- "$REPO_ROOT/install.sh" \
        --no-packages -y --screen-width 1920 2>&1) || rc=$?
    if [ "$rc" -ne 0 ]; then
        ok "the installer exits non-zero after a failed write (exit $rc)"
    else
        bad "the installer exited 0 although a configuration step failed"
    fi
    case $out in
        *"installation complete"*) bad "the installer claimed success after a failure" ;;
        *) ok "no success message after the failure" ;;
    esac
    case $out in
        *"/plugins/plugin-"*) ok "the failing property is named in the output" ;;
        *) bad "the failing property is not named" ;;
    esac
    case $out in
        *injected*) ok "xfconf's own error text is shown" ;;
        *) bad "xfconf's error text is missing" ;;
    esac
    case $out in
        *"installation stopped"*) ok "the recovery hint is printed" ;;
        *) bad "no recovery hint after a failure" ;;
    esac
    case $out in
        *"rerun ./install.sh"*) ok "the hint explains how to continue" ;;
        *) bad "the hint does not explain how to continue" ;;
    esac
    check "the pre-install backup exists despite the failure" \
        test -d "$state_dir/backups"

    rc=0
    out=$("$REPO_ROOT/install.sh" --no-packages -y --screen-width 1920 2>&1) || rc=$?
    check_eq "rerunning after the failure succeeds" "0" "$rc"
    case $out in
        *"installation complete"*) ok "the retry reports completion" ;;
        *) bad "the retry did not report completion" ;;
    esac

    group "Integration: a kept extra panel keeps its plugins"
    new_sandbox recovery-reserved
    state_dir="$XDG_STATE_HOME/xfce4-panel-rice"
    # four panels: the rice takes over 1-3, panel-4 is the user's own and stays
    # active through --keep-extra-panels, so its systray plugin must not be
    # repurposed for the rice.
    python3 - "$MOCK_XFCONF_STORE" <<'PY'
import json, sys
store = sys.argv[1]
data = {
    "xfce4-panel": {
        "/panels": {"type": "int", "items": ["1", "2", "3", "4"]},
        "/panels/panel-1/plugin-ids": {"type": "int", "items": ["4", "6"]},
        "/panels/panel-2/size": {"type": "uint", "value": "30"},
        "/panels/panel-3/size": {"type": "uint", "value": "30"},
        "/panels/panel-4/plugin-ids": {"type": "int", "items": ["9"]},
        "/plugins/plugin-4": {"type": "string", "value": "whiskermenu"},
        "/plugins/plugin-6": {"type": "string", "value": "clock"},
        "/plugins/plugin-9": {"type": "string", "value": "systray"},
    },
}
json.dump(data, open(store, "w"), indent=1, sort_keys=True)
PY
    run_step "install with --keep-extra-panels" "$REPO_ROOT/install.sh" \
        --no-packages -y --screen-width 1920 --keep-extra-panels
    check_eq "install with a kept extra panel exits cleanly" "0" "$?"
    check_eq "the extra panel's systray plugin was not repurposed" "systray" \
        "$(store_get xfce4-panel /plugins/plugin-9)"
    check "the rice uses a different systray plugin" bash -c \
        "! grep -q '^PLUG_SYSTRAY=9$' '$state_dir/install.env'"
    check "the extra panel is still active" bash -c \
        "xfconf-query -c xfce4-panel -p /panels | tail -n +3 | grep -qx 4"
}

# ---------------------------------------------------------------------------
# xfconf_set: scalar and array writes through the shared helper
# ---------------------------------------------------------------------------
#
# Regression cover for the "Unknown option -f" installation failure: the helper
# used to force arrays with `-f`, which xfconf-query does not have (it is `-a`,
# --force-array).  The mocked CLI now rejects `-f` like the real one, so this
# group fails loudly if the invalid flag ever comes back.

xfconf_helper_tests() {
    local log rc out

    group "Unit: xfconf_set — scalars"
    new_sandbox unit-xfconf-scalars
    log="$MOCK_STATE/xfconf-args.log"
    export MOCK_XFCONF_ARGS_LOG="$log"

    # helper runner: xfset <channel> <path> <type> <value>
    xfset() {
        bash -c '. "$1/lib/common.sh"; xfconf_set "$2" "$3" "$4" "$5"' \
            _ "$REPO_ROOT" "$1" "$2" "$3" "$4"
    }

    check "string property created" xfset xfce4-panel /rice/string string hello
    check_eq "string property readable" "hello" \
        "$(xfconf-query -c xfce4-panel -p /rice/string)"
    check "existing string property updated" xfset xfce4-panel /rice/string string "hello again"
    check_eq "updated string property readable" "hello again" \
        "$(xfconf-query -c xfce4-panel -p /rice/string)"

    check "integer property created" xfset xfce4-panel /rice/int int 42
    check_eq "integer property readable" "42" \
        "$(xfconf-query -c xfce4-panel -p /rice/int)"

    check "boolean property created" xfset xfce4-panel /rice/bool bool true
    check_eq "boolean property readable" "true" \
        "$(xfconf-query -c xfce4-panel -p /rice/bool)"

    group "Unit: xfconf_set — arrays"
    check "one-element string array created" xfset xfce4-panel /rice/one "string[]" solo
    check_eq "one-element array keeps its array type" "1" \
        "$(store_len xfce4-panel /rice/one)"
    check_eq "one-element array value" "solo" "$(store_get xfce4-panel /rice/one)"

    check "multi-element string array created" xfset xfce4-panel /rice/many "string[]" "a|b|c"
    check_eq "multi-element array item count" "3" \
        "$(store_len xfce4-panel /rice/many)"
    check_eq "multi-element array values" "a|b|c" "$(store_get xfce4-panel /rice/many)"

    check "existing array updated" xfset xfce4-panel /rice/many "string[]" "x|y"
    check_eq "updated array item count" "2" \
        "$(store_len xfce4-panel /rice/many)"
    check_eq "updated array values" "x|y" "$(store_get xfce4-panel /rice/many)"

    check "int array created" xfset xfce4-panel /rice/ints "int[]" "7|8"
    check_eq "int array values" "7|8" "$(store_get xfce4-panel /rice/ints)"
    check_eq "int array keeps the int type" "int" \
        "$(python3 - "$MOCK_XFCONF_STORE" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["xfce4-panel"]["/rice/ints"]["type"])
PY
)"

    group "Unit: xfconf_set — error handling"
    rc=0
    out=$(MOCK_XFCONF_FAIL=/rice/broken xfset xfce4-panel /rice/broken "string[]" "a|b" 2>&1) || rc=$?
    check_eq "a failing write propagates a non-zero status" "1" "$rc"
    case $out in
        */rice/broken*) ok "the error names the failing property" ;;
        *) bad "the error does not name the failing property (got: ${out:-nothing})" ;;
    esac
    case $out in
        *injected*) ok "xfconf's own error text is preserved" ;;
        *) bad "xfconf's error text was swallowed (got: ${out:-nothing})" ;;
    esac
    case $out in
        *xfconf-query*) ok "the failing command is printed for diagnosis" ;;
        *) bad "the failing command is not printed (got: ${out:-nothing})" ;;
    esac

    rc=0
    out=$(xfset xfce4-panel /rice/empty "string[]" "" 2>&1) || rc=$?
    check_eq "an empty array is refused instead of silently skipped" "1" "$rc"
    case $out in
        *empty*) ok "the empty-array refusal explains itself" ;;
        *) bad "no explanation for the refused empty array (got: ${out:-nothing})" ;;
    esac

    group "Unit: xfconf_set — generated arguments"
    if [ -f "$log" ]; then
        check "the array writes used -a (--force-array)" awk -F'\t' \
            '{for (i = 1; i <= NF; i++) if ($i == "-a") found = 1} END {exit !found}' "$log"
        check "no invocation ever passed -f" bash -c \
            "! awk -F'\t' '{for (i = 1; i <= NF; i++) if (\$i == \"-f\") bad = 1} END {exit bad ? 0 : 1}' '$log'"
        # xfconf-query matches types to values by position: one -t per -s.
        # A single -t for several values fails on the real CLI (and in the mock).
        type_value_pairs() { # type_value_pairs <path-regex> <log>
            awk -F'\t' -v pat="$1" '$0 ~ pat {
                out = "";
                for (i = 1; i <= NF; i++) {
                    if ($i == "-t") out = out " t:" $(i + 1);
                    else if ($i == "-s") out = out " s:" $(i + 1)
                }
                print out
            }' "$2" | tail -n 1
        }
        check_eq "every string-array value carries its own type" \
            " t:string s:x t:string s:y" \
            "$(type_value_pairs '/rice/many' "$log")"
        check_eq "every int-array value carries its own type" \
            " t:int s:7 t:int s:8" \
            "$(type_value_pairs '/rice/ints' "$log")"
        unset -f type_value_pairs
    else
        bad "no xfconf-query invocation log was written"
    fi

    check "the mocked CLI rejects the invalid -f option" bash -c \
        "! xfconf-query -c xfce4-panel -p /rice/nope -t string -s v -f 2>/dev/null"

    # the failure reported from the real desktop: one -t, three values
    rc=0
    out=$(xfconf-query -c xfce4-panel -p /rice/typelist -a -t string \
        -s a -s b -s c 2>&1) || rc=$?
    check_eq "a single type for three values is rejected" "1" "$rc"
    case $out in
        *"There are 3 new values, but only 1 types could be determined"*)
            ok "the mocked CLI fails like the real one when types and values differ" ;;
        *) bad "the mocked CLI accepted a type list that cannot match its values (got: ${out:-nothing})" ;;
    esac
    check "the same array is accepted with one type per value" \
        xfconf-query -c xfce4-panel -p /rice/typelist -a -t string -s a -t string -s b -t string -s c -n
    check_eq "that array holds three items" "3" "$(store_len xfce4-panel /rice/typelist)"

    # the reported command, end to end: Whisker Menu favourites with three
    # entries.  The argv must carry -a once and -t before every value.
    check "three-favourite array written through the helper" xfset xfce4-panel \
        /rice/three "string[]" "xfce4-terminal.desktop|thunar.desktop|firefox.desktop"
    check_eq "the argv for a three-item array matches the documented form" \
        "-c xfce4-panel -p /rice/three -a -t string -s xfce4-terminal.desktop -t string -s thunar.desktop -t string -s firefox.desktop -n" \
        "$(awk -F'\t' '/\/rice\/three/{out = ""; for (i = 1; i <= NF; i++) {out = out (out == "" ? "" : " ") $i} print out}' \
                "$log" | tail -n 1)"
    check_eq "the three-favourite array holds three items" "3" \
        "$(store_len xfce4-panel /rice/three)"
    check "no -f in the xfconf calls of lib/common.sh" bash -c \
        "! grep -vE '^[[:space:]]*#' '$REPO_ROOT/lib/common.sh' | grep 'xfconf-query' \
           | grep -qE '(-f[[:space:]\"]|\\(-f\\))'"
    check "no -f in the python helpers" bash -c \
        "! grep -q '\"-f\"' '$REPO_ROOT/scripts/xfconf-import.py' '$REPO_ROOT/scripts/xfconf-restore.py'"

    group "Unit: xfconf-import.py — array import"
    new_sandbox unit-xfconf-import-array
    export MOCK_XFCONF_ARGS_LOG="$MOCK_STATE/xfconf-args.log"
    local xml="$MOCK_STATE/array.xml"
    cat >"$xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="rice" type="empty">
    <property name="favourites" type="array">
      <value type="string" value="thunar.desktop"/>
      <value type="string" value="firefox.desktop"/>
    </property>
  </property>
</channel>
XML
    check "array XML imports" python3 "$REPO_ROOT/scripts/xfconf-import.py" --file "$xml"
    check_eq "imported array item count" "2" \
        "$(store_len xfce4-panel /rice/favourites)"
    check_eq "imported array values" "thunar.desktop|firefox.desktop" \
        "$(store_get xfce4-panel /rice/favourites)"
    check "the import used -a" bash -c \
        "awk -F'\t' '/\\/rice\\/favourites/{for (i = 1; i <= NF; i++) if (\$i == \"-a\") found = 1} END {exit !found}' \
         '$MOCK_STATE/xfconf-args.log'"

    check_eq "the import repeats the type for every value" \
        " t:string s:thunar.desktop t:string s:firefox.desktop" \
        "$(awk -F'\t' '/\/rice\/favourites/{out = ""; for (i = 1; i <= NF; i++) {
                    if ($i == "-t") out = out " t:" $(i + 1);
                    else if ($i == "-s") out = out " s:" $(i + 1)} print out}' \
                "$MOCK_STATE/xfconf-args.log" | tail -n 1)"

    group "Unit: xfconf-restore.py — array restore"
    new_sandbox unit-xfconf-restore-array
    export MOCK_XFCONF_ARGS_LOG="$MOCK_STATE/xfconf-args.log"
    store_set xfce4-panel /panels/panel-1/plugin-ids "int" 1
    local snap="$MOCK_STATE/snapshot.tsv"
    {
        printf '# channel\tpath\ttype\tstate\tvalue\n'
        printf 'xfce4-panel\t/panels/panel-1/plugin-ids\tint[]\tpresent\t5|6|7\n'
    } >"$snap"
    check "array snapshot replays" python3 "$REPO_ROOT/scripts/xfconf-restore.py" --snapshot "$snap"
    check_eq "restored array item count" "3" \
        "$(store_len xfce4-panel /panels/panel-1/plugin-ids)"
    check_eq "restored array values" "5|6|7" \
        "$(store_get xfce4-panel /panels/panel-1/plugin-ids)"
    check "the restore used -a" bash -c \
        "awk -F'\t' '/plugin-ids/{for (i = 1; i <= NF; i++) if (\$i == \"-a\") found = 1} END {exit !found}' \
         '$MOCK_STATE/xfconf-args.log'"

    check_eq "the restore repeats the type for every value" \
        " t:int s:5 t:int s:6 t:int s:7" \
        "$(awk -F'\t' '/plugin-ids/{out = ""; for (i = 1; i <= NF; i++) {
                    if ($i == "-t") out = out " t:" $(i + 1);
                    else if ($i == "-s") out = out " s:" $(i + 1)} print out}' \
                "$MOCK_STATE/xfconf-args.log" | tail -n 1)"
    unset MOCK_XFCONF_ARGS_LOG
}

# ---------------------------------------------------------------------------
# Dock variants: Plank Reloaded vs classic Plank
# ---------------------------------------------------------------------------

dock_variant_tests() {
    local dock_out rc

    group "Unit: setup-dock.sh --dock-variant classic"
    new_sandbox unit-dock-classic
    dock_out=$("$REPO_ROOT/scripts/setup-dock.sh" --dock-variant classic --no-start 2>&1)
    printf '%s\n' "$dock_out" | grep -q 'classic Plank' \
        && ok "classic Plank is reported, not silently substituted" \
        || bad "classic Plank was not reported"
    printf '%s\n' "$dock_out" | grep -q 'plank-reloaded' \
        && ok "the Plank Reloaded upgrade path is printed" \
        || bad "no Plank Reloaded upgrade path in the output"
    check_eq "classic Plank keeps gap-size 0 (Reloaded-only meaning)" "0" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ gap-size)"
    check_eq "classic variant still applies the measured icon size" "28" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ icon-size)"
    check_contains "the variant is recorded for uninstall/restore" \
        "$XDG_STATE_HOME/xfce4-panel-rice/install.env" "RICE_DOCK_VARIANT=classic"

    group "Unit: setup-dock.sh --dock-variant reloaded"
    new_sandbox unit-dock-reloaded
    rc=0
    "$REPO_ROOT/scripts/setup-dock.sh" --dock-variant reloaded --no-start >/dev/null 2>&1 || rc=$?
    check_eq "reloaded variant exits cleanly" "0" "$rc"
    check_eq "reloaded variant applies the 19 px floating gap" "19" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ gap-size)"
    check_eq "reloaded variant sets the Matte theme" "'Matte'" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ theme)"
    check_eq "reloaded variant keeps the dock centred at the bottom" "'bottom'|'center'" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ position)|$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ alignment)"
    check_contains "the detected variant is recorded" \
        "$XDG_STATE_HOME/xfce4-panel-rice/install.env" "RICE_DOCK_VARIANT=reloaded"

    group "Unit: setup-dock.sh auto-detection"
    new_sandbox unit-dock-auto
    # the mock pacman reports plank-reloaded, the mock gsettings exposes the
    # Reloaded-only anchor-docklets key: both signals must lead to "reloaded"
    "$REPO_ROOT/scripts/setup-dock.sh" --no-start >/dev/null 2>&1 || true
    check_contains "auto-detection identifies Plank Reloaded" \
        "$XDG_STATE_HOME/xfce4-panel-rice/install.env" "RICE_DOCK_VARIANT=reloaded"
    check_eq "auto-detection applies the measured gap" "19" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ gap-size)"

    group "Unit: verify-desktop.sh (read-only diagnostic)"
    new_sandbox unit-verify
    store_set xfce4-panel /panels int 3
    store_set xfce4-panel /panels/panel-1/size uint 40
    gsettings set net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ icon-size 28
    local g_before x_before out rc2
    g_before=$(md5sum <"$MOCK_GSETTINGS_STORE")
    x_before=$(md5sum <"$MOCK_XFCONF_STORE")
    out=$("$REPO_ROOT/scripts/verify-desktop.sh" --no-color 2>&1)
    rc2=$?
    printf '%s\n' "$out" | grep -q '^  PASS' \
        && ok "reports individual PASS checks" \
        || bad "no PASS lines in the report"
    printf '%s\n' "$out" | grep -Eq '^  (FAIL|WARNING)' \
        && ok "reports FAIL/WARNING checks" \
        || bad "no FAIL/WARNING lines in the report"
    printf '%s\n' "$out" | grep -q 'result:' \
        && ok "prints a summary verdict" \
        || bad "no summary verdict"
    if [ "$rc2" -eq 0 ] || [ "$rc2" -eq 1 ]; then
        ok "exit code reflects the verdict ($rc2)"
    else
        bad "unexpected exit code $rc2"
    fi
    check_eq "gsettings store untouched" "$g_before" "$(md5sum <"$MOCK_GSETTINGS_STORE")"
    check_eq "xfconf store untouched" "$x_before" "$(md5sum <"$MOCK_XFCONF_STORE")"
    check "never writes xfconf/gsettings" bash -c \
        "! grep -Eq '^[[:space:]]*[^#]*(gsettings[[:space:]]+(set|reset)|xfconf-query[^|]*-s[[:space:]])' \
         '$REPO_ROOT/scripts/verify-desktop.sh'"
    check "never installs or restarts anything" bash -c \
        "! grep -Eq '^[[:space:]]*(sudo[[:space:]]+)?(pacman[[:space:]]+-S|yay|systemctl|pkill|killall|xfce4-panel[[:space:]]+(-r|--restart))' \
         '$REPO_ROOT/scripts/verify-desktop.sh'"
    check "does not touch networking" bash -c \
        "! grep -Eq '^[[:space:]]*[^#]*(nmcli|ip[[:space:]]+(link|addr|route)|systemd-resolve|resolvectl|iptables|nft)' \
         '$REPO_ROOT/scripts/verify-desktop.sh'"
}

# ---------------------------------------------------------------------------
# Integration: install → validate → re-install → uninstall
# ---------------------------------------------------------------------------
integration_fresh() {
    group "Integration: install on a stock XFCE configuration"
    new_sandbox fresh
    local data_dir="$XDG_DATA_HOME/xfce4-panel-rice"
    local state_dir="$XDG_STATE_HOME/xfce4-panel-rice"

    run_step "install" "$REPO_ROOT/install.sh" --no-packages -y --screen-width 1920
    check_eq "installer exit code" "0" "$?"
    check "install state written" test -f "$state_dir/install.env"
    check "payload installed" test -x "$data_dir/scripts/apply-panels.sh"
    check "command wrappers installed" test -L "$HOME/.local/bin/xfce4-panel-rice-colors"
    check "backup directory created" test -d "$state_dir/backups"

    check_eq "three panels are active" "3" "$(store_len xfce4-panel /panels)"
    # shellcheck disable=SC1091
    . "$state_dir/install.env"
    check_eq "left panel position" "p=0;x=507;y=30" \
        "$(store_get xfce4-panel "/panels/panel-$PANEL_LEFT/position")"
    check_eq "centre panel position" "p=0;x=960;y=30" \
        "$(store_get xfce4-panel "/panels/panel-$PANEL_CENTER/position")"
    check_eq "right panel position" "p=0;x=1413;y=30" \
        "$(store_get xfce4-panel "/panels/panel-$PANEL_RIGHT/position")"
    check_eq "left panel length" "35.937500" \
        "$(store_get xfce4-panel "/panels/panel-$PANEL_LEFT/length")"
    check_eq "centre panel length" "9.687500" \
        "$(store_get xfce4-panel "/panels/panel-$PANEL_CENTER/length")"
    check_eq "panel size" "40" "$(store_get xfce4-panel "/panels/panel-$PANEL_LEFT/size")"
    check_eq "icon size" "16" "$(store_get xfce4-panel "/panels/panel-$PANEL_LEFT/icon-size")"
    check_eq "dark mode" "true" "$(store_get xfce4-panel /panels/dark-mode)"
    check_eq "whisker menu module" "whiskermenu" \
        "$(store_get xfce4-panel "/plugins/plugin-$PLUG_WHISKERMENU")"
    check_eq "clock module" "clock" "$(store_get xfce4-panel "/plugins/plugin-$PLUG_CLOCK")"
    check_eq "genmon module" "genmon" "$(store_get xfce4-panel "/plugins/plugin-$PLUG_GENMON")"
    check_eq "systray module" "systray" "$(store_get xfce4-panel "/plugins/plugin-$PLUG_SYSTRAY")"
    check_eq "pager module" "pager" "$(store_get xfce4-panel "/plugins/plugin-$PLUG_PAGER")"
    check_contains "genmon points at the installed script" \
        "$MOCK_XFCONF_STORE" "$data_dir/genmon/cpu-ram-mon.sh"
    check_eq "left pill holds menu + clock + temperature" "3" \
        "$(python3 - "$MOCK_XFCONF_STORE" "$PANEL_LEFT" <<'PY'
import json, sys
store, pid = sys.argv[1], sys.argv[2]
d = json.load(open(store))["xfce4-panel"]
ids = d[f"/panels/panel-{pid}/plugin-ids"]["items"]
mods = [d[f"/plugins/plugin-{i}"]["value"] for i in ids if d[f"/plugins/plugin-{i}"]["value"] != "separator"]
print(sum(1 for m in mods if m in ("whiskermenu", "clock", "genmon")))
PY
)"
    check_eq "centre pill holds only the workspace switcher" "pager" \
        "$(python3 - "$MOCK_XFCONF_STORE" "$PANEL_CENTER" <<'PY'
import json, sys
store, pid = sys.argv[1], sys.argv[2]
d = json.load(open(store))["xfce4-panel"]
ids = d[f"/panels/panel-{pid}/plugin-ids"]["items"]
mods = [d[f"/plugins/plugin-{i}"]["value"] for i in ids if d[f"/plugins/plugin-{i}"]["value"] != "separator"]
print("|".join(mods))
PY
)"
    check_eq "right pill order is cpu-ram, clipman, tray, volume" "genmon|xfce4-clipman-plugin|systray|pulseaudio" \
        "$(python3 - "$MOCK_XFCONF_STORE" "$PANEL_RIGHT" <<'PY'
import json, sys
store, pid = sys.argv[1], sys.argv[2]
d = json.load(open(store))["xfce4-panel"]
ids = d[f"/panels/panel-{pid}/plugin-ids"]["items"]
mods = [d[f"/plugins/plugin-{i}"]["value"] for i in ids if d[f"/plugins/plugin-{i}"]["value"] != "separator"]
print("|".join(mods))
PY
)"
    check_eq "weather genmon uses the temperature script" "$data_dir/genmon/weather-mon.sh" \
        "$(store_get xfce4-panel "/plugins/plugin-${PLUG_GENMON_WEATHER:-0}/command")"

    # String-array call sites of the shared helper: these are exactly the
    # writes that failed with "Unknown option -f" on a real system.
    local fav_items fav_value
    fav_items=$(store_len xfce4-panel "/plugins/plugin-$PLUG_WHISKERMENU/favorites")
    if [ "${fav_items:-0}" -ge 1 ] 2>/dev/null; then
        fav_value=$(store_get xfce4-panel "/plugins/plugin-$PLUG_WHISKERMENU/favorites")
        case $fav_value in
            *.desktop*) ok "whisker favourites stored as a string array ($fav_items items)" ;;
            *) bad "whisker favourites are not .desktop ids (got '$fav_value')" ;;
        esac
    else
        bad "whisker favourites were not written as an array"
    fi
    check_eq "left panel plugin-ids stored as an int array" "4" \
        "$(store_len xfce4-panel "/panels/panel-$PANEL_LEFT/plugin-ids")"
    check_eq "workspace names stored as a 5-item string array" "5" \
        "$(store_len xfwm4 /general/workspace_names)"

    check_contains "stylesheet managed block" "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" \
        "xfce4-panel-rice: managed-block:begin"
    check_contains "stylesheet uses the Catppuccin accent token" "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" \
        "@define-color panel-accent-color"
    check_contains "panel pill has no outline" "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" \
        "border: none;"
    check_contains "panel pill radius matches the measured 6 px" "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" \
        "border-radius: 6px;"
    check_contains "pager dots are 10 px on a 16 px pitch" "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" \
        "min-width: 10px;"
    check_contains "clipboard icon keeps the accent tint" "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" \
        "scale(0.75)"
    (
        . "$state_dir/install.env"
        check_contains "pager selector uses the real plugin id" \
            "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" "#pager-$PLUG_PAGER button"
        check_contains "systray selector uses the real plugin id" \
            "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" "#systray-$PLUG_SYSTRAY button"
        check_contains "clipman selector uses the real plugin id" \
            "$XDG_CONFIG_HOME/gtk-3.0/gtk.css" "#xfce4-clipman-plugin-$PLUG_CLIPMAN button"
    )
    check "autostart entry for the colour watcher" test -f \
        "$XDG_CONFIG_HOME/autostart/xfce4-panel-rice-colors.desktop"
    check "autostart entry for the dock" test -f \
        "$XDG_CONFIG_HOME/autostart/xfce4-panel-rice-dock.desktop"
    check "dock launchers written" test -d "$XDG_CONFIG_HOME/plank/dock1/launchers"
    check_eq "dock icon size applied" "28" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ icon-size)"
    check_eq "dock position" "'bottom'" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ position)"
    check_eq "dock theme is Matte" "'Matte'" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ theme)"
    check_eq "dock floats 19 px above the edge (Reloaded gap-size)" "19" \
        "$(gsettings get net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ gap-size)"

    check_eq "Super+E opens Thunar" "thunar" \
        "$(store_get xfce4-keyboard-shortcuts '/commands/custom/<Super>e')"
    check_eq "bare Super opens Whisker Menu" "xfce4-popup-whiskermenu" \
        "$(store_get xfce4-keyboard-shortcuts '/commands/custom/Super')"
    check_eq "Super+Left tiles left (xfwm4)" "tile_left_key" \
        "$(store_get xfce4-keyboard-shortcuts '/xfwm4/custom/<Super>Left')"
    check_eq "Super+D shows the desktop" "show_desktop_key" \
        "$(store_get xfce4-keyboard-shortcuts '/xfwm4/custom/<Super>d')"
    check_eq "five workspaces (one pager dot each)" "5" "$(store_get xfwm4 /general/workspace_count)"
    check_eq "workspace names" "1|2|3|4|5" "$(store_get xfwm4 /general/workspace_names)"
    check_eq "Super+5 switches to the fifth workspace" "workspace_5_key" \
        "$(store_get xfce4-keyboard-shortcuts '/xfwm4/custom/<Super>5')"

    group "Integration: idempotency"
    local count_before css_before
    count_before=$(store_get xfce4-panel /panels)
    css_before=$(md5sum <"$XDG_CONFIG_HOME/gtk-3.0/gtk.css")
    run_step "re-install" "$REPO_ROOT/install.sh" --no-packages -y --screen-width 1920
    check_eq "second install exit code" "0" "$?"
    check_eq "panel set unchanged" "$count_before" "$(store_get xfce4-panel /panels)"
    check_eq "stylesheet unchanged" "$css_before" "$(md5sum <"$XDG_CONFIG_HOME/gtk-3.0/gtk.css")"
    check_eq "still exactly one managed block" "1" \
        "$(grep -c 'managed-block:begin' "$XDG_CONFIG_HOME/gtk-3.0/gtk.css")"
    check_eq "panel ids reused" "p=0;x=507;y=30" \
        "$(store_get xfce4-panel "/panels/panel-$PANEL_LEFT/position")"

    group "Integration: validation"
    run_step "validate" "$data_dir/scripts/validate.sh" --quiet
    check_eq "validation exit code" "0" "$?"

    group "Integration: dry run"
    local snapshot_before
    snapshot_before=$(md5sum <"$MOCK_XFCONF_STORE")
    run_step "dry run" "$REPO_ROOT/install.sh" --no-packages -y --dry-run --screen-width 1920
    check_eq "dry run exit code" "0" "$?"
    check_eq "dry run changed no properties" "$snapshot_before" "$(md5sum <"$MOCK_XFCONF_STORE")"

    group "Integration: uninstall"
    run_step "uninstall" "$REPO_ROOT/uninstall.sh" -y
    check_eq "uninstall exit code" "0" "$?"
    check_eq "panels back to the stock (empty) configuration" "0" \
        "$(store_len xfce4-panel /panels)"
    check_absent "stylesheet removed" "$XDG_CONFIG_HOME/gtk-3.0/gtk.css"
    check_absent "autostart entry removed" "$XDG_CONFIG_HOME/autostart/xfce4-panel-rice-colors.desktop"
    check_absent "payload removed" "$data_dir"
    check_absent "wrapper removed" "$HOME/.local/bin/xfce4-panel-rice-colors"
    check_eq "dock launchers removed" "0" \
        "$(find "$XDG_CONFIG_HOME/plank/dock1/launchers" -type f 2>/dev/null | wc -l | tr -d ' ')"
    check "install state archived" bash -c \
        "ls '$state_dir'/install.env.uninstalled-* >/dev/null 2>&1"
    check "backups kept" bash -c "ls -d '$state_dir'/backups/* >/dev/null 2>&1"
}

integration_migration() {
    group "Integration: install + uninstall next to an existing panel setup"
    new_sandbox migration
    seed_stock_xfce
    local css="$XDG_CONFIG_HOME/gtk-3.0/gtk.css"
    local css_backup
    css_backup=$(cat "$css")

    run_step "install" "$REPO_ROOT/install.sh" --no-packages -y --force-shortcuts \
        --screen-width 1920
    check_eq "installer exit code" "0" "$?"
    check_eq "stock panel detached, three rice panels active" "3" \
        "$(store_len xfce4-panel /panels)"
    check_contains "user stylesheet kept next to the managed block" "$css" "user stylesheet"
    check_contains "stock panel properties recorded before the change" \
        "$XDG_STATE_HOME/xfce4-panel-rice/xfconf-previous.tsv" "/panels/panel-1/position"
    check_contains "stock plugin list recorded before the change" \
        "$XDG_STATE_HOME/xfce4-panel-rice/xfconf-previous.tsv" "/panels/panel-1/plugin-ids"
    check_eq "existing Super+E overridden (--force-shortcuts)" "thunar" \
        "$(store_get xfce4-keyboard-shortcuts '/commands/custom/<Super>e')"
    check_contains "previous Super+E recorded for the uninstaller" \
        "$XDG_STATE_HOME/xfce4-panel-rice/xfconf-previous.tsv" "/commands/custom/<Super>e"
    check "previously changed properties were recorded" bash -c \
        "[ -s '$XDG_STATE_HOME/xfce4-panel-rice/xfconf-previous.tsv' ]"

    run_step "re-install" "$REPO_ROOT/install.sh" --no-packages -y --force-shortcuts \
        --screen-width 1920
    check_eq "re-install over existing rice exit code" "0" "$?"

    run_step "uninstall" "$REPO_ROOT/uninstall.sh" -y
    check_eq "uninstall exit code" "0" "$?"
    check_eq "stock panel active again" "1" "$(store_get xfce4-panel /panels)"
    check_eq "stock panel position restored" "p=8;x=0;y=0" \
        "$(store_get xfce4-panel /panels/panel-1/position)"
    check_eq "stock panel size restored" "30" "$(store_get xfce4-panel /panels/panel-1/size)"
    check_eq "stock plugin list restored" "7" "$(store_get xfce4-panel /panels/panel-1/plugin-ids)"
    check_eq "existing Super+E restored" "exo-open --launch FileManager" \
        "$(store_get xfce4-keyboard-shortcuts '/commands/custom/<Super>e')"
    check_eq "original theme restored" "Adwaita" "$(store_get xsettings /Net/ThemeName)"
    check_eq "user stylesheet intact" "$css_backup" "$(cat "$css")"

    group "Integration: restore-backup.sh"
    run_step "install again" "$REPO_ROOT/install.sh" --no-packages -y --screen-width 1920
    check_eq "install exit code" "0" "$?"
    check "backup listing works" "$REPO_ROOT/restore-backup.sh" --list
    run_step "restore latest" "$REPO_ROOT/restore-backup.sh" --latest -y
    check_eq "restore exit code" "0" "$?"
    check_eq "panel layout restored from the XML backup" "3" \
        "$(store_len xfce4-panel /panels)"
}

# ---------------------------------------------------------------------------
main() {
    mkdir -p -- "$WORK_ROOT"
    printf '\033[1mxfce4-panel-rice test suite\033[0m\n'
    printf 'repository: %s\n' "$REPO_ROOT"

    unit_tests
    xfconf_helper_tests
    dock_variant_tests
    integration_fresh
    integration_recovery
    integration_migration

    printf '\n\033[1mSummary\033[0m\n'
    printf '  %d passed, %d failed\n' "$PASS" "$FAIL"
    if [ "$FAIL" -gt 0 ]; then
        printf '  failures:\n'
        printf '    - %s\n' "${FAILED_NAMES[@]}"
    fi
    if [ "$KEEP" = 1 ]; then
        printf '  sandbox kept in %s\n' "$WORK_ROOT"
    else
        rm -rf -- "$WORK_ROOT"
    fi
    [ "$FAIL" -eq 0 ]
}

main "$@"
