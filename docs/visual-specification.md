# Visual specification — measured from the reference screenshots

This document is the visual contract of the rice. Everything the installer
draws (panels, typography, colours, widgets, dock) is derived from here, and
every number below is either **read off the pixels** of the five supplied
screenshots or explicitly marked as an **estimate**.

Nothing in this document is a promise that the result *looks* identical on
your screen: that can only be established by looking at the running desktop
(see [manual-verification.md](manual-verification.md)). What it does promise
is that no number is invented. Where the screenshots cannot answer a question,
the question stays open and is listed in §7.

| label | meaning |
| --- | --- |
| **[M]** measured | read directly from the screenshot pixels; reproducible with `tools/measure-reference.py` |
| **[E]** estimate | not measurable from a static capture; a deliberate choice, documented as such |
| **[?]** open | the screenshots cannot answer it; the rice makes a decision and says so |

---

## 1. Source material and method

| property | value |
| --- | --- |
| number of reference captures | 5 (four desktop views, one panel close-up) |
| capture size | **1280 × 1105 px** each, panel close-up 1280 × 360 px **[M]** |
| caption bar | every desktop view ends in a Reddit caption bar; its top edge sits at y ≈ **921 / 940 / 965 / 1004 px** depending on the post layout **[M]** |
| usable desktop area | therefore **1280 px wide, ≈ 1024 px tall, bottom edge cropped** **[?]** |
| target screen | 1920 × 1080 (CachyOS laptop), 16:9 |
| panel row measured | y = 10 … 49 px, height 40 px **[M]** |

**Scaling rule.** Only the horizontal axis has a trustworthy reference (the
capture width is exactly the desktop width). Lengths are therefore expressed
as a fraction of the screen width and re-computed for the real screen
(`scripts/apply-panels.sh`, `config/panel/layout.conf`):

```
Lw = round(460 * W / 1280)      # side pill  = 35.94 % of the width
Cw = round(124 * W / 1280)      # centre pill = 9.69 % of the width
P  = round( 10 * W / 1280)      # pill gap    = 0.78 % of the width (>= 6 px)
x_center = W / 2
x_left   = x_center - Cw/2 - P - Lw/2
x_right  = x_center + Cw/2 + P + Lw/2
y        = 10 + 40/2            # xfconf stores the panel *centre* for p=0
```

Vertical metrics (height 40, top margin 10) are kept **absolute**, because the
reference's vertical scale cannot be verified (§7). At 1920 × 1080 this gives:

| pill | width | % of screen | centre x | xfconf `position` |
| --- | --- | --- | --- | --- |
| left | 690 px | 35.94 % | 507 | `p=0;x=507;y=30` **[M]** |
| centre | 186 px | 9.69 % | 960 | `p=0;x=960;y=30` **[M]** |
| right | 690 px | 35.94 % | 1413 | `p=0;x=1413;y=30` **[M]** |
| gaps | 15 px | 0.78 % | — | — |
| side margins | 162 px | 8.44 % | — | — |

**Reproducing the measurements.** `tools/measure-reference.py` re-runs exactly
the pixel analysis used for this document (panels, glyph boxes, pager dots,
fill alpha, dock items). The screenshots are Reddit content and are not part of
this repository — point the tool at your own copy.

```
tools/measure-reference.py all ~/Pictures/reference-1.jpg
```

---

## 2. Panel geometry

### 2.1 Count and identity

| property | value | label |
| --- | --- | --- |
| number of panels | **3** separate `xfce4-panel` instances (not one panel with separators) | **[M]** |
| panel mode | floating, `position` stored as centre coordinates (`p=0`) | **[M]** |
| background | translucent fill, no outline, no shadow | **[M]** |

Three panels are required because the reference shows three pills with
independent widths and a transparent gap between them. A single panel with
expanding separators would leave the fill continuous.

### 2.2 Height, margins, gaps

| property | at 1280 (reference) | at 1920 | label |
| --- | --- | --- | --- |
| panel height (`size`) | 40 px (rows y = 10 … 49) | 40 px | **[M]** |
| top margin | 10 px | 10 px (absolute) | **[M]** |
| side margins | 108 px (left 108, right 1280 − 1172 = 108) | 162 px | **[M]** |
| gap between pills | 10 px (567→578, 701→712) | 15 px | **[M]** |
| corner radius | **6 px** (inset per row 7,4,3,2,1,1,1,0) | 6 px | **[M]** |
| border | **none** — fill→wallpaper transition is one pixel on every edge | **[M]** |
| shadow | none measurable | **[E]** |

The radius is measured from the fill mask at the pill's top-left corner: the
fill starts 7 px inside on the first row, 4 on the second, 3, 2, 1, 1, 1 and is
flush from row 8 onwards. That curve is a 6 px radius with anti-aliasing.

### 2.3 Widths

| pill | x range at 1280 | width | content |
| --- | --- | --- | --- |
| left | 108 … 567 | 460 px | menu glyph, clock, temperature |
| centre | 578 … 701 | 124 px | five workspace dots |
| right | 712 … 1171 | 460 px | CPU/RAM, clipboard, tray, volume |

The two side pills have **identical** widths (460 px each) and identical side
margins (108 px). That is the strongest geometric signal in the capture: the
layout is symmetric, and the centre pill is centred on the screen (its centre
is 639.5, the screen centre is 640).

### 2.4 Internal padding and content alignment

| pill | first ink | last ink | padding before | padding after | alignment |
| --- | --- | --- | --- | --- | --- |
| left | x = 127 (moon) | x = 340 (`13,0°`) | 19 px | 227 px | **start** (left) |
| centre | x = 603 (dot 1) | x = 676 (dot 5) | 25 px | 25 px | **centred** |
| right | x = 882 (CPU glyph) | x = 1146 (volume) | 170 px | 25 px | **end** (right) |

This is the one property that a "three centred pills" guess gets wrong: the
content of the outer pills is **not** centred. The left pill's widgets start at
the left edge and leave a ~227 px empty tail; the right pill's widgets end at
the right edge and leave a ~170 px empty head.

Implemented with transparent expanding separators, not with alignment flags:

```
left   : separator(empty)  · whiskermenu · clock · genmon(weather)
center : separator(expand) · pager · separator(expand)
right  : separator(expand) · genmon(cpu-ram) · clipman · systray · pulseaudio · separator(empty)
```

The `expand` separator eats the free space, which pins the content of the
centre pill to its middle and the content of the right pill to its right edge.
The measured 19 px / 25 px insets are approximated in `config/gtk/gtk.css.in`
with widget padding (`0 6px` … `0 10px`) plus a 6–8 px margin. Exact per-pixel
padding is **[E]**: glyph side bearings make a 1–3 px difference invisible but
unmeasurable.

### 2.5 Transparency

The panel fill is a single translucent layer: no gradient, no blur, no second
tint. Fitted from two columns with different wallpaper (§4.2): **α ≈ 0.80**
over a near-black base. The GTK selector is `.xfce4-panel.background` with
`background-color: alpha(@panel-bg-color, 0.8)`; `#XfcePanelWindow` adds
`border: none` and `border-radius: 6px` and must **not** declare a
`background-color`: it is an id selector, so it outranks the class rule and a
`transparent` there erases the whole fill (this is what made the first real
installation show a fully transparent panel).

Compositing needs an active compositor; `xfwm4`'s "use compositing" is part of
the required state and is checked by `scripts/verify-desktop.sh`.

---

## 3. Typography

| property | value | label |
| --- | --- | --- |
| family | **FiraCode Nerd Font** (fallback chain: `FiraCode Nerd Font Mono`, `FiraCode NF`, `monospace`) | **[E]** — the glyph shapes are Fira-Code-like (dotted zero, straight-sided `1`), the family name itself is not in the pixels |
| Nerd Font variant | **Mono** (single-width glyphs; the panel is a monospaced row) | **[E]** |
| size | 9 pt ≈ 12 px; measured digit cap height **9 px** → em ≈ 9 / 0.72 ≈ 12.5 px | **[M]** |
| weight | regular (no bold stroke in any glyph) | **[E]** |
| letter spacing | none measurable | **[E]** |
| ink colour | see §4.3 | — |

### 3.1 Glyphs used in the panel

All glyphs come from the Nerd Font Private Use Area, so **the icon font is a
hard dependency**: without `ttf-firacode-nerd` the panel shows boxes.

| widget | glyph | codepoint | ink height | colour |
| --- | --- | --- | --- | --- |
| menu button | nf-md-weather_night (crescent) | `U+F0904` | 14 px | `#ff6685` (exact) |
| clock prefix | nf-fa-calendar | `U+F073` | 11 px | fg |
| clock separator | `\|` (ASCII pipe) | `U+007C` | 12 px | fg |
| temperature | thermometer glyph, then value | (inside `genmon/weather-mon.sh`) | 8 px | fg |
| CPU | nf-oct-cpu | `U+F4BC` | 11 px | fg |
| RAM | nf-cod-chip | `U+EFC5` | 9–12 px | fg |
| CPU/RAM arrow | caret-right | `U+F0DA` (reference: `▸` `U+25B8`; visually equivalent) | small | fg |
| clipboard | themed symbolic icon (clipman) | — | 11 px | accent |
| volume | themed symbolic icon (pulseaudio) | — | 12 px | accent |
| tray | application-provided symbolic icon | — | 16 px | accent where symbolic |

The moon glyph is **larger than the text** (14 px vs 9 px cap height) and pink:
it is a label carrying a Nerd Font character at a raised font size, not an
image. In this rice it is the Whisker Menu button title (`/button-title`),
styled with `font-size: 20px; color: @panel-pink-color`.

### 3.2 Clock typography

The clock is one string, `%d-%m | %H:%M` prefixed by the calendar glyph:

```
15-12 | 23:49
```

Measured in the reference: calendar 10 × 11 px at x 163, `15-12` 32 × 9 px at
x 186, pipe 1 × 12 px at x 229, `23:49` 33 × 9 px at x 241. The pipe is a
full-height ASCII character, taller than the digits — that is why it reads as a
separator. The format is stored in `config/panel/props/clock.tsv`
(`/digital-time-format`) with **two spaces around the pipe**, matching the
measured 12 px and 11 px gaps.

The tooltip and the calendar popup are not visible in any capture; their
content is **[?]** (the rice uses `%Y-%m-%d` and `%A %d %B %Y`).

Numbers are locale-formatted (the temperature shows `13,0°`, i.e. decimal
comma), so the widget respects `LC_NUMERIC` instead of hard-coding a dot.

---

## 4. Colours

### 4.1 Base palette (Catppuccin Mocha)

The rice's palette is Catppuccin Mocha. Only the four rows marked ● are visible
in the reference; the rest is the palette the design language comes from.

| name | hex | used for | in capture |
| --- | --- | --- | --- |
| crust | `#11111b` | — | |
| mantle | `#181825` | — | |
| base | `#1e1e2e` | palette base (replaced by the fitted base below) | ● derived |
| surface0 | `#313244` | hover tint source | |
| overlay0 | `#6c7086` | — | |
| subtext1 | `#bac2de` | — | |
| **text** | `#cdd6f4` | panel foreground | ● |
| lavender | `#b4befe` | — | |
| blue | `#89b4fa` | — | |
| sapphire | `#74c7ec` | — | |
| sky | `#89dceb` | — | |
| teal | `#94e2d5` | — | |
| green | `#a6e3a1` | — | |
| yellow | `#f9e2af` | — | |
| peach | `#fab387` | — | |
| **mauve** | `#cba6f7` | default accent when no wallpaper can be read | |
| **pink** | `#f5c2e7` / fixed `#ff6685` | menu glyph | ● `#ff6685` |
| red | `#f38ba8` | — | |
| maroon | `#eba0ac` | — | |

### 4.2 Panel background

| quantity | value | label |
| --- | --- | --- |
| fill alpha | **0.80** | **[M]** (fit from two columns) |
| base colour | **`#090e15`** (fitted `#080e15` in one image; image compression wobbles ±2) | **[M]** |
| composite on the reference wallpaper | `#0b1727` (left/centre), `#0d1a2a` (right) | **[M]** |
| gradient | none measurable (Δ ≤ 2 per channel top→bottom) | **[M]** |
| default when no wallpaper can be read | `#090e15` (`DEFAULT_BG` in `scripts/wallpaper-colors.py`) | **[E]** |

How the fit works (and how to reproduce it): the wallpaper is sampled just
above the panel in two columns whose backgrounds differ by 15 units, the fill
inside the pill in the same columns differs by 3 →

```
α     = 1 − Δfill / Δwallpaper = 1 − 3/15 = 0.80
base  = (fill − (1 − α)·wallpaper) / α   =  #080e15 … #090e15
```

That base is **not** Catppuccin `base` (`#1e1e2e`). The reference's fill is much
darker than the palette base, so the rice derives it from the wallpaper instead
of using the palette value: darkest hue bin, clamped to HLS lightness ≤ 0.06
and saturation ≤ 0.5 (`scripts/wallpaper-colors.py`).

### 4.3 Foreground and muted ink

| element | colour | label |
| --- | --- | --- |
| clock digits / labels | `alpha(#cdd6f4, 0.8)` → composite ≈ `#a6b0cb`; brightest observed pixel `#b6bfca` | **[M]** consistent, exact ink colour not separable from anti-aliasing |
| inactive workspace dots | `alpha(accent, 0.4)` → observed **`#485972`** | **[M]** |
| active workspace dot | `accent` (α 1.0) → observed **`#a2bbdd`** | **[M]** |
| clipboard / volume / symbolic tray icons | `accent` | **[M]** (observed `#a2bbdd`) |

Solving the inactive dot back through the 0.4 alpha gives
`(72,89,114 − 0.6·(11,23,39)) / 0.4 = #a3bce2`, i.e. **the same colour as the
active dot**. The reference therefore uses one accent colour at two alphas —
not two different colours.

### 4.4 Accent — the dynamic, wallpaper-derived colour

| quantity | value | label |
| --- | --- | --- |
| derivation | dominant chromatic hue of the wallpaper, HLS lightness ≥ 0.75, saturation from the same bin | **[E]**/rule |
| solved from the capture | **`#a3bce2`** (soft sky blue) | **[M]** |
| what the solver produces for that wallpaper | `#a5bcd9` | **[M]** (verified: ran `extract_colors()` on the wallpaper region) |
| menu glyph | fixed `#ff6685` (measured exactly, **not** wallpaper-derived) | **[M]** |
| default accent (no wallpaper) | `#cba6f7` (Catppuccin mauve) | **[E]** |

The agreement between the two independent numbers (`#a3bce2` back-solved from
the dots, `#a5bcd9` produced by the solver) is the strongest evidence that the
reference's accent really is derived from the wallpaper — and that the rice's
derivation rule is the right one.

### 4.5 Borders

There are **no** borders anywhere in the panel: no outline on the pills
(§2.2), no separators between widgets, no focus rings. The only structural
marks are text glyphs (`|` inside the clock and the genmon output) and the
dock's own separator item. `gtk.css` therefore sets `border: none` on every
panel widget and `border-style: none` on the buttons.

### 4.6 Dynamic variables

`config/gtk/gtk.css.in` defines exactly these, and only the first three are
rewritten at runtime by `scripts/wallpaper-colors.py`:

```css
/* rewritten when the wallpaper changes (managed block) */
@define-color panel-accent-color  #a5bcd9;   /* wallpaper hue */
@define-color panel-bg-color      #090e15;   /* fitted base   */
@define-color panel-fg-color      alpha(#cdd6f4, 0.8);

/* derived, static */
@define-color panel-active-color  alpha(@panel-accent-color, 0.25);
@define-color panel-hover-color   alpha(#000000, 0.3);
@define-color panel-pink-color    #ff6685;   /* menu glyph, fixed */
```

`render-css.sh` additionally substitutes the widget ids (`@ID_PAGER@`,
`@ID_SYSTRAY@`, `@ID_CLIPMAN@`) so the selectors match *this* installation;
plugin ids are assigned by xfce4-panel and differ between machines.

The substituted selectors are `#pager-@ID_PAGER@`, `#systray-@ID_SYSTRAY@` and
`#xfce4-clipman-plugin-@ID_CLIPMAN@`: xfce4-panel names a plugin widget
`<module>-<id>` (upstream `libxfce4panel/xfce-panel-plugin.c`,
`g_strdup_printf ("%s-%d", name, id)`). A bare numeric id such as `#6` is not a
valid CSS identifier, and GTK discards a stylesheet that does not parse *as a
whole* — every rule in the file is lost, silently. `render-css.sh` therefore
runs the rendered file through `css_validate()` and refuses to install a file
with a numeric id selector, an unresolved `@ID_…@` marker or unbalanced
braces.

---

## 5. Panel composition

Every widget, its pill, its order and its measured position in the reference.

### 5.1 Left pill (108 … 567)

| # | widget | implementation | measured ink | notes |
| --- | --- | --- | --- | --- |
| 1 | menu glyph | `whiskermenu` with `/button-title` = `U+F0904`, no icon | x 127 … 137, h 14 | opens the application menu, which also carries the session commands — no separate session widget |
| 2 | clock | `clock`, format `@ICON_CALENDAR@  %d-%m  |  %H:%M` | x 163 … 273 | calendar glyph + date + pipe + time |
| 3 | temperature | `genmon` + `genmon/weather-mon.sh` | x 297 … 340 | thermometer glyph + locale value, `13,0°` |

### 5.2 Centre pill (578 … 701)

| # | widget | implementation | measured ink |
| --- | --- | --- | --- |
| 1 | workspace dots | `pager` | 5 dots, x 603 … 676, ⌀ 10 px, pitch 16 px, 4th active |

Nothing else: no clock, no title, no task list. The pill is 124 px wide and the
dot row (74 px) is centred in it with 25 px on each side.

### 5.3 Right pill (712 … 1171)

| # | widget | implementation | measured ink | notes |
| --- | --- | --- | --- | --- |
| 1 | CPU | `genmon` + `cpu-ram-mon.sh` (`U+F4BC`, arrow, `13%`) | x 882 … 942 | refresh 5 s |
| 2 | RAM | same script (`U+EFC5`, arrow, `65%`) | x 965 … 1026 | separated by a `|` glyph inside the script's output, **not** a panel separator |
| 3 | clipboard | `xfce4-clipman-plugin` | x 1056 … 1067 | accent-tinted, scaled 0.75 |
| 4 | status tray | `systray` | x 1095 … 1110 | single symbolic icon in the capture |
| 5 | volume | `pulseaudio` | x 1136 … 1146 | accent-tinted symbolic icon |

### 5.4 What the reference does **not** contain

* no task list (`tasklist` would add window buttons — absent in all captures),
* no second clock or calendar widget,
* no generic monitor other than CPU/RAM (right) and temperature (left),
* no separator widgets anywhere (all pipes are text),
* no notification area entries other than the single tray icon,
* no panel shadow, border or gradient.

---

## 6. Dock

| property | value | label |
| --- | --- | --- |
| implementation | **Plank Reloaded** (upstream `zquestz/plank-reloaded`; binary name `plank`) | **[E]** — the capture cannot name the dock; Plank is the dock whose theming matches, and the floating-pill look plus the second dock are Reloaded features |
| position | bottom | **[M]** (items sit on the bottom edge, centred) |
| alignment | centre — items span 275 px around the screen centre (640) | **[M]** |
| item count | **7** items (configured as 6 launchers + 1 separator) | **[M]** |
| icon size | **28 px** (`icon-size 28`); ink widths 22–28 px, ink heights 21–34 px | **[M]** |
| item pitch | **38 px** (37–38 px between item origins; 60 px across the separator) | **[M]** |
| separator | after item 2 (terminal, files, │, …) | **[M]** |
| pill width | ≈ 300 px (items 275 px + ~12 px padding each side) | **[E]** |
| pill height | ≈ 47 px | **[E]** — the bottom edge is cropped |
| pill fill | dark, translucent; sampled `(20,32,47)`/`(16,25,39)` over a blue wallpaper | **[M]** |
| fill alpha / base | α ≈ 0.6–0.75, base ≈ `#080910` | **[E]** (fit unstable, wallpaper is non-uniform there) |
| corner radius | ≈ 12 px | **[E]** |
| theme | `Matte` (closest built-in: flat, translucent, no outline) | **[E]** |
| hover magnification | unknown — a still frame cannot show it; `zoom-percent 140` | **[E]** |
| animation timing | unknown; Plank defaults, `zoom-enabled true`, `hide-mode intelligent` | **[E]** |
| distance to the screen edge | **not measurable**: all five captures crop the desktop below the items. The pill's top edge is at y ≈ 960 and the items end at y ≈ 1001, so with a 47 px pill the bottom edge would land at y ≈ 1009 — 15 px above a 1024 px edge *if* the desktop is 4:3 | **[?]** |
| configured float offset | `gap-size 19` (Plank Reloaded only; `--gap-size 0` = flush) | **[E]** deliberate choice |

### 6.1 Launcher roles

The reference contains terminal, files, │, browser, music, editor, gaming,
chat (visually: a terminal, Firefox, Spotify, VS Code, Steam, Discord and a
seventh item). The rice maps those **roles** to whatever is installed
(`config/dock/launchers.conf`), so no unrelated package is dragged in:

```
terminal · files · │ · browser (XDG default) · music · editor · gaming · chat
```

### 6.2 A second, vertical dock exists in the reference

One capture shows a second rounded dock at the **right edge**, vertically
oriented, holding two items (a Discord mark and a flame/Steam-style mark), with
a width of ~40 px and a height of ~145 px **[M]**. It is a second Plank dock
(`dock2`), not a panel — it has the same fill and radius as the bottom dock.

**Not reproduced.** The rice configures `dock1` only. This is a scope
decision: a second dock doubles the uninstall/backup surface for a detail that
does not define the look. Constraint taken from §7.

### 6.3 What the rice does *not* do with the dock

* it never installs classic `plank` silently — `install.sh` installs
  `plank-reloaded` / `plank-reloaded-git` only and refuses to substitute;
* it never installs a competing dock (no `docky`, `latte`, `cairo-dock`);
* it never removes a dock the user already had — `--no-dock` leaves the machine
  untouched;
* `uninstall.sh` restores the recorded pre-install values, including
  `gap-size` and `theme`.

---

## 7. Visual verification — reference versus this implementation

This section is the honest ledger. It was produced by comparing the five
captures with what the scripts actually configure (values in
`config/`, selectors in `config/gtk/gtk.css.in`), **not** by looking at a
running desktop — that step cannot be performed in the build container and is
listed as section C in [validation-report.md](validation-report.md#c-actual-xfcex11-desktop-tests).

### 7.1 Correctly reproduced

| item | evidence |
| --- | --- |
| three pills, 40 px tall, 10 px from the top | geometry template writes `size 40`, `y=10+20`; verified in the mock xfconf store by the test suite |
| symmetric widths and margins (460/124/460, 108 px margins) | `layout.conf` → 35.94 % / 9.69 % / 35.94 %, computed and asserted per screen width |
| 10 px gaps | `RICE_PANEL_GAP 15` at 1920 = 0.78 % of the width |
| 6 px radius, no border | `#XfcePanelWindow { border: none; border-radius: 6px; }` |
| α 0.80 fill over a wallpaper-derived dark base | `.xfce4-panel.background`; `wallpaper-colors.py` derives the base (verified: `#a5bcd9` accent vs `#a3bce2` solved) |
| content alignment start / centre / end | expanding transparent separators, exactly the sequence in §2.4 |
| week-day/date/time format `DD-MM \| HH:MM` with calendar glyph | `props/clock.tsv`, Nerd Font glyph `U+F073` |
| pink crescent menu glyph `#ff6685` | whiskermenu `/button-title` + `#whiskermenu-button label` in `gtk.css` |
| temperature widget with locale-formatted value | `genmon/weather-mon.sh` (comma via `LC_NUMERIC`) |
| CPU + RAM readout with glyph, arrow and `\|` | `genmon/cpu-ram-mon.sh`, `U+F4BC`, `U+EFC5`, `U+F0DA` |
| clipboard, tray, volume in that order, accent-tinted | panel composition + `#ID_CLIPMAN`/`#ID_SYSTRAY`/`#pulseaudio-button` rules |
| five 10 px dots on a 16 px pitch | `#ID_PAGER button { min-width/min-height: 10px; margin: 15px 3px; border-radius: 50px }` |
| active dot = accent, inactive = accent @ 0.4 | `button:checked { background-color: @panel-accent-color }`, `button { alpha(@panel-accent-color, .4) }` |
| dock at the bottom, centred, 7 items, separator after item 2 | `config/dock/gsettings.tsv` + `launchers.conf` (`--separator--`) |
| dock icon size 28, pitch 38 | `icon-size 28`; pitch follows from Plank's padding for that size |

### 7.2 Differences (visible, accepted, explained)

| difference | reference | this rice | why |
| --- | --- | --- | --- |
| dock pill theme | unknown custom theme, radius ≈ 12 px | built-in `Matte`, radius ≈ 8 px | the reference's theme is not shipped with the screenshot; `Matte` is the closest built-in (flat, translucent, no outline). A custom theme is a documented manual step |
| dock hover animation | unknown | Plank default, `zoom-percent 140` | a still capture cannot show magnification or timing |
| clock ink brightness | brightest pixel `#b6bfca` | `#cdd6f4` at α 0.8 → `#a6b0cb` | the exact ink cannot be separated from anti-aliasing; the Catppuccin text colour is the documented intent |
| tray icon | single symbolic icon, accent-tinted | depends on which applications export a tray icon | status-notifier items are drawn by the applications; the CSS can only tint symbolic icons |
| dock item identities | terminal, Firefox, Spotify, VS Code, Steam, Discord, … | roles mapped to installed applications | the rice must not install unrelated packages, so a role stays empty when the application is missing |
| glyph arrow | `▸` (`U+25B8`) | `U+F0DA` (Nerd Font caret) | both are "small right-pointing triangle"; the Nerd Font variant stays in one font |

### 7.3 Missing (present in the reference, not implemented)

| missing item | size in the capture | status |
| --- | --- | --- |
| second, vertical dock on the right edge | ~40 × 145 px, 2 items | **out of scope** — documented in §6.2 with its parameters; can be added by hand as `dock2` |
| (nothing else) | — | all panel widgets, the three pills and the bottom dock are implemented |

### 7.4 Wrong proportions — measured, and what was corrected

These were found while re-measuring for this document and are fixed in the code:

| item | before | reference | now |
| --- | --- | --- | --- |
| workspace count | 4 workspaces → 4 dots | **5 dots** | `config/shortcuts/workspaces.conf`: 5 workspaces, `Super+1..5` / `Super+Shift+1..5` bindings |
| default panel base colour | `#1e1e2e` (Mocha base) | fitted `#090e15` | `DEFAULT_BG` and the initial `@define-color panel-bg-color` |
| documentation of the panel margins | "1280 × 1024 (4:3) desktop" | capture is 1280 × 1105 **including a captions bar**; the desktop is cropped | §1 states the capture size and treats only the width as a scale reference |
| dock float offset | documented as a *measurement* of 19 px | **not measurable** (bottom edge cropped) | documented as a choice; `--gap-size 0` for a flush dock |

### 7.5 Unnecessary elements

Nothing decorative was added:

| candidate | decision |
| --- | --- |
| panel shadow / glow | not in the reference → not added (`box-shadow: none`) |
| gradient fill | no gradient measurable → none |
| border / outline on the pills | absent → `border: none` |
| extra panels (a fourth "quick settings" pill) | absent → not added |
| window-preview popups in the dock | not visible → `previews-enabled false` |
| additional tray applets | none added; the tray shows only what the session exports |
| wallpaper | the reference wallpaper is the author's own — **never replaced** by the installer |

---

## 8. What cannot be determined from the screenshots

Listed so that nobody mistakes silence for agreement:

1. **Vertical scale.** The desktop is cropped below the dock, so there is no
   reference for how the 40 px panel should scale on a 1080p screen. The rice
   keeps it absolute (40 px + 10 px margin).
2. **Dock distance to the screen edge.** Cropped in all five captures (§6).
3. **Hover, focus and checked states.** A still frame shows none of them. The
   rice uses Catppuccin-derived hover/active tints, which is a design choice.
4. **Animation timing.** No timing information exists in a screenshot.
5. **Font family, weight and variant.** Glyph shapes suggest a Fira-Code-style
   mono Nerd Font; the exact family and weight are estimates.
6. **Theme identity** (GTK theme, icon theme, dock theme). The capture shows
   the *result*, not the selected names. `YAMIS` and Catppuccin are the sets
   whose shapes match, and both are documented as required.
7. **The vertical dock's configuration** (which applications, exact offsets) —
   only two icons are visible, both cut off at the right edge.
8. **Whether the panel pills have a slight inner padding difference** between
   left and right (19 px vs 25 px measured) or whether that is glyph bearing.

---

## 9. Appendix — raw measurement record

Capture `reference-1.jpg`, 1280 × 1105 (desktop cropped at y ≈ 1004).

| measurement | pixels |
| --- | --- |
| panel rows | y 10 … 49 (h 40) |
| left pill | x 108 … 567 (w 460) |
| centre pill | x 578 … 701 (w 124) |
| right pill | x 712 … 1171 (w 460) |
| pill gaps | 567→578 (10), 701→712 (10) |
| side margins | 108 left, 108 right |
| radius inset per row | 7, 4, 3, 2, 1, 1, 1, 0 |
| fill (two columns) | `#0b1727` @ x 300, `#0d1a2a` @ x 1160 |
| wallpaper above the panels | `#153c71` @ x 300, `#1e4780` @ x 1160 |
| fitted α / base | 0.80 / `#080e15` |
| moon glyph | x 127 … 137, y 23 … 36, `#ff6685` |
| calendar glyph | x 163 … 172, y 25 … 35 |
| date `15-12` | x 186 … 217, y 25 … 33 (cap 9) |
| pipe | x 229, y 23 … 34 |
| time `23:49` | x 241 … 273, y 25 … 33 (cap 9) |
| thermometer | x 297 … 305, y 27 … 34 |
| temperature `13,0°` | x 312 … 340, y 24 … 34 |
| dots | x 603 … 676, ⌀ 10, pitch 16, active #4 (`#a2bbdd`), inactive `#485972` |
| CPU group | x 882 … 942 (`#a2bbdd`-class ink) |
| RAM group | x 965 … 1026 |
| clipboard | x 1056 … 1067 |
| tray | x 1095 … 1110 |
| volume | x 1136 … 1146 |
| dock items | x 503 … 777 (7 items), pitch 38, separator gap 60 |
| dock pill top edge | y ≈ 960 (radius visible), items y 968 … 1001 |
| second dock | x ≥ 1245 (cut), y 445 … 590, 2 items |

Reproduce any row with `tools/measure-reference.py` (§1).
