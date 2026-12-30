# Property+

![compat IC 6.1+ / 23.1 / 25.1+](https://img.shields.io/badge/compat-IC%206.1%2B%20%2F%2023.1%20%2F%2025.1%2B-0969da?style=flat)
![tested on IC 25.1](https://img.shields.io/badge/tested%20on-IC%2025.1-2ea44f?style=flat)

[English](README.md) | **简体中文**

**单文件纯 SKILL** 效率插件：将 Cadence Virtuoso 隐藏的底层属性编辑器（**`geQuerySelSet()`**）以原生 **`Property+`** 按钮无缝内嵌进原理图/符号的 **`q`**（`Edit Object Properties`）属性窗口中，支持 **原位零漂移双向切换**（`Property+` ↔ `Standard Q`）与 **双向状态统一同步**。

| 标签改色（`layer` LPP 重映射）与 `Standard Q` 切换 | `q` 窗口内嵌 `Property+` 按钮与器件底层属性 |
| :---: | :---: |
| ![Property+ 标签改色](assets/property_plus_label.png) | ![Property+ 器件与标准 Q 切换](assets/property_plus_inst.png) |

---

## 为什么需要 `Property+`？

在原生 Virtuoso 中，每次想修改原理图标准 `q` 窗口隐藏的底层 OpenAccess 属性，都必须手动选中对象再去 CIW 里输入 `geQuerySelSet()`。**`Property+`** 将它直接融入日常 `q` 快捷键工作流：

- **给原理图/符号文字与注释换色**：在 `q` 窗口一键切入 `Property+`，通过 **`layer`**（LPP，如将 `text/drawing` 改为 `hilite/drawing`、`annotate/drawing`、`pin/drawing`、`device/drawing` 等）直接更改文字颜色与显示层，`schCheck` 保持 `(0 0)` 零告警。
- **解锁器件/图形隐藏属性**：直接编辑 **`orient`**（`R0`/`R90`/`MY` 等）、**`xy`**、**`mag`**、**`labelType`**（`normalLabel`/`NLPLabel`/`ILLabel`）、**`purpose`**、**`status`**、**`points`** 及底层 DB **`Properties`**。
- **覆盖标准 `q` 无法编辑的场景**：原生 `q` 显示 `none` 的原始图形（如 `annotate/drawing` 矩形/线段）可直接一键编辑；**未选中任何对象**时点击 `Property+` 还可直接呼出 **CellView Property Editor**（方便添加 `nlAction="ignore"`、`schType="border"` 等单元视图属性）。

---

## 快速使用

推荐通过统一加载器 **`AwesomeVirtuosoSkills/loader.il`** 一行加载（自动收纳至顶栏 **`AwesomeSkills → Property+`**），也可单文件独立加载：

```lisp
;; 统一加载器（推荐）
load("/path/to/AwesomeVirtuosoSkills/loader.il")

;; 或单文件独立加载
load("/path/to/AwesomeVirtuosoSkills/skills/property_plus/property_plus.il")
```

### 日常操作流
1. 在 **Schematic（原理图）** 或 **Symbol（符号）** 窗口选中任意文字、注释、器件、导线、引脚或图形（也可什么都不选以查看 CellView 属性），按 **`q`**。
2. 点击 `Edit Object Properties` 右上角的 **`Property+`** 按钮 → 在**完全相同的屏幕坐标原位切换**为底层属性编辑器（`geQuerySelSet()`），不叠窗、不跳位，且未提交的修改自动同步带入。
3. 通过 `layer` 重映射文字/图形颜色，或调整 `orient`/`xy`/`mag`/底层 DB 属性。
4. 点 **`OK`** 完成，或点击右上角 **`Standard Q`** 按钮**原位切回**标准 `q` 窗口，两边所有共有与独占设置保持完全统一。

---

## 核心特性

### 1. 原位零漂移切换与双向状态统一
- **原位替换不叠窗**：`Standard Q` ↔ `Property+` 切换时自动记忆并锁定原窗口的 `(x, y)` 坐标，关旧开新无缝衔接。
- **双向状态统一同步（`Auto-Sync Edits on Switch [ON]`，默认开启）**：
  - **Standard Q → Property+**：未点击 `Apply`/`OK` 的在编字段（`Note Text`→`theLabel`、`Height`→`height`、`Font`→`labelFont`、`Justification`→`justify`、`Drafting`→`isDrafted`、`Overbar`→`isOverbar`、`Instance Name`→`Name`、`Library/Cell/View`、CDF 参数、显示选项及用户属性）会先经 Cadence 原生校验提交，再带入 `Property+`；若存在非法输入导致校验未通过，则安全中止切换、绝不丢失编辑。
  - **Property+ → Standard Q**：无论是双方共有的属性还是 `Property+` 独占的 `layer`（颜色）、`orient`、`xy`、`mag` 及增删改的底层 DB 属性，切回时均自动同步并立即刷新画布；同时自动规避原生 `Instance Property Editor` 修改 `Name` 时误报 `'Name'` 属性冲突告警的缺陷，使器件改名零警告生效。
  - **未修改零脏标记**：仅查看属性未做改动时，切换自动走 `hiFormCancel`，不增加 `modifiedCounter` 脏计数。
  - **可选无落盘内存同步模式（`Auto-Sync [OFF]`）**：切换时不写入数据库，仅在内存中把双方共有字段的当前值直接同步到目标窗口。

### 2. 传统 2D `q` 属性窗口自适应拉伸重排（告别右侧大片空白）
- **根因解决**：Virtuoso 原生 `Edit Object Properties`（`schObjPropForm`）是早期无 `fieldAttachments` 的绝对坐标 `twoDForm`（硬编码 `488px`/`518px` 宽度），直接拉宽窗口时右侧全是空白灰区、长表达式/文件路径依然挤在窄框里。
- **比例均衡 + 单帧原子弹性重排（`Auto-Reflow 'q' on Resize [ON]`，默认开启）**：拉宽 `q` 窗口时按黄金比例同步扩展左侧描述文字与右侧输入框（CDF 区约 40%/60%、Basic/User Property 区约 30%/70% 且 Master/Local 50/50 均分、Note Text 约 18%/82%，文本/下拉/单选全行对齐同一纵轴），并把 `Display` 列与 `Property+` 按钮贴齐右缘；底层采用预编译 `O(N)` 计划 + `hiSetFormBlock`/`hiUpdateFormBlock` + `hiOffsetFields` 实现**单帧原子刷新**（彻底消除逐行扫描感），并在 100+ 字段大表单拖拽时自动顺滑跟手、停手即一帧落定，关窗即停表（0% 闲置开销）。

### 3. 全场景工程兼容性与安全保障
- **同类型多选批量应用与 `Apply To` 双向同步**：
  - 当选中 **2 个及以上完全同类型的对象**（如多个注释文字、多个器件、多个引脚、多条导线或多个同类图形；严格区分 `pin` 与 `inst`、`wireLabel` 与 `label`、`wire` 与 `line`）时，`Property+` 顶栏自动出现与标准 `q` 双向同步的 **`Apply To`** 下拉框（`only current` / `all selected (N)`）。
  - 处于 `all selected (N)` 时，无论点击 **`OK`**、**`Apply`** 还是 **`Standard Q`**，均会精确比对本次实际改动的属性与 DB 属性增量，仅将改动项批量同步给全部选中同类对象（如批量给文字通过 `layer` 改色、统一改 `height`/`font`/`orient`/`isDrafted`/`isOverbar`；批量旋转器件 `orient`、批量增删改 DB `Properties`），自动跳过 `xy`/`bBox`/`points`/器件 `Name` 等独有属性且保留未改动项。
  - **严格同类型约束**：一旦选中集合包含**混合类型**（如文字 + 器件、引脚 + 器件、导线 + 普通线段等），批量模式自动禁用并保持仅编辑当前单个对象（仍仅开单窗、保留多选集并在切回 `Standard Q` 时精准定位回第 N 个对象）。
- **完整支持 Edit-In-Place（EIP）与 Symbol 视图**：支持在层级原位编辑（`X` / `geSwitch`）的子模块内部以及 `schematicSymbol` 窗口（含 `"Symbol"` / `"Symbol XL"` 的 `<Key>q` 快捷键）中无缝切换与同步。
- **只读视图零报错**：自动识别只读视图（`mode == "r"`），双向切换均安全走只读关闭流程，0 `*WARNING*`、0 `*Error*`。
- **多插件无冲突共存**：
  - 接入共享 `<Key>q` 调度器并设优先级为 **90**（位于 `CNote = 20` 与 `VPWL Visual Editor = 50` 之后，互不抢占）。
  - 在 `analogLib/vpwl` / `vpwlf` 的 Raw CDF 界面自动检测 `Visual PWL Editor...` 按钮，并将 `Property+` 按钮自动排布到其正下方，零遮挡重叠。
  - 完整保留 Calibre、PDK 及其他已安装插件菜单与触发器。

---

## 极简菜单（`AwesomeSkills → Property+`）

| 菜单项 | 功能说明 |
|---|---|
| `Open Property+ (Selected / CellView)` | 对当前选中对象（或空选时的 CellView）直接打开带 `Standard Q` 切换按钮的 `Property+`。 |
| `Settings → Auto-Sync Edits on Switch [ON/OFF]` | 切换原位同步模式：自动提交同步全部设置（默认 `ON`）或仅内存同步共有字段（`OFF`）。 |
| `Settings → Default 'q' Target [Standard Q / Property+]` | 设置按 `q` 默认先打开标准属性窗口（默认）还是直接打开 `Property+`。 |
| `Settings → Auto-Reflow 'q' on Resize [ON/OFF]` | 拉宽老式 2D `q` 窗口时自动弹性拉伸输入框与分组框（默认 `ON`）。 |
| `Settings → Refresh Hooks / Button` | 幂等刷新内嵌按钮与 `<Key>q` 挂钩。 |
| `Settings → Status...` | 查看当前加载模式、默认行为与挂载状态。 |
| `Settings → Disable This Skill` | 一键无痕卸载所有内嵌按钮、还原 `_mapCB` 与快捷键（支持 `Manage Skills [ON]/[OFF]` 实时启停）。 |
| `Help / About...` | 弹出纯 ASCII Cadence 原生快捷键速查卡。 |

### CIW 常用命令
- `propPlusOpen()` — 直接打开 `Property+`（若当前已打开标准 `q` 窗口则直接原位切换）。
- `propPlusUninstall()` — 一键无痕卸载按钮、钩子、快捷键与菜单。

---

## 兼容性与使用提示

- **版本兼容**：纯 SKILL 原生 HI 实现（`hiInsertItemToLayout` + 早期 IC6.1 2D `hiAddField` 自动回退），原生 UI 严格纯 ASCII，兼容 **IC6.1+ / IC23.1 / IC25.1+ / IC26.1** 深/浅色主题，不调用 `drSetPacket` 污染 DRM，不修改用户持久化配置文件。
- **文字改色与 `schCheck` 提示**：将普通注释文字改至 `hilite/drawing`、`annotate/drawing`、`device/drawing`、`pin/drawing` 等显示层时，`schCheck` 均保持 `(0 0)` 零告警；请避免把普通注释放到 `wire/drawing` 上并与导线重叠，否则 Virtuoso 会将其识别为网络标签。
