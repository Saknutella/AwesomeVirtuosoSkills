# CNote — Virtuoso 原理图中文注释自动兼容层插件

![compat IC 6.1+ / 23.1 / 25.1+](https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat) ![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

[English](README.md) | **简体中文**

专为 Cadence Virtuoso 原理图编辑器打造的**单文件即载即用、跨版本自动兼容层**纯 SKILL 中文注释插件（全面兼容 `IC6.1+` / `IC23.1` / `IC25.1+`）：
- **统一便携 OA 存储格式（未选中零边框）**：所有注释均以同一便携 `figGroup` 结构保存（二维校准的透明纯空格 `text/drawing` 命中区 + 严丝合缝的隐藏 ASCII 回退标签，`fg~>bBox == hitbox~>bBox`，`schCheck => (0 0)`）：**平时零永久边框、纯净显示中文**，点击或框选时精准浮现 Cadence 原生高亮选中框！
- **IC25.1+ 环境（就绪时）**：自动通过 `geAddHilightLabel` 在全部 **8 个可配置 OA 字体槽位**上渲染抗锯齿多字体 **原生 TrueType**（自动发现 `Sarasa 常规/粗体/半粗`、`思源黑体`、`思源宋体`、`ChillBitmap` 像素字体，支持 **`Manage Fonts / TTF Slots...`** 实时切换，自定义 `.ttf` 自动单条混合回退至矢量覆盖层）—— **零数据库修改，只读原理图同样完美显示**！
- **Pre-IC25.1 或回退环境**：同一份原理图自动切换为 **外置 TTF 矢量覆盖层**（`geAddHilightPath` / `geAddHilightPolygon`），同样零数据库修改、只读安全！
- **一键实时切换**：通过 `AwesomeSkills -> CNote -> Settings -> Render Mode` 可在 `Auto`、`Native TTF (IC25.1+)` 与 `Pre-IC25.1 Vector Overlay` 间实时刷新全部已打开原理图。

| IC25.1+ 抗锯齿原生 TrueType + 紧贴可选边框 + 深色 GTK3 编辑器 | 未加载插件时的回退视图（`schCheck => (0 0)`） |
| :---: | :---: |
| ![CNote 总览](assets/cn_note_overview.png) | ![CNote 回退视图](assets/cn_note_fallback.png) |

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

`CNote` 默认**不**在原理图顶栏额外增加独立菜单，所有日常操作无缝融入 Virtuoso 原生快捷键：

| 操作 | 原生交互方式 |
|---|---|
| **放置** | 按 **`Shift+N`**、**`N`** 或 **`Shift+L`** 打开原生 Note 表单，点击顶部 **`CNote (Chinese / Unicode)...`** 按钮（拉起深色高对比度 UTF-8 中文编辑器，字体下拉按 `原生: <槽位>` 与 `矢量渲染` 1:1 分组对齐，点击 **`字体与映射...`** 即可打开一体化 `原 -> 新` 字体槽位映射弹窗（仅列出原生可用字体、支持 `添加 ttf` 自动去重、`+ New`、`×` 解绑及下方非槽位矢量字体说明），确认后进入**无边框黄色中文跟随鼠标实时预览放置**）。 |
| **选中** | 未选中时画布上仅显示**纯净无边框中文**；点击文字内部或直接框选即可触发 Cadence 原生紧贴选中高亮框（即使 1–4 字符短文本也零外溢）。 |
| **编辑** | 选中中文注释后按 **`q`** —— 打开预填好文本、字体、风格（常规/粗体）、颜色、字号与方向的 UTF-8 编辑器；选中其他器件按 `q` 仍执行原生属性编辑（与 `VPWL Visual Editor` 无缝共存）。 |
| **移动** | 按 **`m`** 或 **`Shift+M`** —— 整体平移注释且不拉扯变形，覆盖层自动同步。 |
| **复制** | 按 **`c`** —— 完整复制注释与 UTF-8 元数据，覆盖层自动同步。 |
| **删除 / 撤销** | 按 **`Del`** / **`BackSpace`**（零残留孤立图形）及 **`u`** 撤销均自动同步。 |
| **渲染模式 / 8 槽位 / 禁用** | 在 `AwesomeSkills -> CNote -> Settings ▸` 中点击 **`Render Mode: Auto [Native TTF]`** 实时切换渲染引擎（支持只读视图），点击 **`Manage Fonts / TTF Slots...`** 实时配置底层 `graphic fontsOverrideMapping`，查看 **`Native TTF Setup Guide (IC25.1+)...`**，或在 `Manage Skills ▸` 中随时开关 **`[ON] CNote`**（也可在 CIW 执行 `cnV2Uninstall()`）。 |

---

## 核心特性

### 1. 跨版本自动兼容层（IC6.1+ / IC23.1 / IC25.1+）
- **同一份原理图，全版本自动适配**：保存一次原理图，**IC25.1+** 同事打开自动看到 `geAddHilightLabel` 渲染的抗锯齿原生 TrueType，**IC6.1 / IC23.1** 同事打开自动看到高清外置 TTF 矢量覆盖层，**未安装插件**的同事看到干净可读的 ASCII 回退提示且 **`schCheck => (0 0)`** —— 全程不修改只读原理图数据库！
- **8 槽位多字体原生 TrueType + 零用户配置侵入**：所有 `graphic.fontsOverride*` 调用均经过严格版本与 `envIsVal` 门控。IC25.1+ 干净会话加载时自动在 `/tmp` 生成临时 `fonts_no_vf.conf`，并通过纯 Python 标准库 `struct` 零依赖解包 `.ttc` 字体集（如 `Noto Sans SC` 思源黑体、`Noto Serif SC` 思源宋体），默认映射至最多 **8 个 OA 字体槽位**（`stick`..`swedish`），并可通过 **`Settings -> Manage Fonts / TTF Slots...`**（`cnV2OpenSlotManager()`）随时实时调整；中途通过「注册 .ttf...」加入的任意自定义字体自动单条混合回退至矢量覆盖层，与原生 TrueType 注释同图无缝共存。
- **双模式样式全对齐**：两种渲染引擎均完整支持 5 种配色（白/绿/黄/青/红）、常规（`stroke`）/ 粗体（`solid`）、多行文本、下划线原样显示（`VDD_1V2` 不误触上划线）、全部 9 种对齐方式与全部方向（`R0`–`MY`）。

### 2. 无边框纯净画布、原生选中框与实时跟随预览
- **平时零边框（`fg~>bBox == hitbox~>bBox`）**：采用二维校准的透明纯空格 OA 标签（`text/drawing`）作为选中命中区，零 DRM/配色修改且 `schCheck => (0 0)`；平时画布无任何多余框线，点击或框选时精准浮现 Cadence 原生高亮选中框（即使 `"AAAA"`、`"中"` 也零外溢）。
- **实时黄色中文跟随预览**：`enterPoint` 放置期间以 10 FPS 流畅跟随光标显示无边框黄色中文预览，鼠标静止零闪烁，左键确认、`Esc` 取消或卸载时毫秒级零残留清除。
- **回退预览模式**：随时通过 `AwesomeSkills -> CNote -> Toggle Fallback Preview (No-SKILL View)` 预览无插件同事看到的真实视图。

### 3. 深色高对比度 UTF-8 编辑器、`/tmp` 自愈解压与外置字体
- **绕过 Virtuoso `LANG=C` 乱码限制**：内嵌异步 **GTK3**（首选，`STYLE_PROVIDER_PRIORITY_USER` 深色 CSS，即使系统强制浅色 `GTK_THEME=Adwaita` 下拉菜单也清晰锐利）/ **Tkinter**（自动降级）中文编辑器，字体下拉框与映射弹窗 1:1 分组对齐，全中文标注 `原生: <槽位>` 与 `矢量渲染` 状态，并内置原生 Virtuoso `\uXXXX` 回退表单。
- **单文件自愈解压**：`cn_note.il` 内嵌 `cn_gui.py` 与 `ttf_vectorize.py`（`zlib9 + base64`），按需原子解压至 `$TMPDIR/cn_note_<user>_<hash>/`（默认 `/tmp/...`），不污染 `~/.cache`、用户配置文件或只读仓库目录；若 `/tmp` 在长会话中被系统定时清理，下次调用自动秒级重新解压自愈。
- **动态外置字体发现**：自动扫描 `$HOME/.local/share/fonts`、`$HOME/.fonts`、`/usr/share/fonts` 与 `fc-match :lang=zh-cn`，仓库零二进制字体文件；可随时注册自定义字体：
  ```lisp
  cnV2RegisterFont("my-kai" "/path/to/MyFont.ttf")
  cnV2RegisterFont("noto-sc" "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc" ?ttcIndex 2)
  ```

---

## 从拆分源码重新打包

拆分源码位于 `src/`（`cnv2_core.il`、`cnv2_native.il`、`cnv2_fonts.il`、`cnv2_render.il`、`cnv2_hooks.il`、`cnv2_ui.il`、`cn_gui.py`、`ttf_vectorize.py`）。修改后可一键重新生成单文件成品：

```bash
python3 skills/cn_note/build_single_file.py
```
