# CN Note — Unified Chinese Schematic Annotations (IC25.1+ Native TTF / Pre-IC25.1 Vector Overlay)

![compat IC 6.1+ / 23.1 / 25.1+](https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat) ![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

**English** | [简体中文](README.zh-CN.md)

A **single-file, drop-in, unified dual-engine** pure-SKILL Chinese annotation plugin for Cadence Virtuoso Schematic Editor (`IC6.1+` / `IC23.1` / `IC25.1+`):
- **On IC25.1+ (when ready)**: Automatically enables native TrueType rendering (`graphic.fontsOverride*`, version-guarded and zero dotfile edits) for anti-aliased native OA labels.
- **On Pre-IC25.1 (or fallback)**: Seamlessly renders crisp external TTF/OTF/TTC vector typography via `geCreateHilightSet` overlays inside exact tight selectable bounding boxes (`fg~>bBox == bboxRect~>bBox`), with `schCheck`-safe ASCII fallback notices in the OA database.

| Dual-Engine Native TrueType & Vector Overlays + GTK3 Editor | Stock No-SKILL Fallback View (`schCheck => (0 0)`) |
| :---: | :---: |
| ![CN Note Overview](assets/cn_note_overview.png) | ![CN Note Fallback View](assets/cn_note_fallback.png) |

---

## Quick Start

Load via the unified [`AwesomeVirtuosoSkills/loader.il`](../../loader.il) (recommended — provides the single `AwesomeSkills` top-bar menu, live `[ON]/[OFF]` toggles, native `Help / About` popups, and shared `<Key>q` dispatch alongside `VPWL Visual Editor`):
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

Or load the standalone single-file bundle directly in CIW / `~/.cdsinit`:
```lisp
load("/path/to/AwesomeVirtuosoSkills/skills/cn_note/cn_note.il")
```

---

## Native Cadence Workflow (Zero Clutter)

`CN Note` does **not** add a separate standalone top-bar menu by default — daily operations use native Virtuoso shortcuts directly:

| Action | Native Workflow |
|---|---|
| **Place** | Press **`Shift+N`**, **`N`**, or **`Shift+L`** to open Virtuoso's native Note form and click **`CN Note v2 (Chinese)...`** at the top (cleanly exits the native enter-function and launches the dark-mode UTF-8 GTK3/Tkinter editor). |
| **Select** | Click anywhere inside or on the note (tight native label bbox or subtle `annotate/drawing8` selectable `figGroup` bbox with zero overhang even on 1–4 char text), or drag box-select. |
| **Edit** | Select a Chinese note and press **`q`** — opens the UTF-8 editor pre-filled with text, engine (`auto` / `native` / `overlay`), font, style, color, height, justification, and orientation, supporting seamless **`native <-> overlay`** conversion in place. Pressing `q` on other objects runs stock `Edit Object Properties` (and coexists cleanly with `VPWL Visual Editor`). |
| **Move / Stretch** | Press **`m`** or **`Shift+M`** — moves the note atomically without distorting its bounding box; overlays re-sync automatically. |
| **Copy** | Press **`c`** — clones the note and all UTF-8 metadata cleanly; overlays re-sync automatically. |
| **Delete / Undo** | Press **`Del`** / **`BackSpace`** (zero orphaned shapes or labels) and **`u`** to undo cleanly. |
| **Switch Engine / Disable** | Under `AwesomeSkills -> CN Note -> Settings ▸`, use **`Cycle Render Engine [Auto]`**, **`Native TTF Setup Guide (IC25.1+)...`**, or toggle **`[ON] CN Note`** in `Manage Skills ▸` (or run `cnV2Uninstall()` in CIW). |

---

## Highlights

### 1. Auto Dual-Engine: IC25.1+ Native TrueType + Pre-IC25.1 Vector Overlay
- **Automatic Version & Fontconfig Detection (`Auto` default)**:
  - On **IC25.1+**, all `graphic.fontsOverride*` calls are strictly version-guarded (`cnV2VersionAtLeast(25 1)` + `envIsVal`). On load, `CN Note` generates a temporary 3-line variable-font-rejection `fonts_no_vf.conf` inside `/tmp/cn_note_<user>_<hash>/` (never modifying `~/.config/fontconfig/` or `~/.cdsenv`), discovers single-face CJK PostScript names dynamically (e.g. `Sarasa-UI-SC-Regular` / `Sarasa-UI-SC-Bold`), and enables crisp native TrueType labels automatically when the session is clean.
  - On **IC6.1 / IC23.1** (or if an IC25.1 session started with a variable CJK font active), `Auto` seamlessly falls back to **External TTF Vector Overlay** mode with zero warnings.
- **Per-Note & Global Engine Switching**:
  - Choose **`auto`**, **`native`**, or **`overlay`** per note inside the UTF-8 editor (or cycle globally via `AwesomeSkills -> CN Note -> Settings -> Cycle Render Engine`), and convert existing notes cleanly between `native` and `overlay` via **`q`**.
  - `CN Note` skips double-drawing overlays on `native` notes when IC25.1+ native TrueType is active, and automatically renders vector overlays if a schematic with `native` notes is later opened on pre-IC25.1 Virtuoso!

### 2. Exact Tight Selectable Bounding Boxes & Zero-SKILL Collaboration Safety
- **Zero Selection-Box Overhang**: Overlay notes store a `figGroup` containing a tight selectable outline (`annotate/drawing8`, auto-fallback `text/drawing`) and a hidden ASCII fallback label (`text/drawing1`) fitted strictly inside `bboxRect~>bBox` (`fg~>bBox == bboxRect~>bBox` across all 9 justifications and all 6 orientations, even for 1-char `"中"` or `"AAAA"`).
- **No-SKILL Safe & `schCheck => (0 0)`**: Opening the schematic without this SKILL loaded shows clean readable ASCII fallback notices (`[CNNote] Install cnfont_v2 SKILL to view` or custom per-note fallback text) and passes Check-and-Save with **0 errors and 0 warnings**.
- **Fallback Preview**: Toggle `AwesomeSkills -> CN Note -> Toggle Fallback Preview (No-SKILL View)` anytime to inspect the stock no-SKILL view.

### 3. High-Contrast Dark UTF-8 Editor & Dynamic External TTF Fonts
- **Bypasses Virtuoso `LANG=C` Limitation**: Embeds an async **GTK3** (primary, dark theme with high-contrast popup menus) / **Tkinter** (automatic fallback) UTF-8 editor with full IME input, clipboard paste, multi-line editing, and hex-safe UTF-8 transport (plus a native Virtuoso `\uXXXX` fallback form).
- **Zero Giant Font Binaries in Git**: Auto-discovers CJK fonts from `$HOME/.local/share/fonts`, `$HOME/.fonts`, `/usr/share/fonts`, and `fc-match :lang=zh-cn`. Register any additional TTF/OTF/TTC font anytime:
  ```lisp
  cnV2RegisterFont("my-kai" "/path/to/MyFont.ttf")
  cnV2RegisterFont("noto-sc" "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc" ?ttcIndex 2)
  ```
- **Single-File Extraction**: `cn_note.il` embeds `cn_gui.py` and `ttf_vectorize.py` (`zlib9 + base64`) and atomically extracts them on demand into a per-user `/tmp/cn_note_<user>_<hash>/` cache — zero writes to `~/.cache`, dotfiles, or read-only repo mounts.

---

## Rebuilding from Split Source

Source modules live in `src/` (`cnv2_core.il`, `cnv2_native.il`, `cnv2_fonts.il`, `cnv2_render.il`, `cnv2_hooks.il`, `cnv2_ui.il`, `cn_gui.py`, `ttf_vectorize.py`). Rebuild the single-file deliverable after edits:

```bash
python3 skills/cn_note/build_single_file.py
```
