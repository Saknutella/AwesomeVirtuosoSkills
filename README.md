# AwesomeVirtuosoSkills

**English** | [简体中文](README.zh-CN.md)

> A cozy stash of Cadence Virtuoso SKILL plugins to tame clunky UIs, dodge tedious popups, and make daily IC work a whole lot comfier ✨

---

## Skills

### Schematic

<details>
<summary><strong>VPWL Visual Editor</strong> — Visual waveform editor for <code>analogLib/vpwl</code> (<code>IC25.1</code>)</summary>

<br>

Interactive visual waveform editor for `analogLib/vpwl` — click/drag curves with auto `tvpairs`, parametric analog presets, and seamless same-position Raw CDF switching.

- **Docs & Shortcuts:** [README](skills/vpwl_visual_editor/README.md)
- **Single-file SKILL:** [`vpwl_visual_editor.il`](skills/vpwl_visual_editor/vpwl_visual_editor.il)

<p>
  <img src="skills/vpwl_visual_editor/assets/xo_startup_dark.png" width="600" alt="VPWL Visual Editor">
</p>

</details>

---

## Quick Start

Load any standalone `.il` directly in Virtuoso CIW or `~/.cdsinit`, or load all enabled plugins via [`loader.il`](loader.il):
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

---

*Repo layout & adding new skills: [CONTRIBUTING.md](CONTRIBUTING.md)*
