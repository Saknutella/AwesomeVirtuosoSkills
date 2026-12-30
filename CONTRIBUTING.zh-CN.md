# 仓库结构与新增工具约定

[English](CONTRIBUTING.md) | **简体中文**

## 目录结构

每个工具独立放在 `skills/<skill_name>/` 下，提供可直接 `load()` 的单文件 `.il` 成品、中英文文档、1–2 张截图以及可选的拆分源码：

```text
AwesomeVirtuosoSkills/
├── README.md                        # 英文总览与工具列表
├── README.zh-CN.md                  # 中文总览与工具列表
├── CONTRIBUTING.md                  # 仓库结构与约定（英文）
├── CONTRIBUTING.zh-CN.md            # 本文件（中文）
├── loader.il                        # 统一加载入口、层级菜单与插件管理器
└── skills/
    └── <skill_name>/
        ├── README.md                # 工具英文说明
        ├── README.zh-CN.md          # 工具中文说明
        ├── <skill_name>.il          # 单文件即载即用 SKILL 成品
        ├── build_single_file.py     # （可选）多文件打包脚本
        ├── assets/                  # 1–2 张核心界面截图
        └── src/                     # （可选）可读拆分源码
```

## 统一 `loader.il` 接口对接规范（`avs*`）

新增工具需同时满足 **脱离 `loader.il` 可单文件独立运行**，以及 **通过 `loader.il` 加载时自动接入统一 `AwesomeSkills` 顶栏菜单**：

1. **检测统一加载器并隐藏独立顶栏菜单**：检测 `boundp('avsUnifiedMenuActive) && avsUnifiedMenuActive && isCallable('avsRegisterSkill)`；生效时不额外注册独立顶栏菜单，改用 `avsRegisterSkill(...)` 挂载。
2. **调用 `avsRegisterSkill(spec)` 注册**：
   ```lisp
   avsRegisterSkill(list(nil
     'id          'my_skill              ;; 唯一 symbol 标识
     'label       "My Skill"             ;; AwesomeSkills 下的二级菜单标题
     'version     "1.0"
     'description "One-line English summary"
     'itemsFn     'mySkillBuildItems     ;; 或静态 'items
     'enableFn    'mySkillEnable         ;; 幂等启用
     'disableFn   'mySkillDisable        ;; 干净停用/卸载
     'helpText    "Pure-ASCII help..."   ;; 自动生成原生 hiDisplayAppDBox 帮助项
     'viewTypes   list("schematic" "schematicSymbol")
     'enabled     t
   ))
   ```
3. **极简菜单 DSL**：菜单里只放 Cadence 原生无法替代的操作（Refresh、Toggle、Settings、Status 等），日常新建/编辑/移动/删除尽量复用原生快捷键（`N`/`Shift+N`、`q`、`m`、`c`、`Del`、`u`）。
   - 项语法：动作 `list('itemSym "Label" "callback()")`、分隔线 `'sep`、子菜单 `list('submenu 'subSym "Settings" list(...))`。
   - 开关文字原地更新用 `avsSetMenuItemText('itemSym newText)`；在菜单回调里停用自身或触发菜单重建须包裹 `avsDefer("avsDisableSkill('my_skill)")`。
   - 菜单/按钮文案**禁止单个 `&`**（Virtuoso Qt 会将 `& ` 渲染成下划线 `_`，改用 `/` 或 `and`）。
4. **启用 / 停用生命周期（`Manage Skills [ON]/[OFF]`）**：`enableFn` 幂等恢复触发器、钩子与叠加显示；`disableFn` 干净移除自身钩子/注入按钮/叠加层且不破坏 Calibre、PDK 或其他插件，并在末尾调 `avsMarkSkillDisabled('my_skill)`（切勿在 `disableFn` 内递归调 `avsDisableSkill`）。
5. **共享 `<Key>q` 调度器**：若需拦截 `q` 键，使用 `avsRegisterQHandler('my_skill 'mySkillHandleQ priority)` 注册（数字越小优先级越高：`cn_note=20`、`vpwl_visual_editor=50`），停用时调 `avsUnregisterQHandler('my_skill)`。处理函数支持 0 参 `()` 或 2 参 `(win sel)`，命中处理返回 `t`，否则返回 `nil` 放行。
6. **编码与运行时洁净**：Virtuoso 原生控件（`hiDisplayAppDBox`、按钮、菜单）统一用纯 ASCII（`LANG=C`）；需输入 UTF-8 中文时通过异步 `ipcBeginProcess` 拉起外部 GUI（调系统 `/usr/bin/python3` 务必加 `env -u LD_LIBRARY_PATH`）。内嵌脚本运行时解压至 `/tmp/<my_skill>_<user>_<hash>/`，不修改任何持久化用户配置。

## 新增工具清单

1. 新建 `skills/<skill_name>/`，放入实现上述 `avs*` 契约且可独立加载的 `<skill_name>.il`（统一前缀、保留 Calibre/PDK、提供干净停用函数）。
2. 补齐中英文文档（`README.md`、`README.zh-CN.md`）并在 `assets/` 放 1–2 张截图（确保代码、文档与截图中不含个人用户名、路径、IP、主机名或保密 PDK 名称）。
3. 同步登记到：
   - 根目录 [`README.md`](README.md) 与 [`README.zh-CN.md`](README.zh-CN.md)
   - [`loader.il`](loader.il)（`avsSkillCatalog` 列表）
