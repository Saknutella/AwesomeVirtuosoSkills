# CN Note — 统一双引擎原理图中文注释插件（IC25.1+ 原生 TrueType / 老版本矢量覆盖）

![compat IC 6.1+ / 23.1 / 25.1+](https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat) ![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

[English](README.md) | **简体中文**

专为 Cadence Virtuoso 原理图编辑器打造的**单文件即载即用、统一双引擎**纯 SKILL 中文注释插件（全面兼容 `IC6.1+` / `IC23.1` / `IC25.1+`）：
- **IC25.1+ 环境（就绪时）**：自动检测并启用原生 TrueType 字体映射（严格版本门控，零用户配置文件修改），直接渲染抗锯齿原生 OA 标签。
- **Pre-IC25.1 或回退环境**：无缝回退至外置 TTF/OTF/TTC 矢量覆盖层（`geCreateHilightSet`），配合紧贴文字的可选边框（`fg~>bBox == bboxRect~>bBox`）与 `schCheck` 零报错 ASCII 回退提示。

| 双引擎原生 TrueType & 矢量渲染 + GTK3 编辑器 | 未加载插件时的回退视图（`schCheck => (0 0)`） |
| :---: | :---: |
| ![CN Note 总览](assets/cn_note_overview.png) | ![CN Note 回退视图](assets/cn_note_fallback.png) |

---

## 快速开始

推荐通过统一加载器 [`AwesomeVirtuosoSkills/loader.il`](../../loader.il) 加载（提供单一 `AwesomeSkills` 顶栏菜单、实时 `[ON]/[OFF]` 开关、原生 `Help / About` 弹窗，以及与 `VPWL Visual Editor` 共享的 `<Key>q` 调度）：
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

也可直接在 CIW 或 `~/.cdsinit` 中单独加载单文件成品：
```lisp
load("/path/to/AwesomeVirtuosoSkills/skills/cn_note/cn_note.il")
```

---

## 原生 Cadence 工作流（零顶栏冗余）

`CN Note` 默认**不**在原理图顶栏额外增加独立菜单，所有日常操作无缝融入 Virtuoso 原生快捷键：

| 操作 | 原生交互方式 |
|---|---|
| **放置** | 按 **`Shift+N`**、**`N`** 或 **`Shift+L`** 打开原生 Note 表单，点击顶部 **`CN Note v2 (Chinese)...`** 按钮（自动退出原生命令并拉起深色高对比度 UTF-8 中文编辑器）。 |
| **选中** | 点击文字或紧贴文字的柔和边框（`annotate/drawing8`，无此层自动回退 `text/drawing`），或直接框选——即使 1–4 字符短文本选中框也零外溢。 |
| **编辑** | 选中中文注释后按 **`q`** —— 打开预填好文本、渲染引擎（`auto`/`native`/`overlay`）、字体、风格、颜色、字号与方向的 UTF-8 编辑器，并支持原地 **`native <-> overlay`** 跨引擎切换；选中其他器件按 `q` 仍执行原生属性编辑（与 `VPWL Visual Editor` 无缝共存）。 |
| **移动** | 按 **`m`** 或 **`Shift+M`** —— 整体平移注释且不拉扯变形，覆盖层自动同步。 |
| **复制** | 按 **`c`** —— 完整复制注释与 UTF-8 元数据，覆盖层自动同步。 |
| **删除 / 撤销** | 按 **`Del`** / **`BackSpace`**（零残留孤立图形）及 **`u`** 撤销均自动同步。 |
| **切换引擎 / 禁用** | 在 `AwesomeSkills -> CN Note -> Settings ▸` 中可一键 **`Cycle Render Engine [Auto]`**、查看 **`Native TTF Setup Guide (IC25.1+)...`**，或在 `Manage Skills ▸` 中随时开关 **`[ON] CN Note`**（也可在 CIW 执行 `cnV2Uninstall()`）。 |

---

## 核心特性

### 1. 自动双引擎：IC25.1+ 原生 TrueType + Pre-IC25.1 矢量覆盖层
- **自动版本与 Fontconfig 检测（默认 `Auto`）**：
  - 在 **IC25.1+** 下，所有 `graphic.fontsOverride*` 调用均经过严格版本与 `envIsVal` 门控；加载时自动在 `/tmp/cn_note_<user>_<hash>/` 生成临时 3 行可变字体过滤配置 `fonts_no_vf.conf`（绝不修改 `~/.config/fontconfig/` 或 `~/.cdsenv`），动态发现静态中文字体 PostScript 名称（如 `Sarasa-UI-SC-Regular` / `Sarasa-UI-SC-Bold`），会话干净时自动启用原生 TrueType 标签。
  - 在 **IC6.1 / IC23.1**（或会话启动时已被可变字体污染的 IC25.1 环境）下，`Auto` 自动零警告回退至 **外置 TTF 矢量覆盖模式**。
- **全局与单条引擎自由切换**：
  - 既可在编辑器中逐条指定 `auto` / `native` / `overlay`（支持 `q` 编辑时一键跨引擎无损转换），也可通过 `Settings -> Cycle Render Engine` 全局切换。
  - IC25.1+ 原生就绪时自动跳过 `native` 标签的重复叠加；若将含 `native` 标签的原理图拿到老版本 Virtuoso 打开，仍自动渲染清晰矢量覆盖层！

### 2. 紧贴可选边框与无插件安全协作
- **零外溢精准选中框**：覆盖层注释存为标准 `figGroup`（`annotate/drawing8` 柔和边框 + `text/drawing1` 隐藏占位标签），占位标签自动适配缩放至严格落于边框内部（`fg~>bBox == bboxRect~>bBox`，覆盖全部 9 种对齐 × 6 种方向，短文本 `"AAAA"` / `"中"` 亦严丝合缝）。
- **无插件安全协作与 `schCheck => (0 0)`**：在未加载本插件的机器上打开同一原理图，仅显示清晰可读的 ASCII 回退提示（`[CNNote] Install cnfont_v2 SKILL to view` 或自定义回退文本），`Check and Save` 保持零报错零警告。
- **回退预览模式**：随时通过 `AwesomeSkills -> CN Note -> Toggle Fallback Preview (No-SKILL View)` 预览无插件视图。

### 3. 高对比度深色 UTF-8 编辑器与动态外置字体
- **绕过 Virtuoso `LANG=C` 乱码限制**：内嵌异步 **GTK3**（首选，深色高对比度下拉菜单）/ **Tkinter**（自动降级）中文编辑器，支持中文输入法、剪贴板粘贴与多行编辑，并内置原生 Virtuoso `\uXXXX` 回退表单。
- **仓库零大体积字体文件**：自动扫描 `$HOME/.local/share/fonts`、`$HOME/.fonts`、`/usr/share/fonts` 与 `fc-match :lang=zh-cn`，并支持随时注册自定义 TTF/OTF/TTC 字体：
  ```lisp
  cnV2RegisterFont("my-kai" "/path/to/MyFont.ttf")
  cnV2RegisterFont("noto-sc" "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc" ?ttcIndex 2)
  ```
- **只读环境友好**：单文件 `cn_note.il` 内嵌 `cn_gui.py` 与 `ttf_vectorize.py`（`zlib9 + base64`），运行时按需原子解压至独立 `/tmp/cn_note_<user>_<hash>/` 目录，不污染 `~/.cache`、用户配置文件或只读仓库目录。

---

## 从拆分源码重新打包

拆分源码位于 `src/`（`cnv2_core.il`、`cnv2_native.il`、`cnv2_fonts.il`、`cnv2_render.il`、`cnv2_hooks.il`、`cnv2_ui.il`、`cn_gui.py`、`ttf_vectorize.py`）。修改后可一键重新生成单文件成品：

```bash
python3 skills/cn_note/build_single_file.py
```
