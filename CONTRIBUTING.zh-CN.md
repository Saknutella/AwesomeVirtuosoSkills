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
├── loader.il                        # 可选统一加载入口
└── skills/
    └── <skill_name>/
        ├── README.md                # 工具英文说明
        ├── README.zh-CN.md          # 工具中文说明
        ├── <skill_name>.il          # 单文件即载即用 SKILL 成品
        ├── build_single_file.py     # （可选）多文件打包脚本
        ├── assets/                  # 1–2 张核心界面截图
        └── src/                     # （可选）可读拆分源码
```

## 新增工具清单

1. 新建 `skills/<skill_name>/`，放入可独立加载的 `<skill_name>.il`（统一函数/变量前缀，不破坏 Calibre 等现有菜单/快捷键，提供卸载还原函数）。
2. 补齐中英文文档（`README.md`、`README.zh-CN.md`）并在 `assets/` 放 1–2 张截图（确保代码与截图中不含个人路径、IP、主机名或保密 PDK 名称）。
3. 同步登记到：
   - 根目录 [`README.md`](README.md) 与 [`README.zh-CN.md`](README.zh-CN.md)
   - [`loader.il`](loader.il)（`enabledSkills` 列表）
