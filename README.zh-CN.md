# AwesomeVirtuosoSkills

[English](README.md) | **简体中文**

> 让 Virtuoso 乖一点的 SKILL 小插件合集 —— 专治各种反人类操作，少点几个弹窗，干活舒服点，发际线留久点 ✨

---

## 工具列表

<details open>
<summary><strong>Schematic</strong> &nbsp;<code>2</code></summary>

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
  <tr>
    <td width="340" align="center">
      <a href="skills/cn_note/README.zh-CN.md">
        <img src="skills/cn_note/assets/cn_note_overview.png" width="320" alt="CN Note">
      </a>
    </td>
    <td valign="top">
      <b><a href="skills/cn_note/README.zh-CN.md">CN Note</a></b> &nbsp;<img src="https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat" alt="compat IC 6.1+ / 23.1 / 25.1+" align="absmiddle"> <img src="https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat" alt="tested on IC 25.1" align="absmiddle"><br><br>
      统一双引擎纯 SKILL 原理图中文注释插件（兼容 IC6.1+ / IC23.1 / IC25.1+）——IC25.1+ 就绪时自动启用原生 TrueType 标签，老版本或未配置环境无缝回退至外置 TTF 矢量覆盖层；支持紧贴可选边框、原生 <code>Shift+N</code>/<code>N</code> 一键跳转与 <code>q</code>/<code>m</code>/<code>c</code>/<code>Del</code>/<code>u</code> 操作、深色真 UTF-8 GTK3/Tkinter 编辑器与零报错 ASCII 回退提示。<br><br>
      <a href="skills/cn_note/README.zh-CN.md">详细文档</a> &middot;
      <a href="skills/cn_note/cn_note.il"><code>cn_note.il</code></a>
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

在 Virtuoso CIW 或 `~/.cdsinit` 中通过统一加载器 [`loader.il`](loader.il) 一行管理全部工具（也可单独 `load()` 任意单文件 `.il`）：
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

### 统一加载器 `loader.il` 特性
- **单一顶栏菜单（`AwesomeSkills`）**：所有已启用插件统一收纳至一个分层下拉菜单（插入在 `Help` 之前，完整保留 `Calibre` 与 PDK 菜单），避免占满原理图菜单栏。
- **实时启停管理（`Manage Skills ▸`）**：支持在会话中随时一键切换单个插件的 `[ON]` / `[OFF]` 状态，也可在加载前预设默认禁用的插件：
  ```lisp
  avsDisabledSkills = '(cn_note)
  load("/path/to/AwesomeVirtuosoSkills/loader.il")
  ```
- **共享 `<Key>q` 快捷键调度**：多插件（`CN Note`、`VPWL Visual Editor` 等）按任意顺序加载或禁停均可安全共享 `q` 快捷键，未命中时自动透传给原生属性编辑。
- **原生 Help / About 弹窗**：点击 `About AwesomeSkills (Help)...` 或各插件内的 `Help / About...` 即可弹出 Cadence 原生快捷键速查卡；执行 `avsUninstall()` 可一键无痕还原。

---

*仓库结构与新增工具约定：[CONTRIBUTING.zh-CN.md](CONTRIBUTING.zh-CN.md)*
