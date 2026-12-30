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
├── loader.il                        # Unified loader, menu & skill manager
└── skills/
    └── <skill_name>/
        ├── README.md                # English tool guide
        ├── README.zh-CN.md          # Simplified Chinese tool guide
        ├── <skill_name>.il          # Standalone single-file SKILL entry
        ├── build_single_file.py     # (Optional) bundler if built from multiple files
        ├── assets/                  # 1–2 crisp showcase screenshots
        └── src/                     # (Optional) readable split source files
```

## Unified `loader.il` Integration Contract (`avs*`)

Every skill should remain standalone-loadable without `loader.il`, while docking cleanly into the unified `AwesomeSkills` menu when loaded via `loader.il`:

1. **Detect unified loader & suppress standalone top-bar menu**: Check `boundp('avsUnifiedMenuActive) && avsUnifiedMenuActive && isCallable('avsRegisterSkill)`. When active, skip adding a separate top-level banner menu and call `avsRegisterSkill(...)` instead.
2. **Register via `avsRegisterSkill(spec)`**:
   ```lisp
   avsRegisterSkill(list(nil
     'id          'my_skill              ;; unique symbol id
     'label       "My Skill"             ;; submenu title under AwesomeSkills
     'version     "1.0"
     'description "One-line English summary"
     'itemsFn     'mySkillBuildItems     ;; or static 'items
     'enableFn    'mySkillEnable         ;; idempotent re-enable
     'disableFn   'mySkillDisable        ;; clean uninstall/disable
     'helpText    "Pure-ASCII help..."   ;; auto-adds "Help / About..." hiDisplayAppDBox
     'viewTypes   list("schematic" "schematicSymbol")
     'enabled     t
   ))
   ```
3. **Minimalist Menu DSL**: Keep only actions native Virtuoso workflows cannot replace (Refresh, Toggles, Settings, Status); prefer native hotkeys (`N`/`Shift+N`, `q`, `m`, `c`, `Del`, `u`) for daily CRUD.
   - Item forms: `list('itemSym "Label" "callback()")`, `'sep`, `list('submenu 'subSym "Settings" list(...))`.
   - Update toggle labels in place via `avsSetMenuItemText('itemSym newText)`; wrap self-disable or menu-rebuilding callbacks in `avsDefer("avsDisableSkill('my_skill)")`.
   - Never use a single `&` in menu/button text (Virtuoso Qt renders `& ` as `_`; use `/` or `and`).
4. **Enable / Disable Lifecycle**: `enableFn` idempotently restores triggers/hooks/overlays; `disableFn` cleanly removes them without clobbering Calibre/PDK/other skills and calls `avsMarkSkillDisabled('my_skill)` (never call `avsDisableSkill` recursively inside `disableFn`).
5. **Shared `<Key>q` Dispatcher**: If intercepting `q`, register via `avsRegisterQHandler('my_skill 'mySkillHandleQ priority)` (lower runs first; `cn_note=20`, `vpwl_visual_editor=50`) and unregister via `avsUnregisterQHandler('my_skill)`. Handler takes `()` or `(win sel)` and returns `t` if handled, `nil` to fall through.
6. **Locale & Runtime Hygiene**: Keep Virtuoso native UI text (`hiDisplayAppDBox`, buttons, menus) pure ASCII (`LANG=C`); for UTF-8/CJK UI, launch an async external GUI via `ipcBeginProcess` (use `env -u LD_LIBRARY_PATH` with system `/usr/bin/python3`). Extract any embedded helper scripts into `/tmp/<my_skill>_<user>_<hash>/` and never modify persistent user dotfiles.

## Checklist for Adding a New Skill

1. Create `skills/<skill_name>/` with a standalone `<skill_name>.il` implementing the `avs*` contract above (clean symbol prefix, Calibre/PDK-safe, clean disable/uninstall).
2. Add bilingual tool docs (`README.md` & `README.zh-CN.md`) and 1–2 screenshots under `assets/` (zero personal usernames, paths, hostnames, IPs, or foundry/PDK names in code, docs, or screenshots).
3. Register the skill in:
   - Root [`README.md`](README.md) & [`README.zh-CN.md`](README.zh-CN.md)
   - [`loader.il`](loader.il) (`avsSkillCatalog`)
