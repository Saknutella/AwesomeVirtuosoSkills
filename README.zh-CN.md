# AwesomeVirtuosoSkills

[English](README.md) | **简体中文**

> 让 Virtuoso 乖一点的 SKILL 小插件合集 —— 专治各种反人类操作，少点几个弹窗，干活舒服点，发际线留久点 ✨

---

## 工具列表

<details>
<summary><strong>Schematic</strong> &nbsp;<code>1</code></summary>

<br>

<table>
  <tr>
    <td width="340" align="center">
      <a href="skills/vpwl_visual_editor/README.zh-CN.md">
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="skills/vpwl_visual_editor/assets/xo_startup_dark.png">
          <source media="(prefers-color-scheme: light)" srcset="skills/vpwl_visual_editor/assets/overlays_light.png">
          <img src="skills/vpwl_visual_editor/assets/xo_startup_dark.png" width="320" alt="VPWL Visual Editor">
        </picture>
      </a>
    </td>
    <td valign="top">
      <b><a href="skills/vpwl_visual_editor/README.zh-CN.md">VPWL Visual Editor</a></b> &nbsp;<img src="https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat" alt="tested on IC 25.1" align="absmiddle"><br><br>
      <code>analogLib/vpwl</code> &amp; <code>vpwlf</code> 统一可视化波形编辑器——支持 50 点内联 CDF 与无点数上限 <code>.pwl</code> 文件双模式，完整覆盖 14 项 Spectre 参数、7 类模拟 IC 预设与 <code>?</code> 悬停帮助，并与原生 Raw CDF 无缝双向切换。<br><br>
      <a href="skills/vpwl_visual_editor/README.zh-CN.md">详细文档</a> &middot;
      <a href="skills/vpwl_visual_editor/vpwl_visual_editor.il"><code>vpwl_visual_editor.il</code></a>
    </td>
  </tr>
</table>

</details>

<details>
<summary><strong>Layout</strong> &nbsp;<code>0</code></summary>

<br>

*待补充。*

</details>

<details>
<summary><strong>Symbol</strong> &nbsp;<code>0</code></summary>

<br>

*待补充。*

</details>

<details>
<summary><strong>Others</strong> &nbsp;<code>0</code></summary>

<br>

*待补充。*

</details>

---

## 快速使用

在 Virtuoso CIW 或 `~/.cdsinit` 中直接 `load()` 单个 `.il` 文件，或用 [`loader.il`](loader.il) 一行加载全部已启用工具：
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

---

*仓库结构与新增工具约定：[CONTRIBUTING.zh-CN.md](CONTRIBUTING.zh-CN.md)*
