# AwesomeVirtuosoSkills

**English** | [简体中文](README.zh-CN.md)

> A cozy stash of Cadence Virtuoso SKILL plugins to tame clunky UIs, dodge tedious popups, and make daily IC work a whole lot comfier ✨

Each tool lives in its own directory and ships as a **single drop-in `.il` file** (readable source & build scripts included for easy hacking).

---

## Skills Index

| Tool | Category | Single-File Entry | Summary | Tested On |
|---|---|---|---|---|
| **[VPWL Visual Editor](skills/vpwl_visual_editor/README.md)** | Schematic / Stimulus | [`vpwl_visual_editor.il`](skills/vpwl_visual_editor/vpwl_visual_editor.il) | Interactive visual waveform editor for `analogLib/vpwl`: click/drag editing with auto `tvpairs`, 7 parametric Analog-IC presets, monotonicity checks & auto-ripple shift, and seamless same-position switching with native Raw CDF. | IC25.1 |

---

## Quick Start

### Option 1: Load a single skill (recommended)
Load any standalone `.il` file directly in Virtuoso CIW or `~/.cdsinit`:
```lisp
load("/path/to/AwesomeVirtuosoSkills/skills/vpwl_visual_editor/vpwl_visual_editor.il")
```

### Option 2: Load all enabled skills at once
Edit `enabledSkills` in [`loader.il`](loader.il), then add one line in CIW or `~/.cdsinit`:
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

---

## Showcase

### 1. VPWL Visual Editor (Interactive `analogLib/vpwl` Waveform Designer)

> Full guide, shortcuts & preset specs: [`skills/vpwl_visual_editor/README.md`](skills/vpwl_visual_editor/README.md)

- Select an `analogLib/vpwl` instance and press **`q`** to launch the visual editor (all other cells keep stock `Edit Object Properties`; existing menus like Calibre stay untouched).
- Click to add, drag at 60 fps, delete with right-click/`Del`, zoom X/Y independently via axis **`Ctrl + Scroll`**, auto-ripple subsequent timestamps on overflow, catch non-monotonic errors before applying, and preserve symbolic design variables (`vdd`, `t_rise`) verbatim.
- Includes **7 practical parametric Analog/Mixed-Signal presets** with live contextual modifier bars (`XO Startup`, `Power-On / Brown-Out`, `Damped Ringing`, `Staircase`, `Bitstream`, `Freq Chirp`, `Dither TPDF/Uniform/LFSR`).
- Bidirectional **Apply & Switch** with Virtuoso's stock `Edit Object Properties` at the **exact same screen position** (zero drift across native X11 / RDP / VNC and Xwayland), plus automatic IC25.1 Dark / Light theme matching.

| Dark Mode: Compact Canvas + Live `XO Startup` Modifiers | Light Mode: Expanded Table + Spectre Overlays + Variables |
| :---: | :---: |
| ![VPWL Visual Editor Dark](skills/vpwl_visual_editor/assets/xo_startup_dark.png) | ![VPWL Visual Editor Light](skills/vpwl_visual_editor/assets/overlays_light.png) |

---

## Repository Convention

New skills follow a consistent per-tool directory layout:

```text
AwesomeVirtuosoSkills/
├── README.md                        # English overview & index
├── README.zh-CN.md                  # Chinese overview & index
├── loader.il                        # Optional unified loader for enabled skills
└── skills/
    └── <skill_name>/
        ├── README.md                # English tool docs
        ├── README.zh-CN.md          # Chinese tool docs
        ├── <skill_name>.il          # Standalone single-file SKILL deliverable
        ├── assets/                  # 1–2 showcase screenshots
        └── src/                     # (Optional) modular source & bundler
```
