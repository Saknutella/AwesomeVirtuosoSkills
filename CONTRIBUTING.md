# Repository Structure & Adding a Skill

**English** | [简体中文](CONTRIBUTING.zh-CN.md)

## Directory Layout

Each tool is self-contained under `skills/<skill_name>/` and provides a single drop-in `.il` file alongside its docs, 1–2 screenshots, and optional modular source:

```text
AwesomeVirtuosoSkills/
├── README.md                        # English overview & skill catalog
├── README.zh-CN.md                  # Simplified Chinese overview & skill catalog
├── CONTRIBUTING.md                  # This file (English)
├── CONTRIBUTING.zh-CN.md            # Repo layout & conventions (Chinese)
├── loader.il                        # Optional unified loader for enabled skills
└── skills/
    └── <skill_name>/
        ├── README.md                # English tool guide
        ├── README.zh-CN.md          # Simplified Chinese tool guide
        ├── <skill_name>.il          # Standalone single-file SKILL entry
        ├── build_single_file.py     # (Optional) bundler if built from multiple files
        ├── assets/                  # 1–2 crisp showcase screenshots
        └── src/                     # (Optional) readable split source files
```

## Checklist for Adding a New Skill

1. Create `skills/<skill_name>/` with a standalone `<skill_name>.il` (prefix all globals/procedures cleanly, preserve existing menus/bindkeys like Calibre, and provide an uninstall helper when hooking Virtuoso UI).
2. Add bilingual tool docs (`README.md` & `README.zh-CN.md`) and 1–2 screenshots under `assets/` (ensure no personal paths, hostnames, IPs, or foundry/PDK names appear in code or screenshots).
3. Register the skill in:
   - Root [`README.md`](README.md) & [`README.zh-CN.md`](README.zh-CN.md)
   - [`loader.il`](loader.il) (`enabledSkills`)
