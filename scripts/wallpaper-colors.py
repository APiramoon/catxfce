#!/usr/bin/env python3
"""Derive the XFCE panel colours from the current wallpaper.

Port of Wal-Color/wallpaper-colors.py from
https://github.com/zFlowy/xfce4-panel-rice (MIT) to CachyOS / XFCE 4.20 / X11.

What it does
------------
1. reads the wallpaper that XFCE currently displays on the active workspace
   (xfce4-desktop channel, "last-image" properties),
2. extracts a *background*, an *accent* and a *foreground* colour from that
   image with the upstream hue-binning algorithm (unchanged),
3. rewrites the three @define-color lines of ~/.config/gtk-3.0/gtk.css,
4. restarts xfce4-panel so GTK re-reads the stylesheet — but only when the
   colours actually changed by more than RESTART_MIN_DELTA, so a static
   wallpaper never triggers a panel restart loop.

Everything happens locally: no network, no location data, no APIs.

Exit codes
----------
0  colours written (or already up to date)
2  no usable wallpaper found — defaults written
3  gtk.css missing / does not contain the panel colour definitions
4  Pillow (python-pil) missing
5  another instance is running (lock held)
"""

from __future__ import annotations

import argparse
import colorsys
import fcntl
import os
import re
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

try:
    from PIL import Image, ImageOps
except ImportError:  # pragma: no cover - dependency check happens in install.sh
    sys.stderr.write(
        "wallpaper-colors: Pillow is missing. Install it with:\n"
        "    sudo pacman -S --needed python-pillow\n"
    )
    raise SystemExit(4)

# // OUTPUT COLOR CONTROLS // -------------------------------------------------
# Use 'auto' for dynamic colours or a number between 0.0 and 1.0.
ACCENT_SATURATION = "auto"
ACCENT_LIGHTNESS = "auto"

FG_SATURATION = "auto"
FG_LIGHTNESS = "auto"

BG_SATURATION = "auto"
BG_LIGHTNESS = "auto"

# Fallbacks used when the wallpaper cannot be read at all (the same values
# that ship in config/gtk/gtk.css.in, i.e. Catppuccin Mocha).
DEFAULT_ACCENT = "#cba6f7"
DEFAULT_FG = "#cdd6f4"
DEFAULT_BG = "#090e15"   # fitted from the reference (see visual-specification §4.2)

XFCONF_CHANNEL = "xfce4-desktop"
SAMPLE_SIZE = (64, 64)

# Skip the panel restart when no colour channel moved more than this
# (0.0 - 1.0 scale).
RESTART_MIN_DELTA = 0.015

CSS_PATH_DEFAULT = Path.home() / ".config" / "gtk-3.0" / "gtk.css"

VERBOSE = os.environ.get("RICE_VERBOSE", "") not in ("", "0")


def log(*args: object) -> None:
    if VERBOSE:
        print(*args)


# // HELPERS // ---------------------------------------------------------------


def get_runtime_dir() -> Path:
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir and os.path.isdir(runtime_dir):
        return Path(runtime_dir)
    cache = os.environ.get("XDG_CACHE_HOME")
    if cache and os.path.isdir(cache):
        return Path(cache)
    return Path.home() / ".cache"


def hls_to_hex(h: float, l: float, s: float) -> str:
    r, g, b = colorsys.hls_to_rgb(h, l, s)
    return "#{:02x}{:02x}{:02x}".format(
        max(0, min(255, int(round(r * 255)))),
        max(0, min(255, int(round(g * 255)))),
        max(0, min(255, int(round(b * 255)))),
    )


def hex_to_rgb(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    return int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16)


def max_channel_delta(a: str, b: str) -> float:
    """Largest per-channel difference between two #rrggbb colours (0.0-1.0)."""
    try:
        ar, ag, ab = hex_to_rgb(a)
        br, bg, bb = hex_to_rgb(b)
    except (ValueError, IndexError):
        return 1.0
    return max(abs(ar - br), abs(ag - bg), abs(ab - bb)) / 255.0


def run(cmd: list[str]) -> subprocess.CompletedProcess[str] | None:
    try:
        return subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=10,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None


def get_active_workspace() -> int:
    result = run(["xprop", "-root", "_NET_CURRENT_DESKTOP"])
    if result and result.returncode == 0:
        match = re.search(r"=\s*(\d+)\s*$", result.stdout)
        if match:
            return int(match.group(1))
    log("Warning: couldn't read the active workspace; using workspace 0.")
    return 0


def query_xfconf_property(path: str) -> str | None:
    result = run(["xfconf-query", "-c", XFCONF_CHANNEL, "-p", path])
    if result is None or result.returncode != 0:
        return None
    return result.stdout.strip()


def list_xfconf_properties() -> list[str]:
    result = run(["xfconf-query", "-c", XFCONF_CHANNEL, "-l"])
    if result is None or result.returncode != 0:
        return []
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def _image_style_allows_color(path: str) -> bool:
    """image-style 0 means "no wallpaper", skip those monitors."""
    style_path = path.rsplit("/", 1)[0] + "/image-style"
    value = query_xfconf_property(style_path)
    if value is None:
        return True
    try:
        return int(value) != 0
    except ValueError:
        return True


def _normalise_wallpaper(value: str) -> str | None:
    if not value:
        return None
    if value.startswith("file://"):
        value = value[len("file://") :]
    return value or None


def get_current_wallpaper() -> str | None:
    """Return the path of the wallpaper shown on the active workspace.

    Tries, in order:
      1. the active workspace on every monitor,
      2. the primary monitor on every workspace,
      3. any remaining *-image property.
    """
    properties = list_xfconf_properties()
    if not properties:
        return None

    workspace = get_active_workspace()
    image_props = [
        p
        for p in properties
        if p.endswith("/last-image") or p.endswith("/image-path")
    ]
    if not image_props:
        return None

    ordered: list[str] = []
    ordered += [p for p in image_props if f"/workspace{workspace}/" in p]
    ordered += [p for p in image_props if "/monitor0/" in p or "/monitorVGA-1/" in p]
    ordered += [p for p in image_props if p not in ordered]

    for path in ordered:
        if not _image_style_allows_color(path):
            continue
        wallpaper = _normalise_wallpaper(query_xfconf_property(path) or "")
        if wallpaper and os.path.isfile(wallpaper):
            return wallpaper
    return None


# // COLOUR EXTRACTION (upstream algorithm) // -------------------------------


def output_hls_value(setting: object, automatic_value: float, setting_name: str) -> float:
    if isinstance(setting, str) and setting.strip().lower() == "auto":
        return automatic_value
    try:
        value = float(setting)  # type: ignore[arg-type]
    except (TypeError, ValueError) as exc:
        raise ValueError(f"{setting_name} must be 'auto' or a number from 0.0 to 1.0") from exc
    if not 0.0 <= value <= 1.0:
        raise ValueError(f"{setting_name} must be 'auto' or a number from 0.0 to 1.0")
    return value


def extract_colors(image_path: str) -> tuple[str, str, str]:
    try:
        with Image.open(image_path) as opened_image:
            img = ImageOps.exif_transpose(opened_image)
            img.thumbnail(SAMPLE_SIZE, Image.Resampling.LANCZOS)
            img = img.convert("RGB")
    except Exception as exc:  # noqa: BLE001 - any decode error falls back
        print(f"Error opening image {image_path}: {exc}")
        return DEFAULT_ACCENT, DEFAULT_BG, DEFAULT_FG

    hue_bins = [
        {"count": 0, "weight_sum": 0.0, "r_w": 0.0, "g_w": 0.0, "b_w": 0.0}
        for _ in range(12)
    ]
    all_bins = [
        {"count": 0, "r_sum": 0, "g_sum": 0, "b_sum": 0, "max_s": 0.0}
        for _ in range(12)
    ]

    # tobytes() is considerably cheaper than getdata() and gives the same
    # RGB triplets for an 8-bit RGB image.
    data = img.tobytes()
    for i in range(0, len(data), 3):
        r, g, b = data[i], data[i + 1], data[i + 2]
        h, l, s = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
        idx = int((h * 12) % 12)

        ab = all_bins[idx]
        ab["count"] += 1
        ab["r_sum"] += r
        ab["g_sum"] += g
        ab["b_sum"] += b
        if s > ab["max_s"]:
            ab["max_s"] = s

        if 0.15 <= l <= 0.85 and s > 0.0:
            weight = s**2.5
            hb = hue_bins[idx]
            hb["count"] += 1
            hb["weight_sum"] += weight
            hb["r_w"] += r * weight
            hb["g_w"] += g * weight
            hb["b_w"] += b * weight

    # Accent colour: the hue neighbourhood with the strongest weight.
    best_accent = None
    max_score = 0.0
    for idx in range(12):
        neighbours = (hue_bins[(idx - 1) % 12], hue_bins[idx], hue_bins[(idx + 1) % 12])
        score = sum(n["weight_sum"] for n in neighbours)
        if score > max_score:
            max_score = score
            best_accent = {
                "count": sum(n["count"] for n in neighbours),
                "weight_sum": score,
                "r_w": sum(n["r_w"] for n in neighbours),
                "g_w": sum(n["g_w"] for n in neighbours),
                "b_w": sum(n["b_w"] for n in neighbours),
            }

    if not best_accent:
        for data_bin in all_bins:
            if data_bin["count"] > 0:
                score = data_bin["count"] * (data_bin["max_s"] + 0.1)
                if score > max_score:
                    max_score = score
                    best_accent = data_bin

    if not best_accent or best_accent["count"] == 0:
        ar, ag, ab_val = 203.0, 166.0, 247.0
    elif "weight_sum" not in best_accent:
        cnt = best_accent["count"]
        ar = best_accent["r_sum"] / cnt
        ag = best_accent["g_sum"] / cnt
        ab_val = best_accent["b_sum"] / cnt
    else:
        w = best_accent["weight_sum"]
        ar, ag, ab_val = (
            best_accent["r_w"] / w,
            best_accent["g_w"] / w,
            best_accent["b_w"] / w,
        )

    ah, al, as_val = colorsys.rgb_to_hls(ar / 255.0, ag / 255.0, ab_val / 255.0)
    as_val = output_hls_value(ACCENT_SATURATION, as_val, "ACCENT_SATURATION")
    al = output_hls_value(ACCENT_LIGHTNESS, max(al, 0.75), "ACCENT_LIGHTNESS")
    accent_color = hls_to_hex(ah, al, as_val)

    fg_s = output_hls_value(FG_SATURATION, as_val, "FG_SATURATION")
    fg_l = output_hls_value(FG_LIGHTNESS, max(al, 0.92), "FG_LIGHTNESS")
    fg_color = hls_to_hex(ah, fg_l, fg_s)

    # Background colour: dominant dark hue bin.
    min_area_count = max(1, int((img.width * img.height) * 0.17))
    bin_summaries = []
    for data_bin in all_bins:
        if data_bin["count"] > 0:
            cnt = data_bin["count"]
            bh, bl, bs = colorsys.rgb_to_hls(
                (data_bin["r_sum"] / cnt) / 255.0,
                (data_bin["g_sum"] / cnt) / 255.0,
                (data_bin["b_sum"] / cnt) / 255.0,
            )
            bin_summaries.append({"count": cnt, "h": bh, "l": bl, "s": bs})

    area_bins = [b for b in bin_summaries if b["count"] >= min_area_count] or bin_summaries
    dark_bins = [b for b in area_bins if b["l"] <= 0.40]
    candidates = dark_bins if dark_bins else bin_summaries
    chosen_dark = min(candidates, key=lambda x: x["l"]) if candidates else None

    if not chosen_dark:
        bg_color = DEFAULT_BG
    else:
        bg_color = hls_to_hex(
            chosen_dark["h"],
            output_hls_value(BG_LIGHTNESS, min(chosen_dark["l"], 0.06), "BG_LIGHTNESS"),
            output_hls_value(BG_SATURATION, min(chosen_dark["s"], 0.5), "BG_SATURATION"),
        )

    return accent_color, bg_color, fg_color


# // CSS UPDATE // ------------------------------------------------------------

REPLACEMENTS = (
    (r"(@define-color\s+panel-accent-color\s+)#[0-9a-fA-F]{6}(\s*;)", r"\g<1>{}\g<2>"),
    (r"(@define-color\s+panel-bg-color\s+)#[0-9a-fA-F]{6}(\s*;)", r"\g<1>{}\g<2>"),
    (
        r"(@define-color\s+panel-fg-color\s+alpha\(\s*)#[0-9a-fA-F]{6}(\s*,\s*[^)]+\)\s*;)",
        r"\g<1>{}\g<2>",
    ),
)


def read_existing_colors(content: str) -> tuple[str, str, str]:
    def grab(pattern: str) -> str:
        match = re.search(pattern, content)
        return "#" + match.group(1) if match else ""

    accent = grab(r"@define-color\s+panel-accent-color\s+#([0-9a-fA-F]{6})\s*;")
    bg = grab(r"@define-color\s+panel-bg-color\s+#([0-9a-fA-F]{6})\s*;")
    fg = grab(r"@define-color\s+panel-fg-color\s+alpha\(\s*#([0-9a-fA-F]{6})\s*,")
    return accent, bg, fg


def write_css(css_path: Path, accent: str, bg: str, fg: str, restart: bool) -> int:
    lock_dir = get_runtime_dir()
    try:
        lock_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    except OSError as exc:
        print(f"Warning: cannot create {lock_dir}: {exc}")

    lock_path = lock_dir / "xfce4-panel-rice-colors.lock"
    try:
        lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    except OSError:
        lock_fd = -1

    try:
        if lock_fd >= 0:
            try:
                fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                print("Another wallpaper colour update is already running.")
                return 5

        if not css_path.is_file():
            print(
                f"GTK CSS file not found at {css_path}\n"
                "Run ./install.sh first (it renders the panel stylesheet)."
            )
            return 3

        try:
            content = css_path.read_text(encoding="utf-8")
        except (OSError, UnicodeError) as exc:
            print(f"Error reading {css_path}: {exc}")
            return 3

        new_content = content
        for index, (pattern, repl) in enumerate(REPLACEMENTS):
            value = (accent, bg, fg)[index]
            new_content, count = re.subn(pattern, repl.format(value), new_content)
            if not count:
                print(
                    "GTK CSS must define panel-accent-color, panel-bg-color and "
                    "panel-fg-color (as alpha()); no changes were written."
                )
                return 3

        if new_content == content:
            print("Panel colours are already up to date.")
            return 0

        old_accent, old_bg, old_fg = read_existing_colors(content)
        delta = max(
            max_channel_delta(old_accent or "#000000", accent),
            max_channel_delta(old_bg or "#000000", bg),
            max_channel_delta(old_fg or "#000000", fg),
        )

        original_mode = stat.S_IMODE(css_path.stat().st_mode)
        temp_path = None
        try:
            temp_fd, temp_name = tempfile.mkstemp(prefix=".gtk.css.", dir=str(css_path.parent))
            temp_path = Path(temp_name)
            with os.fdopen(temp_fd, "w", encoding="utf-8", newline="") as temp_file:
                temp_file.write(new_content)
                temp_file.flush()
                os.fsync(temp_file.fileno())
            os.chmod(temp_path, original_mode)
            os.replace(temp_path, css_path)
            temp_path = None
        finally:
            if temp_path is not None:
                temp_path.unlink(missing_ok=True)

        print(
            f"Panel colours updated: accent={accent} background={bg} foreground={fg} "
            f"(max channel delta {delta * 100:.1f}%)"
        )

        if not restart:
            log("Panel restart skipped (--no-restart).")
            return 0

        if delta < RESTART_MIN_DELTA:
            print(
                f"Colour change below {RESTART_MIN_DELTA * 100:.1f}% — panel restart "
                "skipped to avoid flicker."
            )
            return 0

        try:
            subprocess.run(
                ["xfce4-panel", "--restart"],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=15,
            )
        except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
            print("Notice: CSS was updated, but the panel did not restart cleanly.")
        return 0
    except (OSError, UnicodeError) as exc:
        print(f"Error updating GTK CSS: {exc}")
        return 3
    finally:
        if lock_fd >= 0:
            os.close(lock_fd)


# // MAIN // -----------------------------------------------------------------


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Set the XFCE panel colours from the current wallpaper.",
    )
    parser.add_argument("--css", metavar="PATH", default=str(CSS_PATH_DEFAULT),
                        help="gtk.css to update (default: ~/.config/gtk-3.0/gtk.css)")
    parser.add_argument("--wallpaper", metavar="PATH",
                        help="use this image instead of querying xfce4-desktop")
    parser.add_argument("--no-restart", action="store_true",
                        help="do not restart xfce4-panel after writing the colours")
    parser.add_argument("--dry-run", action="store_true",
                        help="print the colours but do not touch any file")
    parser.add_argument("--verbose", action="store_true", help="verbose output")
    args = parser.parse_args(argv)

    global VERBOSE
    VERBOSE = VERBOSE or args.verbose

    css_path = Path(os.path.expanduser(args.css))
    wallpaper = args.wallpaper or get_current_wallpaper()
    exit_code = 0

    if wallpaper:
        if not os.path.isfile(wallpaper):
            print(f"Wallpaper does not exist: {wallpaper}")
            wallpaper = None
        else:
            log(f"Detected wallpaper: {wallpaper}")

    if wallpaper:
        accent, bg, fg = extract_colors(wallpaper)
        log(f"Extracted accent colour: {accent}")
        log(f"Extracted background colour: {bg}")
        log(f"Extracted foreground colour: {fg}")
    else:
        print("Couldn't get the active wallpaper. Using the default colours.")
        accent, bg, fg = DEFAULT_ACCENT, DEFAULT_BG, DEFAULT_FG
        exit_code = 2

    if args.dry_run:
        print(f"accent={accent} background={bg} foreground={fg}")
        return 0

    result = write_css(css_path, accent, bg, fg, restart=not args.no_restart)
    if result not in (0,):
        return result
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
