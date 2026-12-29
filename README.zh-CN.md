# AwesomeVirtuosoSkills

[English](README.md) | **简体中文**

> 让 Virtuoso 乖一点的 SKILL 小插件合集 —— 专治各种反人类操作，少点几个弹窗，干活舒服点，发际线留久点 ✨

每个工具独立目录，提供**单文件即载即用**的 `.il` 成品脚本（源码与说明一并收录，方便按需取用或顺手魔改）。

---

## Skills 目录

| 工具 | 分类 | 单文件入口 | 用途简介 | 验证版本 |
|---|---|---|---|---|
| **[VPWL Visual Editor](skills/vpwl_visual_editor/README.zh-CN.md)** | Schematic / Stimulus | [`vpwl_visual_editor.il`](skills/vpwl_visual_editor/vpwl_visual_editor.il) | `analogLib/vpwl` 可视化波形编辑器：画布点击/拖拽编辑自动维护 `tvpairs`、内置 7 类模拟 IC 参数化预设、单调性校验与自动顺延、与原生 Raw CDF 同位置双向切换。 | IC25.1 |

---

## 快速使用

### 方式一：按需加载单个工具（推荐）
在 Virtuoso CIW 或 `~/.cdsinit` 中直接加载对应 `.il` 文件：
```lisp
load("/path/to/AwesomeVirtuosoSkills/skills/vpwl_visual_editor/vpwl_visual_editor.il")
```

### 方式二：统一加载全部已启用工具
编辑根目录 [`loader.il`](loader.il) 中的 `enabledSkills` 列表，然后在 CIW 或 `~/.cdsinit` 中执行一行：
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

---

## 工具预览

### 1. VPWL Visual Editor（`analogLib/vpwl` 可视化波形编辑器）

> 详情与完整快捷键说明见 [`skills/vpwl_visual_editor/README.zh-CN.md`](skills/vpwl_visual_editor/README.zh-CN.md)

- 选中原理图中的 `analogLib/vpwl` 按 **`q`** 直接弹出可视化编辑窗口（其他器件不受影响，保留 Calibre 等现有菜单）。
- 支持画布直接加点/拖拽/删点、横竖坐标轴 `Ctrl + 滚轮` 独立缩放、时间超限自动顺延与乱序红线拦截、符号变量（`vdd`、`t_rise`）原样保留。
- 内置 **7 类实用模拟/数模混合 IC 参数化预设**（`XO Startup` 晶振起振、`Power-On / Brown-Out`、`Damped Ringing`、`Staircase`、`Bitstream`、`Freq Chirp`、`Dither TPDF/Uniform/LFSR`），每类均带实时可调参数栏。
- 支持与原生 `Edit Object Properties`（Raw CDF）**同位置双向自动 Apply 切换**，自动适配 IC25.1 暗色/亮色主题，兼容原生 X11（RDP/VNC/Xorg）与 Xwayland。

| 暗色模式：紧凑画布 + 晶振起振参数化预设 | 亮色模式：展开点表 + Spectre 叠加曲线 + 符号变量 |
| :---: | :---: |
| ![VPWL Visual Editor Dark](skills/vpwl_visual_editor/assets/xo_startup_dark.png) | ![VPWL Visual Editor Light](skills/vpwl_visual_editor/assets/overlays_light.png) |

---

## 仓库结构约定

后续新增工具统一遵循如下目录结构，保持仓库整洁、可扩展：

```text
AwesomeVirtuosoSkills/
├── README.md                        # 英文总览与索引
├── README.zh-CN.md                  # 中文总览与索引
├── loader.il                        # 统一加载入口（按列表加载 skills/ 下工具）
└── skills/
    └── <skill_name>/
        ├── README.md                # 英文工具文档
        ├── README.zh-CN.md          # 中文工具文档
        ├── <skill_name>.il          # 可直接 load() 的独立成品 SKILL 文件
        ├── assets/                  # 1–2 张核心界面截图
        └── src/                     # （可选）拆分源码与打包脚本
```
