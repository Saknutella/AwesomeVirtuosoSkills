# AwesomeVirtuosoSkills

[English](README.md) | **简体中文**

> 让 Virtuoso 乖一点的 SKILL 小插件合集 —— 专治各种反人类操作，少点几个弹窗，干活舒服点，发际线留久点 ✨

---

## 快速使用

在 Virtuoso CIW 或 `~/.cdsinit` 中直接加载单个 `.il` 成品文件：
```lisp
load("/path/to/AwesomeVirtuosoSkills/skills/vpwl_visual_editor/vpwl_visual_editor.il")
```
或编辑 [`loader.il`](loader.il) 中的 `enabledSkills` 列表，一行统一加载全部已启用工具：
```lisp
load("/path/to/AwesomeVirtuosoSkills/loader.il")
```

---

## 工具列表

### 1. [VPWL Visual Editor](skills/vpwl_visual_editor/README.zh-CN.md)

`Schematic / Stimulus` · `IC25.1` · **单文件入口：** [`vpwl_visual_editor.il`](skills/vpwl_visual_editor/vpwl_visual_editor.il) · [完整说明与快捷键 →](skills/vpwl_visual_editor/README.zh-CN.md)

为 `analogLib/vpwl` 打造的可视化波形编辑器——原理图选中 `vpwl` 按 **`q`** 即可点击/拖拽编辑，自动维护 `tvpairs`（1–50）、支持横竖坐标轴 `Ctrl + 滚轮` 独立缩放、单调性校验与时间超限自动顺延、完整保留符号变量（`vdd`、`t_rise`）、内置 **7 类模拟 IC 参数化预设**（`XO Startup`、`Power-On / Brown-Out`、`Damped Ringing`、`Staircase`、`Bitstream`、`Freq Chirp`、`Dither`）、自动适配 IC25.1 暗色/亮色主题，并与原生 `Edit Object Properties` 同位置双向自动 Apply 切换（兼容 X11/RDP/VNC 与 Xwayland）。

| 暗色模式：紧凑画布 + `XO Startup` 实时参数栏 | 亮色模式：展开点表 + Spectre 叠加曲线 + 符号变量 |
| :---: | :---: |
| ![VPWL Visual Editor Dark](skills/vpwl_visual_editor/assets/xo_startup_dark.png) | ![VPWL Visual Editor Light](skills/vpwl_visual_editor/assets/overlays_light.png) |

---

*仓库目录结构与新增 SKILL 工具约定见 [CONTRIBUTING.zh-CN.md](CONTRIBUTING.zh-CN.md)。*
