# VPWL Visual Editor

![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

**English** | [简体中文](README.zh-CN.md)

A **single-file, drop-in** visual waveform editor for Cadence Virtuoso's `analogLib/vpwl`, replacing manual `Number of pairs of points` (`tvpairs`) counting and tedious row-by-row `Time N` / `Voltage N` entry.

| Dark Mode: Compact Canvas + Live `XO Startup` Modifiers | Light Mode: Expanded Table + Spectre Overlays + Variables |
| :---: | :---: |
| ![XO Startup Dark](assets/xo_startup_dark.png) | ![Overlays Light](assets/overlays_light.png) |

---

## Quick Start

Load in Virtuoso CIW (or add to `~/.cdsinit`):
```lisp
load("/path/to/AwesomeVirtuosoSkills/skills/vpwl_visual_editor/vpwl_visual_editor.il")
```

- **Open**: Select any `analogLib/vpwl` instance in a schematic and press **`q`**, or use the top **`VPWL Editor`** menu (appended non-destructively alongside Calibre; pressing `q` on non-`vpwl` objects still invokes stock `Edit Object Properties`).
- **Bidirectional Raw CDF Switching**:
  - Click **`Raw CDF...`** at the top-right of the Visual Editor → validates, auto-applies, closes the visual window, and opens stock `Edit Object Properties` at the **exact same screen position**.
  - Click **`Visual PWL Editor...`** injected at the top-right of `Edit Object Properties` → auto-applies and closes the stock form, then reopens the Visual Editor in-place (100% in-memory injection; never touches `data.dm` on disk).
- **Uninstall**: Run `vpwlVisUninstall()` in CIW to restore stock `<Key>q`, menus, and CDF `formInitProc`.

---

## Highlights

### 1. Direct Manipulation & Safety Guards
- **Automatic `tvpairs` (1–50)**: Dynamically updates point count on add/delete and cleans stale `t(N+1)..t50` / `v(N+1)..v50` DB properties when shrinking.
- **Monotonicity Checks & Auto-Ripple**:
  - Raising a point's time past its right neighbor in the table or inline `t:` box automatically shifts subsequent points forward by `Δt` (preserving pulse widths & edges; single-step `Ctrl+Z` undo).
  - Canvas clicks/drags clamp to `t >= 0` and neighbor time limits (hold `Ctrl` while dragging to ripple-shift later points).
  - Pre-existing non-monotonic `vpwl` instances render offending segments in bold red dashed lines with tinted rows, 1-click **`Auto-Shift` / `Sort t`**, and an **`Apply` / `OK`** safety lock until fixed.
- **Symbolic Expression Preservation**: Design variables & expressions (`vdd`, `t_rise`, etc.) are preserved verbatim and rendered as staggered cyan/blue diamond badges.
- **Live Spectre Overlays**: Expand `Points ▸` to edit the synchronized table and Spectre modifiers (`td`, `vo`, `scale`, `stretch`, `pwlperiod`, `twidth`, `edgetype`, `vdc`) with live `halfsine`, periodic repeat, and orange effective-output overlays.
- **Native Look & Portability**: Auto-detects IC25.1 Dark / Light themes; works seamlessly on native X11 (RDP / VNC / Xorg) and Xwayland with zero window-switch drift.

### 2. Canvas Shortcuts

| Action | Behavior |
|---|---|
| Left-click empty plot / segment `+` handle | Insert point chronologically & drag immediately |
| Left-drag vertex | Move point (`Shift`: axis lock / `Alt`: bypass snap / `Ctrl`: ripple-shift later points) |
| Right-click vertex / `Delete` | Delete point (keeps ≥ 1 point) |
| Hover X or Y axis + `Ctrl + Wheel` (or `Wheel`) | Zoom X time scale or Y voltage scale independently |
| Plot `Wheel` / `Ctrl+Wheel` / `Shift+Wheel` | Zoom both / X-only / Y-only around cursor |
| Middle-drag (or `Space` + Left-drag) | Pan view |
| Double-click empty plot / `F` | Auto-fit waveform |
| Arrow keys / `Shift + Arrow` | Nudge selected point (1× / 10× grid step) |
| `Ctrl + Z` / `Ctrl + Y` | Undo / Redo (points, `edgetype`, and preset modifiers) |

### 3. Seven Parametric Analog/Mixed-Signal Presets (`Preset ▾`)

Selecting any preset opens a compact contextual modifier bar right above the canvas (press `Enter` or blur to regenerate live, hide with `×`, reopen with `⚙`; always stays within `vpwl`'s 50-pair cap):

| Preset | `edgetype` | Live Modifiers | Typical Use Case |
|---|---|---|---|
| **XO Startup (Growing Sine)** | `halfsine` | `Freq`, `Cycles`, `V0`, `Vmax`, `Slope`, `DC` | Crystal oscillator startup envelope & amplitude detection |
| **Power-On / Brown-Out** | `linear` | `VDD`, `Tramp`, `Thold`, `DipV`, `Tdip`, `Tedge` | POR / LDO / Bandgap ramp-up & brown-out recovery |
| **Damped Ringing (LC)** | `halfsine` | `Freq`, `Vbase`, `Vpk`, `Damp`, `Cycles`, `T0` | Supply bounce, LC ringing, switching kickback settling |
| **Staircase (Sweep / Hysteresis)** | `linear` | `V0`, `V1`, `Steps`, `Tstep`, `Trise`, `Up / Up-Down` | LDO multi-level load step, comparator hysteresis, DAC/ADC sweep |
| **Bitstream (Digital Pattern)** | `linear` | `Bits`, `Vlo`, `Vhi`, `Tbit`, `Tedge` | Arbitrary serial word / control burst (auto-coalesces equal runs) |
| **Freq Chirp (Sine Sweep)** | `halfsine` | `F0`, `F1`, `Amp`, `DC`, `Cycles` | Transient frequency sweep for PLL / filter bandwidth |
| **Dither (TPDF / LFSR)** | `linear` | `DC`, `Amp`, `Tstep`, `N`, `Seed`, `TPDF / Uniform / LFSR` | Deterministic zero-mean dither for ADC / ΔΣ / Fractional-N PLL |

---

## Requirements & Rebuilding from Source

- **Environment**: Verified on Cadence Virtuoso Studio **IC25.1** (RHEL/Linux). The standalone [`vpwl_visual_editor.il`](vpwl_visual_editor.il) (~70 KB) launches system `/usr/bin/python3` via `ipcBeginProcess` using only system `GTK 3.0` + `Cairo` (no extra `pip` packages, zero runtime temporary files on disk).
- **Rebuild**: After editing [`src/vpwl_host.il`](src/vpwl_host.il) or [`src/vpwl_gui.py`](src/vpwl_gui.py), run inside this directory:
  ```bash
  python3 build_single_file.py
  ```
  to regenerate [`vpwl_visual_editor.il`](vpwl_visual_editor.il) with automated syntax, balanced-paren, and `zlib` round-trip verification.
