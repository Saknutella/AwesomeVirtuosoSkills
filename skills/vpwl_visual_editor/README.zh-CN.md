# VPWL Visual Editor

![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

[English](README.md) | **简体中文**

为 Cadence Virtuoso 中的 `analogLib/vpwl` 提供**单文件即载即用**的可视化波形编辑器，告别手动填写点数（`Number of pairs of points` / `tvpairs`）和逐行输入 `Time N` / `Voltage N` 的繁琐体验。

| 暗色模式：紧凑画布 + `XO Startup` 实时参数栏与 `?` 悬停帮助 | 亮色模式：14 项 Spectre 参数（`nrc`/`rms`）与亮色 `?` 帮助卡片 |
| :---: | :---: |
| ![XO Startup Dark](assets/xo_startup_dark.png) | ![Overlays Light](assets/overlays_light.png) |

---

## 快速开始

在 Virtuoso CIW 中执行（或写入 `~/.cdsinit`）：
```lisp
load("/path/to/AwesomeVirtuosoSkills/skills/vpwl_visual_editor/vpwl_visual_editor.il")
```

- **打开**：在原理图中选中 `analogLib/vpwl` 实例并按 **`q`**，或点击原理图顶部菜单 **`VPWL Editor`**（非破坏性追加，不影响 Calibre 等现有菜单；非 `vpwl` 器件按 `q` 仍走原生 `Edit Object Properties`）。
- **与原生 Raw CDF 双向切换**：
  - 点击可视化窗口右上角 **`Raw CDF...`** → 自动校验并 `Apply` 后关闭当前窗口，在**同一屏幕位置**打开原生 `Edit Object Properties`；
  - 点击原生 `Edit Object Properties` 右上角注入的 **`Visual PWL Editor...`** → 自动 `Apply` 并关闭原生表单，在**同一屏幕位置**切回可视化窗口（纯内存注入，不修改磁盘 `data.dm`）。
- **卸载还原**：在 CIW 中执行 `vpwlVisUninstall()` 即可恢复原生 `q` 绑定、菜单与表单初始化回调。

---

## 核心功能

### 1. 直接交互与防呆校验
- **自动维护 `tvpairs`（1–50）**：加点/删点自动更新点数，缩减点数时自动清理多余 `t(N+1)..t50` / `v(N+1)..v50` 属性避免残留。
- **单调时间校验与自动顺延**：
  - 在表格或行内 `t:` 框中把某点时间改大并超过后一点时，自动将后续点按 `Δt` 整体向后顺延（保留脉宽与边沿，`Ctrl+Z` 一键撤销）；
  - 画布点击/拖拽默认限制 `t >= 0` 且受前后邻点时间边界约束（按住 `Ctrl` 拖拽可联动顺延）；
  - 读入已有乱序 `vpwl` 时以红色虚线与红底行高亮报错，提供一键 **`Auto-Shift` / `Sort t`**，修复前阻止 `Apply` / `OK` 写入脏数据。
- **符号表达式与高精度兼容**：原样保留设计变量与 CEL 表达式（如 `vdd`、`t_rise`、`max(t1, t2)`、`pPar(...)`）及完整 Cadence SI 单位后缀（`y..Y`、`c`、`%`），内建浮点 ULP 容差（避免 `0.1m` 与 `100u` 误判），画布上以青/蓝菱形徽标错位展示。
- **14 项 Spectre PWL/RF 参数全量同步与实时叠加预览**：展开 `Points ▸` 抽屉可编辑点表与全部 14 项 Spectre PWL/RF 修饰参数——`td`、`vo`、`scale`、`stretch`、`pwlperiod`、`twidth`、`edgetype`、`vdc`，以及 **`abstime`**（绝对时间 / 相对 `Δt` 累积编辑模式）、**`rms`**（目标 RMS 有效值缩放预览）、**`fundname`**、**`pwlfilter`**（`none`/`nrc` 余弦滤波）及条件参数 **`rolloff` / `pwlbandwidth`**，实时渲染 `halfsine` 平滑曲线、`pwlperiod`/`twidth` 周期回绕与橙色有效输出曲线；其余 AC/XF/PAC/Noise/Temp 参数 100% 原样保留。
- **内置 `?` 悬停帮助卡片**：鼠标在任意 **`?`** 图标（顶部、7 类预设及参数项、点表及全部 14 项 Spectre 参数）上停留约 0.5 秒即可弹出暗/亮色主题帮助卡片（不抢焦点、自动防出界）。
- **原生外观与跨平台**：自动检测 IC25.1 暗色/亮色主题；兼容原生 X11（RDP / VNC / Xorg）与 Xwayland，切换窗口零漂移。

### 2. 画布快捷键一览

| 操作 | 作用 |
|---|---|
| 左键点击空白 / 线段中点 `+` | 按时间顺序插入新点并可直接拖动 |
| 左键拖拽节点 | 移动点（`Shift` 锁轴 / `Alt` 取消吸附 / `Ctrl` 联动顺延后续点） |
| 右键点击节点 / `Delete` | 删除节点（至少保留 1 点） |
| 悬停横轴/纵轴 + `Ctrl + 滚轮`（或滚轮） | 独立缩放 X 轴时间刻度或 Y 轴电压刻度 |
| 画布内滚轮 / `Ctrl+滚轮` / `Shift+滚轮` | 等比缩放 / 仅缩 X / 仅缩 Y |
| 中键拖拽（或 `Space` + 左键拖拽） | 平移视图 |
| 双击空白 / `F` | 自动适配全波形视野（Fit） |
| 方向键 / `Shift + 方向键` | 步进微调选中点（1× / 10×） |
| `Ctrl + Z` / `Ctrl + Y` | 撤销 / 重做（同步还原点集、`edgetype` 与预设参数） |

### 3. 7 类工程级参数化预设（`Preset ▾`）

选中任意预设后，画布上方会弹出专属实时参数栏（回车或失焦即重生成，点 `×` 隐藏后可通过 `⚙` 重新打开，点数全程自动控制在 50 对以内）：

| 预设 | `edgetype` | 实时可调参数 | 常见用途 |
|---|---|---|---|
| **XO Startup (Growing Sine)** | `halfsine` | `Freq`, `Cycles`, `V0`, `Vmax`, `Slope`, `DC` | 晶振起振包络与幅值检测仿真 |
| **Power-On / Brown-Out** | `linear` | `VDD`, `Tramp`, `Thold`, `DipV`, `Tdip`, `Tedge` | POR / LDO / Bandgap 上电与电源跌落恢复 |
| **Damped Ringing (LC)** | `halfsine` | `Freq`, `Vbase`, `Vpk`, `Damp`, `Cycles`, `T0` | 电源反弹、LC 振铃、开关反冲建立 |
| **Staircase (Sweep / Hysteresis)** | `linear` | `V0`, `V1`, `Steps`, `Tstep`, `Trise`, `Up / Up-Down` | LDO 多级负载阶跃、比较器滞回、DAC/ADC 扫描 |
| **Bitstream (Digital Pattern)** | `linear` | `Bits`, `Vlo`, `Vhi`, `Tbit`, `Tedge` | 任意串行控制字/脉冲码流（自动合并连续同位） |
| **Freq Chirp (Sine Sweep)** | `halfsine` | `F0`, `F1`, `Amp`, `DC`, `Cycles` | 瞬态扫频正弦激励（PLL / 滤波器带宽） |
| **Dither (TPDF / LFSR)** | `linear` | `DC`, `Amp`, `Tstep`, `N`, `Seed`, `TPDF / Uniform / LFSR` | 确定性零均值抖动（ADC / ΔΣ / 小数分频 PLL） |

---

## 运行环境与源码构建

- **运行环境**：Cadence Virtuoso Studio **IC25.1**（RHEL/Linux）实测通过；单文件 [`vpwl_visual_editor.il`](vpwl_visual_editor.il)（~88 KB）通过 `ipcBeginProcess` 调用系统自带 `/usr/bin/python3`（仅依赖系统 `GTK 3.0` + `Cairo`，无需 `pip` 安装，运行时不向磁盘写任何临时文件）。
- **从源码重新打包**：修改 [`src/vpwl_host.il`](src/vpwl_host.il) 或 [`src/vpwl_gui.py`](src/vpwl_gui.py) 后，在本目录执行：
  ```bash
  python3 build_single_file.py
  ```
  即可重新生成压缩打包的单文件 [`vpwl_visual_editor.il`](vpwl_visual_editor.il) 并自动完成语法、括号平衡与解压回环校验。
