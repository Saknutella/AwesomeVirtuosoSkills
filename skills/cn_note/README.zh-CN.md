# CN Note — 外置 TTF 原理图中文注释插件

![compat IC 6.1+ / 23.1 / 25.1+](https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat) ![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

[English](README.md) | **简体中文**

专为 Cadence Virtuoso 原理图编辑器打造的**单文件即载即用、兼容 IC6.1 / IC23.1 / IC25.1+** 纯 SKILL 中文显示插件（**零 IC25.1 专属 API**）。通过非侵入式 `geCreateHilightSet` 矢量覆盖层直接在原理图画布渲染高清外置 TTF/OTF/TTC 中文字体，同时在 OA 数据库中保存干净、可通过 `schCheck` 的 ASCII 回退提示。

| 高清中文矢量渲染 + 原生 UTF-8 GTK3 编辑器 | 未加载插件时的回退视图（`schCheck => (0 0)`） |
| :---: | :---: |
| ![CN Note 总览](assets/cn_note_overview.png) | ![CN Note 回退视图](assets/cn_note_fallback.png) |

---

## 快速开始

推荐通过统一加载器 [`AwesomeVirtuosoSkills/loader.il`](../../loader.il) 加载（提供单一 `AwesomeSkills` 顶栏菜单、实时 `[ON]/[OFF]` 开关，以及与 `VPWL Visual Editor` 共享的 `<Key>q` 调度）：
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
| **放置** | 按 **`Shift+N`**、**`N`** 或 **`Shift+L`** 打开原生 Note 表单，点击顶部 **`CN Note v2 (Chinese)...`** 按钮（自动退出原生命令并拉起 UTF-8 中文编辑器）。 |
| **选中** | 点击中文文字周围的柔和可选边框（`annotate/drawing8`，无此层时自动回退 `text/drawing`）内部或边线，或直接框选（整体 `figGroup` 选中）。 |
| **编辑** | 选中中文注释后按 **`q`** —— 直接打开预填好文本、字体、风格、颜色、字号与方向的 GTK3/Tkinter 中文编辑器；选中其他器件按 `q` 仍执行原生属性编辑（并与 `VPWL Visual Editor` 无缝共存）。 |
| **移动** | 按 **`m`** 或 **`Shift+M`** —— 整体平移注释且不会拉扯变形，覆盖层自动同步。 |
| **复制** | 按 **`c`** —— 完整复制注释与 UTF-8 元数据，覆盖层自动同步。 |
| **删除 / 撤销** | 按 **`Del`** / **`BackSpace`**（零残留孤立图形）及 **`u`** 撤销均自动同步。 |
| **禁用 / 卸载** | 在 `AwesomeSkills -> Manage Skills` 中点击 **`[ON] CN Note`**（或在 CIW 执行 `cnV2Uninstall()`），即可干净移除钩子与覆盖层并恢复原生 ASCII 回退标签。 |

---

## 核心特性

### 1. 跨版本兼容（IC6.1 / IC23.1 / IC25.1+）与团队协作安全
- **零 IC25.1 专属接口**：仅使用核心 `db*` / `ge*` / `hi*` / `ipc*` SKILL API，完全不修改 `fontsOverride*`、`FONTCONFIG_FILE` 或 `.cdsenv`。
- **干净的 OA 数据库结构**：每条注释存为标准 `figGroup`，包含可选边框（`annotate/drawing8`）与隐藏的 ASCII 回退标签（`text/drawing1`，保存无损 `\uXXXX` UTF-8 属性）。
- **无插件安全协作**：在未安装本插件的机器上打开同一原理图，仅显示清晰可读的英文回退提示（`[CNNote] Install cnfont_v2 SKILL to view`），`Check and Save` 保持 **`schCheck => (0 0)`**。
- **回退预览模式**：随时通过 `AwesomeSkills -> CN Note -> Toggle Fallback Preview (No-SKILL View)` 预览无插件同事看到的真实画面。

### 2. 真 UTF-8 中文编辑器（绕过 Virtuoso `LANG=C` 乱码限制）
- Virtuoso 原生 HI 文本框在 `LANG=C` / `LC_ALL=C` 环境下会将粘贴或输入的中文变成 `?` 或空格。
- `CN Note` 内置异步启动的 **GTK3**（首选，自适应暗/亮主题）/ **Tkinter**（自动降级）中文编辑器，完整支持中文输入法、剪贴板粘贴与多行编辑，并通过十六进制 UTF-8 编码无损回传 SKILL（无图形 Python 环境时也可回退至原生 `\uXXXX` 表单）。

### 3. 动态外置 TTF / OTF / TTC 字体支持
- **仓库零大体积字体文件**：加载时自动扫描 `$HOME/.local/share/fonts`、`$HOME/.fonts`、`/usr/share/fonts` 并回退调用 `fc-match :lang=zh-cn` 自动发现系统中文字体（如更纱黑体、思源黑体、文泉驿等）。
- **随时注册自定义字体**：
  ```lisp
  cnV2RegisterFont("my-kai" "/path/to/MyFont.ttf")
  ;; TTC 字体合集可通过 ?ttcIndex 指定子字体（例如 Noto Sans CJK SC 为 2）：
  cnV2RegisterFont("noto-sc" "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc" ?ttcIndex 2)
  ```
- **双渲染风格与完整几何支持**：支持 `stroke`（矢量描边轮廓）与 `solid`（实心填充），6 种常用配色（白/黄/青/绿/品红/红）、全部 9 种对齐方式与 8 种旋转镜像方向（`R0`–`MXR90`）。
- **只读环境友好**：单文件 `cn_note.il` 通过 `zlib9 + base64` 内嵌 `cn_gui.py` 与 `ttf_vectorize.py`，运行时按需原子解压至独立 `/tmp/cn_note_<user>_<hash>/` 目录，不污染 `~/.cache`、用户配置文件或只读仓库目录。

---

## 从拆分源码重新打包

拆分源码位于 `src/`（`cnv2_core.il`、`cnv2_fonts.il`、`cnv2_render.il`、`cnv2_hooks.il`、`cnv2_ui.il`、`cn_gui.py`、`ttf_vectorize.py`）。修改后可一键重新生成单文件成品：

```bash
python3 skills/cn_note/build_single_file.py
```
