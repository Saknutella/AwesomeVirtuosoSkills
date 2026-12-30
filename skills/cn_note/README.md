# CN Note — Automatic Compatibility Layer for Virtuoso Chinese Schematic Notes

![compat IC 6.1+ / 23.1 / 25.1+](https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat) ![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

**English** | [简体中文](README.zh-CN.md)

A **single-file, drop-in** pure-SKILL Chinese annotation plugin with an **automatic cross-version compatibility layer** for Cadence Virtuoso Schematic Editor (`IC6.1+` / `IC23.1` / `IC25.1+`):
- **One universal portable OA format**: Every note is stored as a tight selectable `figGroup` (`annotate/drawing8` box + fitted hidden ASCII fallback notice, `fg~>bBox == bboxRect~>bBox`, `schCheck => (0 0)`).
- **On IC25.1+ (when ready)**: Automatically renders every note as crisp, per-note colored, anti-aliased **Native TrueType** via `geAddHilightLabel` — **zero OA mutation, works even on read-only schematics**!
- **On Pre-IC25.1 (or fallback)**: Automatically renders the **exact same schematic notes** as **External TTF Vector Overlays** (`geAddHilightPath` / `geAddHilightPolygon`) — zero OA mutation, read-only safe!
- **Live 1-click mode toggle**: Switch all open schematics instantaneously between `Auto`, `Native TTF (IC25.1+)`, and `Pre-IC25.1 Vector Overlay` via `AwesomeSkills -> CN Note -> Settings -> Render Mode`.

| IC25.1+ Anti-Aliased Native TrueType + Tight Selectable Boxes + Dark GTK3 Editor | Stock No-SKILL Fallback View (`schCheck => (0 0)`) |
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
| **Place** | Press **`Shift+N`**, **`N`**, or **`Shift+L`** to open Virtuoso's native Note form and click **`CN Note v2 (Chinese)...`** at the top (cleanly exits the native enter-function and launches the high-contrast dark UTF-8 GTK3/Tkinter editor). |
| **Select** | Click anywhere inside or on the subtle selectable box (`annotate/drawing8`, auto-fallback `text/drawing`), or drag box-select — zero selection overhang even on 1–4 char text. |
| **Edit** | Select a Chinese note and press **`q`** — opens the UTF-8 editor pre-filled with text, font, style (`Regular`/`Bold`), color, height, justification, and orientation. Pressing `q` on other objects runs stock `Edit Object Properties` (and coexists cleanly with `VPWL Visual Editor`). |
| **Move / Stretch** | Press **`m`** or **`Shift+M`** — moves the note atomically without distorting its bounding box; display re-syncs automatically. |
| **Copy** | Press **`c`** — clones the note and all UTF-8 metadata cleanly; display re-syncs automatically. |
| **Delete / Undo** | Press **`Del`** / **`BackSpace`** (zero orphaned shapes or labels) and **`u`** to undo cleanly. |
| **Switch Render Mode / Disable** | Under `AwesomeSkills -> CN Note -> Settings ▸`, click **`Render Mode: Auto [Native TTF]`** to flip all open schematics live (even read-only!), view **`Native TTF Setup Guide (IC25.1+)...`**, or toggle **`[ON] CN Note`** in `Manage Skills ▸` (or run `cnV2Uninstall()` in CIW). |

---

## Highlights

### 1. Unified Automatic Compatibility Layer (IC6.1+ / IC23.1 / IC25.1+)
- **Zero-Friction Cross-Version Collaboration**: Save a schematic once; teammates on **IC25.1+** automatically get anti-aliased Native TrueType via `geAddHilightLabel`, teammates on **IC6.1 / IC23.1** automatically get crisp External TTF Vector Overlays, and teammates **without the SKILL** see clean ASCII fallback notices with **`schCheck => (0 0)`** — without ever modifying a single OA object on read-only schematics!
- **Zero Dotfile Modifications**: All `graphic.fontsOverride*` calls are strictly version-guarded (`IC25.1+` + `envIsVal`). On clean IC25.1+ sessions, `CN Note` auto-generates a private 3-line variable-font-rejection `fonts_no_vf.conf` in `/tmp` and auto-discovers single-face CJK PostScript names (e.g. `Sarasa-UI-SC-Regular` / `Sarasa-UI-SC-Bold`). If a session started with a variable CJK font active, `Auto` safely falls back to Vector Overlay with zero warnings.
- **Full Per-Note Styling in BOTH Modes**: All 5 schematic colors (`white`, `green`, `yellow`, `cyan`, `red`), Regular (`stroke`) & Bold (`solid`), multi-line text, literal underscores (`VDD_1V2`, zero accidental overbars), all 9 justifications, and all orientations (`R0`–`MY`) work identically in both Native TrueType and Vector Overlay modes.

### 2. Pixel-Exact Tight Selectable Boxes & Fallback Preview
- **Zero Overhang (`fg~>bBox == bboxRect~>bBox`)**: The hidden ASCII fallback label (`text/drawing1`) is automatically fitted strictly inside `bboxRect~>bBox` (`lbl~>height >= 1 DBU`), eliminating wide selection halos on short notes (`"AAAA"`, `"中"`).
- **Fallback Preview**: Toggle `AwesomeSkills -> CN Note -> Toggle Fallback Preview (No-SKILL View)` anytime to inspect exactly what teammates without the SKILL see.

### 3. High-Contrast Dark UTF-8 Editor, Self-Healing `/tmp` Extraction & Custom Fonts
- **Bypasses Virtuoso `LANG=C` Limitation**: Embeds an async **GTK3** (primary, `STYLE_PROVIDER_PRIORITY_USER` dark CSS — crisp white-on-dark popups even under light `GTK_THEME=Adwaita`) / **Tkinter** (automatic fallback) UTF-8 editor with full IME input, clipboard paste, and hex-safe UTF-8 transport (plus a native Virtuoso `\uXXXX` fallback form).
- **Self-Healing Single-File Extraction**: `cn_note.il` embeds `cn_gui.py` and `ttf_vectorize.py` (`zlib9 + base64`) and atomically extracts them into `$TMPDIR/cn_note_<user>_<hash>/` (default `/tmp/...`) — zero writes to `~/.cache`, dotfiles, or read-only repo mounts, and automatically re-extracts on demand if `/tmp` is purged mid-session!
- **Dynamic External TTF / OTF / TTC Discovery**: Auto-discovers system/user CJK fonts (`$HOME/.local/share/fonts`, `$HOME/.fonts`, `/usr/share/fonts`, `fc-match :lang=zh-cn`) with zero binary fonts committed to git. Register any extra font anytime:
  ```lisp
  cnV2RegisterFont("my-kai" "/path/to/MyFont.ttf")
  cnV2RegisterFont("noto-sc" "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc" ?ttcIndex 2)
  ```

---

## Rebuilding from Split Source

Source modules live in `src/` (`cnv2_core.il`, `cnv2_native.il`, `cnv2_fonts.il`, `cnv2_render.il`, `cnv2_hooks.il`, `cnv2_ui.il`, `cn_gui.py`, `ttf_vectorize.py`). Rebuild the single-file deliverable after edits:

```bash
python3 skills/cn_note/build_single_file.py
```
