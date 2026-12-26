# Visual specification — measured from the reference screenshots

This document is the measurement record that the panel/dock configuration in this
repository is derived from. It exists so that every number in
`config/panel/*` and `config/gtk/gtk.css.in` can be traced back to an
observation instead of a guess.

**Reference set:** five screenshots of the same desktop session
(`RDT_…155025` main desktop, `…155033` five-wallpaper comparison strip,
`…155042`, `…155048`, `…155055` with application windows open).

Every entry is marked

* **[OBS]** — directly observable: read pixel-by-pixel from the screenshots.
* **[EST]** — reasonable technical estimate: derived from an observation by a
  documented rule, or not resolvable at the screenshot's resolution.

Nothing in this repository should claim "screenshot-perfect" output. The images
are 8-bit JPEGs of a scaled desktop; a ±3 % colour error and a ±1 px geometric
error are inherent. Section 11 lists what could **not** be determined.

---

## 1. Capture geometry and the scaling rule

| Item | Value | Source |
| --- | --- | --- |
| Captured image size | 1280 × 1105 px, desktop area 1280 × 1024, Reddit footer below y = 1023 | [OBS] |
| Desktop aspect ratio | 1.250 (4:3), **not** 16:9 | [OBS] |
| Panel row | y = 10 … 49 | [OBS] |
| Dock bottom edge / screen bottom | 1004 / 1023 | [OBS] |

The reference desktop is therefore a **1280 × 1024 (4:3)** session, while the
target machine is **1920 × 1080 (16:9)**. A single scale factor for both axes
would be wrong, so this repository uses an explicit, documented rule:

| Axis | Rule | Factor | Applied to |
| --- | --- | --- | --- |
| Horizontal | width-normalised | **× 1.5** (1920 / 1280) | panel length, panel x, gaps, side margins |
| Vertical | **not scaled** (absolute) | **× 1.0** | panel row size, panel y, corner radius, icon size, font size, pager dot size, dock icon size |

Rationale for the asymmetric rule [EST]:

* Panel **lengths** define the composition (three pills spanning 83 % of the
  screen width with equal gaps). Scaling them by width keeps the composition
  exactly as photographed — the most recognisable property of this rice.
* Panel **height, icons, type and radius** are vertical/physical properties.
  Scaling them by 1080/1024 = 1.054 would turn 40 px into 42 px and 9 pt into
  9.5 pt — invisible changes that only introduce arbitrary half-values. Keeping
  the reference's absolute values reproduces the *pixel look* of the bar
  exactly.
* Consequence, stated openly: on a 16:9 screen the side pills have **more empty
  space between their widgets** than in the 4:3 photograph, because the pills
  are 1.5× wider while their contents are not. This is unavoidable when the
  aspect ratio changes and is not a styling deviation.

---

## 2. Layout

Measured on the main screenshot [OBS], target computed with the rule in §1 [EST].

| Property | Reference @1280×1024 [OBS] | Target @1920×1080 [EST] |
| --- | --- | --- |
| Left pill, visible extent | 108 … 567 (width 460 = 35.9 % of W) | 162 … 852 (width **690** = 35.94 %) |
| Centre pill, visible extent | 578 … 701 (width 124 = 9.7 % of W) | 866 … 1054 (width **186** = 9.69 %) |
| Right pill, visible extent | 712 … 1171 (width 460) | 1068 … 1758 (width **690**) |
| Gap between pills | 10 / 10 px | **15 / 15** px |
| Left margin | 108 px (8.44 % of W) | **162** px |
| Right margin | 1280 − 1172 = 108 px | **162** px |
| Panel y (top edge) | 10 px | **10** px |
| Occupied width | 1064 / 1280 = 83.1 % | 1596 / 1920 = 83.1 % |

`xfconf` stores a panel's position as its **centre**, not its top-left corner:
`panel-window.c` writes `value = window->base_x - (window_width / 2)` when it
maps `base_x` (the centre, set in `panel_window_screen_layout_changed`) to the
window geometry. The values written by this repository are therefore the
centre coordinates `x = 507 / 960 / 1413`, `y = 30` (= half the 40 px row plus
the 10 px top margin), which produce the visible extents in the table above.

Panel x positions are not hard-coded: `scripts/apply-panels.sh` derives them
from the screen width so the composition is identical on any resolution:

```
x_left   = W/2 − Cw/2 − P − Lw/2      (= 507 at W = 1920)
x_center = W / 2                       (= 960)
x_right  = W/2 + Cw/2 + P + Rw/2      (= 1413)
y        = size/2 + 10                 (= 30, i.e. 10 px top margin)
```

with `Lw = 690`, `Cw = 186`, `Rw = 690`, `P = 15` at `W = 1920`.

---

## 3. Panel geometry, radius, padding

| Property | Value [OBS] | Implementation |
| --- | --- | --- |
| Row size (height) | 40 px | `/size` = 40 (`RICE_PANEL_SIZE`) |
| Corner radius | **6 px** (edge inset 5 px at the corner → arc of 5–6 px) | `border-radius: 6px` in `gtk.css.in` |
| Border / outline | **none** — 1-px transition from wallpaper to panel, no stroke on any side | no `border` rule |
| Drop shadow | none measurable | no `box-shadow` |
| Vertical gradient inside the pill | ≤ 4 % darkening toward the bottom; fully explained by the wallpaper gradient showing through a translucent fill | no gradient rule |
| Content inset, left panel | 18 px from the pill's left edge to the first glyph (126 − 108) | leading spacer + item padding |
| Content inset, right panel | 24 px from the last glyph to the pill's right edge (1171 − 1147) | trailing spacer + item padding |
| Icon vertical centring | glyph ink y 20…34 within a 40 px row (panel centre 29.5) | panel default |
| Text vertical centring | digit ink y 25…33 (cap height 9 px), centred on y 29 | panel default |
| Pager dot centring | dot band 10 px tall, centred | `margin: 15px 3px` in the dot rule |

---

## 4. Typography

| Property | Value | Source |
| --- | --- | --- |
| Family | FiraCode Nerd Font Mono (fastfetch in the screenshot reports `FiraCode Nerd Font Mono weight=450 (9pt)`; the panel matches it) | [OBS] |
| Size | 9 pt (digit cap height 9 px, monospace advance 7.2 px) | [OBS] |
| Weight | regular/450 | [OBS] |
| Clock string | `🗓  DD-MM  |  HH:MM` — calendar glyph, two spaces, day-month, two spaces, literal pipe, two spaces, time ("15-12" and "23:59" visible) | [OBS] |
| Separator inside the clock | a literal `|` glyph 12 px tall (text-height, not a widget separator) | [OBS] |
| CPU/RAM string | `<chip glyph>  ▶ 44% │ <memory glyph>  ▶ 69%` — glyph, arrow, value, pipe, glyph, arrow, value | [OBS] |
| Temperature string | `<thermometer glyph> 13,0°` — locale decimal comma, no unit letter | [OBS] |
| Text colour | light `#cdd6f4`-class, luminance ≈ 205 peak (opaque; a 0.8 alpha would peak at ≈ 175) | [OBS] |

Glyph identity could not be proven from an 8-bit JPEG (§11); the repository
uses the Nerd Font codepoints that reproduce the measured ink shapes:
`U+F0904` moon, `U+F073` calendar, `U+F4BC` CPU, `U+F0DA` arrow, `U+EFC5`
memory.

---

## 5. Icon sizing

| Element | Reference ink size [OBS] | Setting |
| --- | --- | --- |
| Panel icon box | 16 px (moon 13 × 14, clipboard 12 × 15, tray icon 16 × 14, volume 12 × 13, CPU chip 14 × 14, RAM stick 13 × 13) | `/icon-size` = **16** (`RICE_ICON_SIZE`) |
| Moon (menu button) | 13 × 14 px | whisker label `font-size: 20px` (glyph ink ≈ 0.7 em) |
| Clipboard | 12 × 15 px, accent colour | icon-size 16 × `scale(0.75)` |
| Dock icons | 27–28 px, pitch 38 px | Plank `icon-size` = **28**, `gap-size` = 10 |

---

## 6. Colour model

The panel fill is **translucent**: the wallpaper visibly bleeds through it, and
the wallpaper's hue drives a set of accent colours. Three distinct mechanisms
are visible in the screenshots:

### 6.1 Panel fill (translucent, wallpaper-tinted)

Least-squares fit over 273 panel pixels across all five screenshots
(`panel = a · C + (1 − a) · wallpaper`):

| Channel | Alpha | Base colour |
| --- | --- | --- |
| R | 0.80 | ≈ #09 |
| G | 0.82 | ≈ #0e |
| B | 0.81 | ≈ #15 |

* **Base colour ≈ `#090e15`** — near black with a faint blue cast.
* **Alpha ≈ 0.80**.
* Cross-check: the same wallpaper colour produces the same panel colour in
  different screenshots (`(25,67,121) → (12,24,40)` in two images), which
  confirms a *single* translucent dark fill rather than a per-wallpaper solid
  colour.
* Per-image residuals show the base keeps a very small hue tint of the current
  wallpaper (pinkish over the pink wallpaper, greenish over the green one),
  i.e. the base itself is wallpaper-derived with a lightness clamp near 6 % —
  exactly what `scripts/wallpaper-colors.py` computes
  (`BG_LIGHTNESS = min(l, 0.06)`, `BG_SATURATION = min(s, 0.5)`).

### 6.2 Foreground

| Use | Reference peak pixel [OBS] | Definition |
| --- | --- | --- |
| Clock text, panel labels | (205, 189, 193) → luminance ≈ 200 | `@panel-fg-color`, light, derived (`FG_LIGHTNESS = max(l, 0.92)`) |
| CPU/RAM text, temperature | (175–183, 172–180, 178–188) | same variable; the small difference is JPEG attenuation of the smaller glyphs |

### 6.3 Accent (wallpaper-derived)

Colour of the *symbolic* panel icons and the workspace dots. It changes with
the wallpaper, which is what makes this rice dynamic:

| Screenshot | Wallpaper | Measured accent [OBS] |
| --- | --- | --- |
| main (pink sky) | (222,129,147) | **(218, 164, 177)** = #daa4b1 |
| strip 1 (night) | (15,25,38) | (160, 179, 208) = #a0b3d0 |
| strip 2 (green) | (12,63,56) | (150, 217, 208) = #96d9d0 |
| strip 4 (warm) | (179,147,124) | (219, 169, 151) = #dba997 |

The measured accents all sit at HLS **lightness ≈ 0.72** with the wallpaper's
hue kept — the same behaviour as `ACCENT_LIGHTNESS = max(l, 0.75)` in
`scripts/wallpaper-colors.py` (≈0.03 lightness difference, inside the JPEG
error budget).

### 6.4 Fixed colour

| Element | Colour [OBS] | Definition |
| --- | --- | --- |
| Menu button moon | **(255, 102, 133)** = #ff6685, identical in all five screenshots | `@panel-pink-color`, fixed — never wallpaper-derived |
| Dock running indicator | (160, 100, 196) = #a064c4 | Plank **theme** colour, not settable from this repository |
| Dock pill | fitted alpha 0.64, base ≈ `#080910` | Plank theme |

### 6.5 Transparency levels

| Surface | Opacity | Evidence |
| --- | --- | --- |
| Panel pills | **0.80** | §6.1 regression |
| Dock pill | **0.64** | same regression over the dock interior hints |
| Clipman / volume / tray icons | opaque accent | identical accent values on all three |
| Pager dots, inactive | accent at **≈ 0.40** ((102,84,96) inactive vs (218,164,177) active over the same fill) | [OBS] |

---

## 7. Widget composition

Read left-to-right from the main screenshot [OBS]. Positions in 1280-px
coordinates.

### Left pill — clock and temperature

| Order | Widget | Ink extent | Notes |
| --- | --- | --- | --- |
| 1 | Whisker menu button | 126–138 | moon glyph, fixed pink, no text label |
| 2 | Clock | 163–274 | calendar glyph, `15-12`, pipe, `23:59`; one plugin, date+time in one line |
| 3 | Temperature | 296–345 | thermometer glyph + `13,0°` |

Gaps: 25 px between the moon and the calendar glyph, 22 px between the clock
text and the thermometer.

### Centre pill — workspaces only

| Order | Widget | Ink extent | Notes |
| --- | --- | --- | --- |
| 1 | Workspace switcher | 603–676 | **five** dots, diameter 10 px, pitch 16 px, group centred on the screen centre |

No clock, no launcher, no tray in the centre pill.

### Right pill — system and tray

| Order | Widget | Ink extent | Notes |
| --- | --- | --- | --- |
| 1 | CPU + RAM genmon | 879–1027 | chip ▶ 44 % │ RAM ▶ 69 % in one plugin |
| 2 | Clipboard manager | 1056–1067 | accent, outline icon |
| 3 | Status tray | 1095–1110 | one application icon (Discord-like, accent-coloured symbolic) |
| 4 | Volume | 1136–1147 | accent, outline speaker |

Inter-widget gaps: 29 / 28 / 26 px. There is **no task list**, no window
buttons, no second clock and no separator widgets in this pill — the pipes seen
next to the CPU/RAM values are text glyphs inside the genmon output (§4).

---

## 8. Workspace dots (pager)

| Property | Value [OBS] |
| --- | --- |
| Count | 5 |
| Diameter | 9–10 px → implemented as `min-width/min-height: 10px` |
| Pitch | 16 px → 10 px dot + 3 px margin on each side |
| Left edge of first dot | 603 (group 603–676 = 74 px, centred on 639.5) |
| Active dot | accent, opaque (#daa4b1 in the pink screenshot) |
| Inactive dots | accent at ≈ 0.40 opacity |
| Vertical placement | centred in the 40 px row (`margin: 15px 3px`) |

---

## 9. Dock

| Property | Reference @1280×1024 [OBS] | Implementation |
| --- | --- | --- |
| Position | bottom, horizontally centred (centre 639.5 = screen centre) | Plank `position=bottom`, `alignment=center` |
| Visible pill | x 490…789 (**300 × 47**), corner radius ≈ 12 px | Plank theme geometry |
| Gap below the pill | 19 px (pill bottom 1004, screen bottom 1023) | theme padding |
| Fill | translucent near-black, fitted alpha **0.64** | theme |
| Icons | 7 launchers, 27–28 px, pitch 38 px, ink y 967…993 | `icon-size=28`, `gap-size=10` |
| Separator | 2 × 26 px light vertical line between launcher 2 and 3 | Plank separator item |
| Running indicator | 4 px dot, 3 px under the icon, colour #a064c4; two dots for two windows | theme |
| Launcher order | terminal · files · separator · Brave · Spotify · VS Code · Steam · Discord | `config/dock/launchers.conf` |

The dock width is *not* scaled by screen width: it is the sum of the icon
pitches, so it stays ≈ 300 px on any monitor, exactly as in the photograph.

Only applications actually present on the machine are pinned (no package is
installed for the dock), so a fresh install shows the subset that exists and
`--dock-apps` adds the rest.

---

## 10. Elements that are present but not configurable here

| Element | Observation | Decision |
| --- | --- | --- |
| Wallpaper | pink/violet dusk cityscape | not shipped — the installer must never replace the user's wallpaper |
| Desktop clock card | ≈190 × 115 px translucent card, "23:59" in a large font, "2026-12-15" below, placed upper-centre-right | **not reproduced**: it is a separate desktop daemon (Conky-like), i.e. an extra package and autostart entry that is outside the panel/dock scope and would have to be installed on the target machine. Measurements are recorded here so it can be added deliberately later. |
| Terminal contents (fastfetch, cava) | running applications | not configuration |
| Tray icon | application-provided (Discord-like) | system-dependent; the tray plugin is configured, its content is not ours |

---

## 11. What cannot be determined from the screenshots

1. **Exact hex values.** JPEG chroma subsampling shifts thin strokes: text
   peaks (205,189,193) instead of an exact `#cdd6f4`, accents within ±3 %.
   All colours in this document are measured values, not the theme author's
   literals.
2. **Glyph codepoints.** Ink shapes are 10–14 px tall; several Nerd Font
   codepoints share a shape at that size. The chosen codepoints reproduce the
   shape, but the author's exact codepoints are unknown.
3. **Hover / pressed / open states.** No screenshot shows the pointer over a
   widget; the hover tints in `gtk.css.in` are therefore a **design decision**
   consistent with the palette, not a measurement.
4. **Plank theme internals.** The pill's 19 px bottom offset, its 12 px radius
   and the #a064c4 indicator colour are produced *inside* Plank's theme and
   cannot be set through `gsettings`. `theme=Matte` is the closest built-in
   match for the measured fill (alpha 0.64, no border, uniform radius).
5. **Application-level details** (window decorations, titlebar height) belong
   to the xfwm4/GTK theme, not to this rice, and were not measured in detail.
6. **Whether the temperature is weather or a hardware sensor.** The value
   (13,0 °C) suits a winter weather reading; the widget is implemented as a
   weather genmon with an opt-in location, and prints a placeholder when no
   location is configured.

---

## 12. Verification that needs the real machine

The sandbox has no X server, no `xfce4-panel` and no `xfconfd`, so the
following are **manual** checks on the CachyOS machine (see
`docs/manual-verification.md` for the full list):

1. `xfce4-panel -q; xfce4-panel &` then screenshot with `xfce4-screenshooter`.
2. Compare against §2/§7: pills spanning x = 162…852, 866…1054, 1068…1758
   (stored centres 507 / 960 / 1413), widths 690 / 186 / 690, top edge 10,
   height 40.
3. Sample a panel pixel over a bright wallpaper area and confirm the fill is
   translucent (the wallpaper must be visible through it).
4. Confirm the corner radius reads as ~6 px and that no accent outline exists.
5. Confirm the pager shows five 10 px dots with a 16 px pitch.
6. Confirm the dock pill floats ≈ 19 px above the bottom edge with 28 px icons.
7. Toggle the wallpaper and confirm the dots/tray icons/clipboard/volume change
   hue while the moon stays #ff6685.
