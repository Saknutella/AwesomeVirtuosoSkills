# VPWL Visual Editor

![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

**English** | [简体中文](README.zh-CN.md)

A **single-file, drop-in** unified visual waveform editor for Cadence Virtuoso's **`analogLib/vpwl`** (≤ 50 inline CDF pairs) and **`analogLib/vpwlf`** (unlimited external `.pwl` file pairs), replacing manual `tvpairs` counting, tedious row-by-row entry, and hand-crafted `.pwl` text files.

| Dark Mode: Compact Canvas + `XO Startup` & `?` Helpdoc | Light Mode: 14 Spectre Modifiers (`nrc`/`rms`) & `?` Helpdoc |
| :---: | :---: |
| ![XO Startup Dark](assets/xo_startup_dark.png) | ![Overlays Light](assets/overlays_light.png) |

---

## Quick Start

Load via the unified **`AwesomeVirtuosoSkills`** loader (recommended — docks into **`AwesomeSkills → VPWL Visual Editor`** alongside other plugins), or load standalone in Virtuoso CIW / `~/.cdsinit`:
```lisp
;; Unified loader (recommended)
load("/path/to/AwesomeVirtuosoSkills/loader.il")

;; Or standalone single-file load
load("/path/to/AwesomeVirtuosoSkills/skills/vpwl_visual_editor/vpwl_visual_editor.il")
```

- **Open**: Select any `analogLib/vpwl` **or** `analogLib/vpwlf` instance in a schematic and press **`q`** (pressing `q` on all other objects still invokes stock `Edit Object Properties` or other skills via the shared `<Key>q` dispatcher).
- **Minimalist Menu (`AwesomeSkills → VPWL Visual Editor`)**: Keeps only non-native controls — **`Refresh Hooks / Sync Theme`**, **`Settings`** (`Toggle 'q' Interception [ON/OFF]`, `Theme Mode [Auto / Dark / Light]`, `Status...`, `Disable This Skill`), and Cadence native **`Help / About...`** dialog (`hiDisplayAppDBox`).
- **Bidirectional Raw CDF Switching**:
  - Click **`Raw CDF...`** at the top-right of the Visual Editor → validates, auto-applies (writing CDF props and/or `.pwl` file), closes the visual window, and opens stock `Edit Object Properties` at the **exact same screen position**.
  - Click **`Visual PWL Editor...`** injected at the top-right of `Edit Object Properties` (supported on both `vpwl` and `vpwlf`) → auto-applies and closes the stock form, then reopens the Visual Editor in-place (100% in-memory injection; never touches `data.dm` on disk).
- **Uninstall**: Run `vpwlVisUninstall()` in CIW to restore stock `<Key>q`, menus, and both `vpwl`/`vpwlf` CDF `formInitProc` hooks.

---

## Highlights

### 1. Direct Manipulation & Safety Guards
- **Unified `vpwl` + `vpwlf` Support (Unlimited Points via `.pwl` Files)**:
  - **`vpwl` mode**: Automatically updates `tvpairs` (1–50) on add/delete and cleans stale `t(N+1)..t50` / `v(N+1)..v50` DB properties when shrinking.
  - **`vpwlf` mode**: Displays a contextual `PWL File:` bar (`Browse...` / `Reload` / `?`), pre-fills `<cwd>/<cell>_<inst>.pwl` when default `"pwlFile"` doesn't exist, expands `~` and `$VAR` / `${VAR}`, guards `file_as_var=ON` & ViVA `.vcsv` files, writes Spectre 25.1-compliant 1-pair-per-line `.pwl` files, renders dense curves (100s–5000 pts) smoothly at 60 fps, and performs lossless **file + CDF rollback** on `Revert` / `Cancel` (including unlinking newly created `.pwl` files).
  - Both modes support **`Preset ▾ → Import .pwl... / Export .pwl...`** anytime.
- **Monotonicity Checks, Auto-Ripple & Plain-English Diagnostics**:
  - Raising a point's time past its right neighbor in the table or inline `t:` box automatically shifts subsequent points forward by `Δt` (preserving pulse widths & edges; single-step `Ctrl+Z` undo).
  - Canvas clicks/drags clamp to `t >= 0` and neighbor time limits (hold `Ctrl` while dragging to ripple-shift later points).
  - Out-of-order curves (and duplicate timestamps in `.pwl` files, which Spectre rejects) highlight offending segments in bold red dashed lines with plain-English actionable guidance, 1-click **`Auto-Shift` / `Sort t`**, and an **`Apply` / `OK`** safety lock until fixed.
- **Symbolic Expression & Precision Support**: Design variables & CEL expressions (`vdd`, `t_rise`, `max(t1, t2)`, `pPar(...)`) and full Cadence SI suffixes (`y..Y`, `c`, `%`) are preserved verbatim, with ULP-tolerant time comparisons (`0.1m == 100u`) and staggered cyan/blue diamond badges.
- **Full 14-Modifier Spectre PWL/RF Parity & Live Overlays**: Expand `Points ▸` to edit the synchronized table and all 14 Spectre PWL/RF modifiers — `td`, `vo`, `scale`, `stretch`, `pwlperiod`, `twidth`, `edgetype`, `vdc`, plus **`abstime`** (Absolute vs Relative `Δt` cumulative waveform editing), **`rms`** (live RMS rescaling preview), **`fundname`**, **`pwlfilter`** (`none`/`nrc`), and conditional **`rolloff` / `pwlbandwidth`** — with exact `halfsine`, `pwlperiod`/`twidth` wrap-around, and orange effective-output overlays. Non-PWL AC/XF/PAC/Noise/Temp parameters remain 100% untouched.
- **Built-in `?` Hover Helpdocs**: Hover any **`?`** badge (header, preset bars & inputs, Points, and all 14 Spectre modifiers) for ~0.5 s to show a non-focus-stealing Dark/Light help card clamped safely inside the active monitor.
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

Selecting any preset opens a compact contextual modifier bar right above the canvas (press `Enter` or blur to regenerate live, hide with `×`, reopen with `⚙`; auto-enforces the 50-pair cap in `vpwl` and scales freely up to hundreds of cycles/steps — safety cap 5000 pts — in `vpwlf`):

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

- **Environment**: Verified on Cadence Virtuoso Studio **IC25.1** and **Spectre 25.1** transient simulation (RHEL/Linux). The standalone [`vpwl_visual_editor.il`](vpwl_visual_editor.il) (~110 KB) launches system `/usr/bin/python3` via `ipcBeginProcess` using only system `GTK 3.0` + `Cairo` (no extra `pip` packages, zero runtime temporary files on disk).
- **Rebuild**: After editing [`src/vpwl_host.il`](src/vpwl_host.il) or [`src/vpwl_gui.py`](src/vpwl_gui.py), run inside this directory:
  ```bash
  python3 build_single_file.py
  ```
  to regenerate [`vpwl_visual_editor.il`](vpwl_visual_editor.il) with automated syntax, balanced-paren, and `zlib` round-trip verification.
