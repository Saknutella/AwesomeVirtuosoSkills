# AwesomeVirtuosoSkills

**English** | [简体中文](README.zh-CN.md)

> A cozy stash of Cadence Virtuoso SKILL plugins to tame clunky UIs, dodge tedious popups, and make daily IC work a whole lot comfier ✨

---

## Quick Start

Load a single standalone `.il` file in Virtuoso CIW or `~/.cdsinit`:
```lisp
load("/path/to/AwesomeVirtuosoSkills/skills/vpwl_visual_editor/vpwl_visual_editor.il")
```
Or edit `enabledSkills` in [`loader.il`](loader.il) to load all enabled plugins in one line:
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

---

## Skills

### 1. [VPWL Visual Editor](skills/vpwl_visual_editor/README.md)

`Schematic / Stimulus` · `IC25.1` · **Single-file:** [`vpwl_visual_editor.il`](skills/vpwl_visual_editor/vpwl_visual_editor.il) · [Full Guide & Shortcuts →](skills/vpwl_visual_editor/README.md)

Interactive visual waveform editor for `analogLib/vpwl` — select a `vpwl` and press **`q`** to click/drag points with automatic `tvpairs` (1–50), axis `Ctrl + Scroll` independent X/Y zoom, monotonicity checks & auto-ripple shift, symbolic variable (`vdd`, `t_rise`) preservation, **7 parametric Analog-IC presets** (`XO Startup`, `Power-On / Brown-Out`, `Damped Ringing`, `Staircase`, `Bitstream`, `Freq Chirp`, `Dither`), IC25.1 Dark/Light auto-adaptation, and zero-drift same-position switching with native `Edit Object Properties` (X11/RDP/VNC & Xwayland).

| Dark Mode: Compact Canvas + `XO Startup` Modifiers | Light Mode: Expanded Table + Spectre Overlays + Variables |
| :---: | :---: |
| ![VPWL Visual Editor Dark](skills/vpwl_visual_editor/assets/xo_startup_dark.png) | ![VPWL Visual Editor Light](skills/vpwl_visual_editor/assets/overlays_light.png) |

---

*For repository layout and conventions on adding new skills, see [CONTRIBUTING.md](CONTRIBUTING.md).*
