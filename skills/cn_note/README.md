# CN Note — External TTF Chinese Schematic Annotations

![compat IC 6.1+ / 23.1 / 25.1+](https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat) ![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

**English** | [简体中文](README.zh-CN.md)

A **single-file, drop-in, pre-IC25.1 compatible** pure-SKILL Chinese annotation plugin for Cadence Virtuoso Schematic Editor (`IC6.1` / `IC23.1` / `IC25.1+`, **zero IC25.1-only APIs**). It renders crisp external TTF/OTF/TTC Chinese typography directly on the schematic canvas via non-intrusive `geCreateHilightSet` vector overlays while storing a clean, `schCheck`-safe ASCII fallback notice in the OA database.

| Vector Chinese Overlays + GTK3 UTF-8 Editor | Stock No-SKILL Fallback View (`schCheck => (0 0)`) |
| :---: | :---: |
| ![CN Note Overview](assets/cn_note_overview.png) | ![CN Note Fallback View](assets/cn_note_fallback.png) |

---

## Quick Start

Load via the unified [`AwesomeVirtuosoSkills/loader.il`](../../loader.il) (recommended — provides the single `AwesomeSkills` top-bar menu, live `[ON]/[OFF]` toggles, and shared `<Key>q` dispatch alongside `VPWL Visual Editor`):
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
| **Place** | Press **`Shift+N`**, **`N`**, or **`Shift+L`** to open Virtuoso's native Note form and click **`CN Note v2 (Chinese)...`** at the top (cleanly exits the native enter-function and launches the UTF-8 GTK3/Tkinter editor). |
| **Select** | Click anywhere inside or on the subtle selectable bounding box (`annotate/drawing8`, auto-fallback `text/drawing`), or box-select (`figGroup` selection). |
| **Edit** | Select a Chinese note and press **`q`** — opens the GTK3/Tkinter UTF-8 editor pre-filled with the note's text, font, style, color, height, justification, and orientation. Pressing `q` on other objects runs stock `Edit Object Properties` (and coexists cleanly with `VPWL Visual Editor`). |
| **Move / Stretch** | Press **`m`** or **`Shift+M`** — moves the note atomically without distorting its bounding box; overlays re-sync automatically. |
| **Copy** | Press **`c`** — clones the note and all UTF-8 metadata cleanly; overlays re-sync automatically. |
| **Delete / Undo** | Press **`Del`** / **`BackSpace`** (zero orphaned shapes or labels) and **`u`** to undo cleanly. |
| **Disable / Uninstall** | Under `AwesomeSkills -> Manage Skills`, click **`[ON] CN Note`** (or run `cnV2Uninstall()` in CIW) to remove all hooks, buttons, and overlays and restore stock ASCII fallback labels. |

---

## Highlights

### 1. Pre-IC25.1 Universal Portability & Zero-SKILL Safety
- **Zero IC25.1-Only APIs**: Uses only core `db*` / `ge*` / `hi*` / `ipc*` SKILL APIs (never touches `fontsOverride*`, `FONTCONFIG_FILE`, or `.cdsenv`). Works on Virtuoso IC6.1, IC23.1, and IC25.1+.
- **100% Clean OA Database**: Each note is stored as a standard `figGroup` containing a subtle selectable bounding box (`annotate/drawing8`) and a hidden ASCII fallback label (`text/drawing1`) carrying lossless UTF-8 `\uXXXX` metadata properties.
- **No-SKILL Collaboration Safe**: Opening the schematic on any machine without this SKILL loaded shows a readable ASCII fallback notice (`[CNNote] Install cnfont_v2 SKILL to view`), keeps the OA database clean, and passes Check-and-Save with **`schCheck => (0 0)`**.
- **Fallback Preview**: Toggle `AwesomeSkills -> CN Note -> Toggle Fallback Preview (No-SKILL View)` anytime to inspect exactly what teammates without the SKILL see.

### 2. True UTF-8 Chinese Editor (Bypasses Virtuoso `LANG=C` Limitation)
- Virtuoso forces `LANG=C` / `LC_ALL=C` in its native HI text widgets, mangling pasted or typed CJK bytes.
- `CN Note` embeds a lightweight **GTK3** (primary, dark/light theme aware) / **Tkinter** (automatic fallback) UTF-8 editor launched asynchronously via `ipcBeginProcess`, with full IME input, clipboard paste, multi-line editing, and hex-safe UTF-8 transport (plus a native Virtuoso `\uXXXX` fallback form if running without Python GUI toolkits).

### 3. Dynamic External TTF / OTF / TTC Typography
- **No giant font binaries committed to git**: On load, `CN Note` auto-discovers CJK fonts from `$HOME/.local/share/fonts`, `$HOME/.fonts`, `/usr/share/fonts`, and `fc-match :lang=zh-cn` (e.g. Sarasa Gothic, Noto Sans CJK, WenQuanYi).
- **Register any custom font at runtime**:
  ```lisp
  cnV2RegisterFont("my-kai" "/path/to/MyFont.ttf")
  ;; For TTC collections, pass ?ttcIndex (e.g. 2 for Simplified Chinese):
  cnV2RegisterFont("noto-sc" "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc" ?ttcIndex 2)
  ```
- **Two Rendering Styles & Full Geometry**:
  - `stroke` (crisp vector outline polylines) and `solid` (filled scanline polygons), across 6 schematic colors (`white`, `yellow`, `cyan`, `green`, `magenta`, `red`), all 9 justifications, and all 8 orientations (`R0`, `R90`, `R180`, `R270`, `MY`, `MYR90`, `MX`, `MXR90`).
- **Single-File Extraction**: `cn_note.il` embeds `cn_gui.py` and `ttf_vectorize.py` (`zlib9 + base64`) and atomically extracts them on demand into a per-user `/tmp/cn_note_<user>_<hash>/` cache — zero writes to `~/.cache`, dotfiles, or read-only repo mounts.

---

## Rebuilding from Split Source

Source modules live in `src/` (`cnv2_core.il`, `cnv2_fonts.il`, `cnv2_render.il`, `cnv2_hooks.il`, `cnv2_ui.il`, `cn_gui.py`, `ttf_vectorize.py`). Rebuild the single-file deliverable after edits:

```bash
python3 skills/cn_note/build_single_file.py
```
