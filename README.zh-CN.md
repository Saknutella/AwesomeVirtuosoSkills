# AwesomeVirtuosoSkills

[English](README.md) | **简体中文**

> 让 Virtuoso 乖一点的 SKILL 小插件合集 —— 专治各种反人类操作，少点几个弹窗，干活舒服点，发际线留久点 ✨

---

## 工具列表

### Schematic

<details>
<summary><strong>VPWL Visual Editor</strong> — <code>analogLib/vpwl</code> 可视化波形编辑器 (<code>IC25.1</code>)</summary>

<br>

`analogLib/vpwl` 可视化波形编辑器——画布点击/拖拽自动维护 `tvpairs`，内置模拟 IC 参数化预设，并与原生 Raw CDF 同位置无缝双向切换。

- **完整说明与快捷键：** [README](skills/vpwl_visual_editor/README.zh-CN.md)
- **单文件 SKILL：** [`vpwl_visual_editor.il`](skills/vpwl_visual_editor/vpwl_visual_editor.il)

<p>
  <img src="skills/vpwl_visual_editor/assets/xo_startup_dark.png" width="600" alt="VPWL Visual Editor">
</p>

</details>

---

## 快速使用

在 Virtuoso CIW 或 `~/.cdsinit` 中直接 `load()` 单个 `.il` 文件，或用 [`loader.il`](loader.il) 一行加载全部已启用工具：
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

---

*仓库结构与新增工具约定：[CONTRIBUTING.zh-CN.md](CONTRIBUTING.zh-CN.md)*
