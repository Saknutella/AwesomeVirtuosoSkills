# AwesomeVirtuosoSkills

[English](README.md) | **简体中文**

> 让 Virtuoso 乖一点的 SKILL 小插件合集 —— 专治各种反人类操作，少点几个弹窗，干活舒服点，发际线留久点 ✨

---

## 工具列表

<details open>
<summary><strong>Schematic&amp;Symbols</strong> &nbsp;<code>3</code></summary>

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
        <img src="skills/cn_note/assets/cn_note_overview.png" width="320" alt="CNote">
      </a>
    </td>
    <td valign="top">
      <b><a href="skills/cn_note/README.zh-CN.md">CNote</a></b> &nbsp;<img src="https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat" alt="compat IC 6.1+ / 23.1 / 25.1+" align="absmiddle"> <img src="https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat" alt="tested on IC 25.1" align="absmiddle"><br><br>
      原理图中文注释跨版本自动兼容层插件（兼容 IC6.1+ / IC23.1 / IC25.1+）——统一便携 OA 格式，IC25.1+ 自动启用 8 槽位多字体抗锯齿原生 TrueType（<code>geAddHilightLabel</code> + 自定义 TTF 单条矢量混合回退），老版本自动切换外置 TTF 矢量覆盖层（只读视图同样支持一键实时切换）；未选中零边框 + 选中原生紧贴高亮框、实时黄色无边框跟随鼠标预览、原生 <code>Shift+N</code>/<code>N</code>/<code>q</code>/<code>m</code>/<code>c</code>/<code>Del</code>/<code>u</code> 操作、深色 UTF-8 GTK3/Tkinter 编辑器内置一体化字体与槽位映射管理弹窗，以及零报错 ASCII 回退提示。<br><br>
      <a href="skills/cn_note/README.zh-CN.md">详细文档</a> &middot;
      <a href="skills/cn_note/cn_note.il"><code>cn_note.il</code></a>
    </td>
  </tr>
  <tr>
    <td width="340" align="center">
      <a href="skills/property_plus/README.zh-CN.md">
        <img src="skills/property_plus/assets/property_plus_label.png" width="320" alt="Property+">
      </a>
    </td>
    <td valign="top">
      <b><a href="skills/property_plus/README.zh-CN.md">Property+</a></b> &nbsp;<img src="https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat" alt="compat IC 6.1+ / 23.1 / 25.1+" align="absmiddle"> <img src="https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat" alt="tested on IC 25.1" align="absmiddle"><br><br>
      将 Virtuoso 隐藏的底层属性编辑器（<code>geQuerySelSet()</code>）以 <b>Property+</b> 原生按钮无缝内嵌进原理图/符号 <code>q</code> 属性窗口——一键通过 <code>layer</code>（LPP）重映射文字/图形颜色，自由编辑 <code>orient</code>/<code>xy</code>/<code>mag</code>/<code>labelType</code> 与底层 DB 属性，支持空选直接打开 CellView 属性编辑器及编辑原生 <code>q</code> 无法打开的图形；支持 <b>Property+ ↔ Standard Q</b> 原位零漂移双向切换与双向状态统一同步、同类型多选批量应用（与 <code>Apply To</code> 双向同步，混合类型自动禁用）、老式 2D <code>q</code> 窗口拉宽自适应弹性重排、Edit-In-Place 层级编辑与只读视图零报错，并与 <code>VPWL Visual Editor</code> / <code>CNote</code> 无冲突共存。<br><br>
      <a href="skills/property_plus/README.zh-CN.md">详细文档</a> &middot;
      <a href="skills/property_plus/property_plus.il"><code>property_plus.il</code></a>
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
- **共享 `<Key>q` 快捷键调度**：多插件（`CNote`、`VPWL Visual Editor`、`Property+` 等）按任意顺序加载或禁停均可安全共享 `q` 快捷键，未命中时自动透传给原生属性编辑。
- **原生 Help / About 弹窗**：点击 `About AwesomeSkills (Help)...` 或各插件内的 `Help / About...` 即可弹出 Cadence 原生快捷键速查卡；执行 `avsUninstall()` 可一键无痕还原。

---

*仓库结构与新增工具约定：[CONTRIBUTING.zh-CN.md](CONTRIBUTING.zh-CN.md)*
