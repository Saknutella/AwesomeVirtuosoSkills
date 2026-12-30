# AwesomeVirtuosoSkills

**English** | [简体中文](README.zh-CN.md)

> A cozy stash of Cadence Virtuoso SKILL plugins to tame clunky UIs, dodge tedious popups, and make daily IC work a whole lot comfier ✨

---

## Skills

<details open>
<summary><strong>Schematic&amp;Symbols</strong> &nbsp;<code>3</code></summary>

<br>

<table>
  <tr>
    <td width="340" align="center">
      <a href="skills/vpwl_visual_editor/README.md">
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="skills/vpwl_visual_editor/assets/xo_startup_dark.png">
          <source media="(prefers-color-scheme: light)" srcset="skills/vpwl_visual_editor/assets/overlays_light.png">
          <img src="skills/vpwl_visual_editor/assets/xo_startup_dark.png" width="320" alt="VPWL Visual Editor">
        </picture>
      </a>
    </td>
    <td valign="top">
      <b><a href="skills/vpwl_visual_editor/README.md">VPWL Visual Editor</a></b> &nbsp;<img src="https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat" alt="tested on IC 25.1" align="absmiddle"><br><br>
      Interactive visual waveform editor for <code>analogLib/vpwl</code> &amp; <code>vpwlf</code> — click/drag curves with auto <code>tvpairs</code> or unlimited <code>.pwl</code> files, 14 Spectre modifiers, 7 parametric analog presets, inline <code>?</code> helpdocs, and seamless Raw CDF switching.<br><br>
      <a href="skills/vpwl_visual_editor/README.md">Docs</a> &middot;
      <a href="skills/vpwl_visual_editor/vpwl_visual_editor.il"><code>vpwl_visual_editor.il</code></a>
    </td>
  </tr>
  <tr>
    <td width="340" align="center">
      <a href="skills/cn_note/README.md">
        <img src="skills/cn_note/assets/cn_note_overview.png" width="320" alt="CNote">
      </a>
    </td>
    <td valign="top">
      <b><a href="skills/cn_note/README.md">CNote</a></b> &nbsp;<img src="https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat" alt="compat IC 6.1+ / 23.1 / 25.1+" align="absmiddle"> <img src="https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat" alt="tested on IC 25.1" align="absmiddle"><br><br>
      Automatic compatibility layer for Chinese schematic notes — one portable OA format that auto-renders as multi-font anti-aliased IC25.1+ native TrueType across 8 configurable OA slots (<code>geAddHilightLabel</code> + per-note hybrid overlay) or pre-IC25.1 external TTF vector overlays (read-only safe, live-toggleable), with borderless unselected notes + native selection highlight, live borderless yellow cursor placement preview, native <code>Shift+N</code>/<code>N</code>/<code>q</code>/<code>m</code>/<code>c</code>/<code>Del</code>/<code>u</code> workflows, dark UTF-8 GTK3/Tkinter editor with unified Font / TTF Slot manager, and <code>schCheck</code>-clean ASCII fallbacks.<br><br>
      <a href="skills/cn_note/README.md">Docs</a> &middot;
      <a href="skills/cn_note/cn_note.il"><code>cn_note.il</code></a>
    </td>
  </tr>
  <tr>
    <td width="340" align="center">
      <a href="skills/property_plus/README.md">
        <img src="skills/property_plus/assets/property_plus_label.png" width="320" alt="Property+">
      </a>
    </td>
    <td valign="top">
      <b><a href="skills/property_plus/README.md">Property+</a></b> &nbsp;<img src="https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat" alt="compat IC 6.1+ / 23.1 / 25.1+" align="absmiddle"> <img src="https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat" alt="tested on IC 25.1" align="absmiddle"><br><br>
      Embeds Virtuoso's hidden raw property editor (<code>geQuerySelSet()</code>) as a one-click <b>Property+</b> toggle right inside the native Schematic &amp; Symbol <code>q</code> dialog — remap label/shape colors via LPP (<code>layer</code>), tweak <code>orient</code>/<code>xy</code>/<code>mag</code>/<code>labelType</code>/raw DB properties, inspect raw shapes or CellView properties on empty selection, and toggle back to <b>Standard Q</b> in-place with unified state synchronization, homogeneous multi-select batch apply (synced with <code>Apply To</code>), responsive 2D resize reflow for widened <code>q</code> forms, Edit-In-Place &amp; read-only safety, and zero overlap with <code>VPWL Visual Editor</code> or <code>CNote</code>.<br><br>
      <a href="skills/property_plus/README.md">Docs</a> &middot;
      <a href="skills/property_plus/property_plus.il"><code>property_plus.il</code></a>
    </td>
  </tr>
</table>

</details>

<details>
<summary><strong>Layout</strong> &nbsp;<code>0</code></summary>

<br>

*Coming soon.*

</details>

<details>
<summary><strong>Others</strong> &nbsp;<code>0</code></summary>

<br>

*Coming soon.*

</details>

---

## Quick Start

Load the unified collection manager [`loader.il`](loader.il) in Virtuoso CIW or `~/.cdsinit` (or `load()` any single standalone `.il` directly):
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

### Unified `loader.il` Features
- **Single Top-Bar Menu (`AwesomeSkills`)**: Docks all enabled plugins into one clean hierarchical pulldown menu (inserted before `Help`, preserving `Calibre` and PDK menus) instead of cluttering the schematic menu bar.
- **Live Enable / Disable (`Manage Skills ▸`)**: Toggle any plugin `[ON]` / `[OFF]` live in-session, or pre-disable specific skills before loading:
  ```lisp
  avsDisabledSkills = '(cn_note)
  load("/path/to/AwesomeVirtuosoSkills/loader.il")
  ```
- **Shared `<Key>q` Dispatcher**: Coordinates `q` interception cleanly across multiple plugins (`CNote`, `VPWL Visual Editor`, `Property+`, and future tools) in any load/disable order while passing through to stock `Edit Object Properties`.
- **Built-in Native Help Popups**: Open `About AwesomeSkills (Help)...` or any skill's `Help / About...` for concise native Cadence dialog quick-reference cards, or run `avsUninstall()` to restore the stock UI cleanly.

---

*Repo layout & adding new skills: [CONTRIBUTING.md](CONTRIBUTING.md)*
