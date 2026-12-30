# Property+

![compat IC 6.1+ / 23.1 / 25.1+](https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat)
![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

**English** | [简体中文](README.zh-CN.md)

A **single-file, pure-SKILL** productivity plugin that embeds Cadence Virtuoso's hidden low-level property editor (**`geQuerySelSet()`**) right inside the native Schematic & Symbol **`q`** (`Edit Object Properties`) dialog as a clean **`Property+`** button — with seamless **in-place bidirectional switching** (`Property+` ↔ `Standard Q`) and **unified state synchronization**.

| Label Color Remapping (`layer` LPP) & `Standard Q` Toggle | Seamless `Property+` Button in `q` & Instance Raw Attributes |
| :---: | :---: |
| ![Property+ Label Color Remapping](assets/property_plus_label.png) | ![Property+ Instance & Standard Q](assets/property_plus_inst.png) |

---

## Why `Property+`?

Normally, Cadence Virtuoso's **`geQuerySelSet()`** has to be typed manually in the CIW every time you want to inspect or edit low-level OpenAccess attributes that the standard Schematic/Symbol `q` form hides. **`Property+`** brings it straight into your daily `q` workflow:

- **Color-code schematic & symbol notes/labels**: Remap any label's **`layer`** (Layer-Purpose Pair, e.g., `text/drawing` → `hilite/drawing`, `annotate/drawing`, `pin/drawing`, `device/drawing`) right from `q` — `schCheck` stays 100% clean `(0 0)`.
- **Unlock hidden object attributes**: Edit **`orient`** (`R0`/`R90`/`MY`/...), **`xy`**, **`mag`**, **`labelType`** (`normalLabel`/`NLPLabel`/`ILLabel`), **`purpose`**, **`status`**, **`points`**, and raw DB **`Properties`** on labels, instances, pins, wires, and shapes.
- **Edit what stock `q` skips**: Open raw shapes (e.g., `annotate/drawing` rectangles/lines where stock `Edit Object Properties` shows `none`) or click `Property+` with **nothing selected** to open the **CellView Property Editor** (`nlAction="ignore"`, `schType="border"`, `DBUPerUU`, etc.).

---

## Quick Start

Load via the unified **`AwesomeVirtuosoSkills`** loader (recommended — docks into **`AwesomeSkills → Property+`**), or load standalone in Virtuoso CIW / `~/.cdsinit`:

```lisp
;; Unified loader (recommended)
load("/path/to/AwesomeVirtuosoSkills/loader.il")

;; Or standalone single-file load
load("/path/to/AwesomeVirtuosoSkills/skills/property_plus/property_plus.il")
```

### Daily Workflow
1. Select any label, note, instance, wire, pin, or shape in a **Schematic** or **Symbol** window (or select nothing for CellView properties) and press **`q`**.
2. Click **`Property+`** at the top-right of `Edit Object Properties` → switches **in-place** (exact same screen coordinates, no stacked windows) to Cadence's raw Property Editor (`geQuerySelSet()`), automatically syncing all pending edits.
3. Remap `layer` (color), tweak `orient`/`xy`/`mag`/attributes, or add/modify/delete raw DB properties.
4. Click **`OK`** to finish, or click **`Standard Q`** at the top-right of `Property+` to switch back **in-place** to `Edit Object Properties` with all shared and exclusive settings unified.

---

## Key Features

### 1. In-Place Switching & Unified State Sync
- **Zero-Drift Positioning**: Switching `Standard Q` ↔ `Property+` replaces the active dialog at the **exact same `(x, y)` screen position** — no window jumping or stacked popups.
- **Unified Bidirectional State Sync (`Auto-Sync Edits on Switch [ON]`, default)**:
  - **Standard Q → Property+**: Pending edits on shared fields (`Note Text`→`theLabel`, `Height`→`height`, `Font`→`labelFont`, `Justification`→`justify`, `Drafting`→`isDrafted`, `Overbar`→`isOverbar`, `Instance Name`→`Name`, `Library/Cell/View`, CDF parameters, display settings, and user properties) are cleanly applied via Cadence's native validation callbacks before opening `Property+`. Validation errors abort the switch safely without data loss.
  - **Property+ → Standard Q**: Pending edits on shared and exclusive attributes (`layer`/color, `theLabel`, `height`, `font`, `justify`, `orient`, `xy`, `mag`, `Name`, added/modified/deleted DB properties) are cleanly applied before reopening `Standard Q`, including an automatic workaround for Cadence's `Instance Property Editor` `'Name'` attribute rename warning.
  - **Zero-Dirty Untouched Switch**: If you only inspect properties without editing anything, switching uses `hiFormCancel` — leaving `modifiedCounter` untouched.
  - **Optional Non-Commit Mode (`Auto-Sync [OFF]`)**: Cancels the source dialog without writing to the database and transfers common field values directly in memory between both dialogs.

### 2. Responsive 2D Auto-Reflow for Legacy `Edit Object Properties`
- **Fixes Virtuoso's Fixed-Width 2D Form**: Stock `Edit Object Properties` (`schObjPropForm`) is a legacy `twoDForm` with hardcoded 488 px / 518 px coordinates and no `fieldAttachments`, so dragging the window wider normally leaves dead grey space on the right.
- **Proportional & Atomic Edge-to-Edge Reflow (`Auto-Reflow 'q' on Resize [ON]`, default)**: When you drag `Edit Object Properties` wider, `Property+` stretches group frames, proportionally balances description prompt widths vs. input widths (~40%/60% for CDF, ~30%/70% for Basic/User Property with 50/50 Master/Local split, ~18%/82% for Note Text — keeping every row seam razor-sharp across strings, combos, cyclics, and radios), and right-pins the `Display` column and `Property+` button. Updates use a pre-compiled `O(N)` plan wrapped in `hiSetFormBlock` / `hiUpdateFormBlock` + `hiOffsetFields` for **single-frame atomic repaints** (zero row-by-row scan), smooth drag-settle on heavy 100+ field CDF forms, live vertical tracking across `Show: system / user / CDF` toggles, and **0% idle CPU** when closed.

### 3. Full Virtuoso Workflow Safety
- **Homogeneous Multi-Select Batch Apply & `Apply To` Sync**:
  - When **2 or more objects of the exact same type** are selected (e.g., multiple note labels, multiple instances, multiple pins, multiple wires, or multiple shapes of the same kind — strictly distinguishing `pin` vs `inst`, `wireLabel` vs `label`, `wire` vs `line`), `Property+` automatically adds an **`Apply To`** selector (`only current` / `all selected (N)`) in its top bar, **bidirectionally synced** with `Edit Object Properties`'s `Apply To` dropdown.
  - With `all selected (N)` active, clicking **`OK`**, **`Apply`**, or **`Standard Q`** computes the exact before/after delta on the focused object and propagates **only the modified batch-safe attributes** (e.g., label `layer`/color, `height`, `font`, `orient`, `justify`, `isDrafted`, `isOverbar`, `labelType`; shape `layer`; instance `orient`, `purpose`, `status`, pCell `mag`) and added/modified/deleted DB properties to all selected peers — while keeping unique per-object attributes (`xy`, `bBox`, `points`, instance `Name`, untouched labels/CDF values) intact.
  - **Strict Homogeneous Guard**: When **mixed types** are selected (e.g., labels + instances, or pins + instances, or wires + note lines), batch apply is automatically disabled and stays strictly single-object (while still opening a single clean window for object #N, preserving your canvas selection, and navigating right back to object #N on return to `Standard Q`).
- **Edit-In-Place (EIP) & Symbol Views**: Works seamlessly inside hierarchical Edit-In-Place sub-cells (`geSwitch` / `X`) and `schematicSymbol` windows (including `"Symbol"` and `"Symbol XL"` `<Key>q` bindkeys).
- **Read-Only Safe**: Automatically detects read-only cellviews (`mode == "r"`) and switches cleanly with zero `*WARNING*` / `*Error*` messages.
- **Seamless Coexistence**:
  - Registers on the shared `<Key>q` dispatcher at **priority 90** (cleanly after `CNote = 20` and `VPWL Visual Editor = 50`).
  - Automatically detects `Visual PWL Editor...` when editing `analogLib/vpwl`/`vpwlf` Raw CDF and repositions `Property+` neatly underneath with zero overlap.
  - Preserves Calibre, PDK, and all other menus/triggers.

---

## Minimalist Menu (`AwesomeSkills → Property+`)

| Menu Item | Action |
|---|---|
| `Open Property+ (Selected / CellView)` | Opens `geQuerySelSet()` directly for the current selection (or CellView if empty), with the `Standard Q` button injected. |
| `Settings → Auto-Sync Edits on Switch [ON/OFF]` | Toggle automatic apply-and-sync on switch (default `ON`) vs. memory-only shared field transfer (`OFF`). |
| `Settings → Default 'q' Target [Standard Q / Property+]` | Choose whether pressing `q` opens `Standard Q` first (default) or `Property+` directly. |
| `Settings → Auto-Reflow 'q' on Resize [ON/OFF]` | Dynamically stretch legacy 2D `Edit Object Properties` fields/frames when widened (default `ON`). |
| `Settings → Refresh Hooks / Button` | Idempotently re-syncs the injected button and `<Key>q` hook. |
| `Settings → Status...` | Displays current configuration, active hooks, and selection state. |
| `Settings → Disable This Skill` | Cleanly removes all injected buttons, restores `_mapCB`, and unregisters hooks (`Manage Skills [ON]/[OFF]` compatible). |
| `Help / About...` | Opens pure-ASCII native Cadence quick-reference dialog. |

### CIW Commands
- `propPlusOpen()` — Open `Property+` (or switch in-place if `Edit Object Properties` is open).
- `propPlusUninstall()` — Cleanly remove all buttons, hooks, bindkeys, and menus.

---

## Compatibility & Notes

- **Virtuoso Versions**: Pure SKILL (`hiCreateButton`, `hiInsertItemToLayout` with legacy 2D `hiAddField` fallback), pure ASCII native UI text, compatible with **IC6.1+ / IC23.1 / IC25.1+ / IC26.1** in both Dark and Light themes without touching DRM (`drSetPacket`) or persistent dotfiles.
- **Tip on Label Layer Color & `schCheck`**: Non-connectivity display layers such as `hilite/drawing`, `annotate/drawing`, `device/drawing`, and `pin/drawing` remap label colors cleanly with `schCheck => (0 0)`. Avoid remapping plain note text onto `wire/drawing` if the label overlaps a wire net, as Virtuoso treats labels on wire layers as connectivity labels.
