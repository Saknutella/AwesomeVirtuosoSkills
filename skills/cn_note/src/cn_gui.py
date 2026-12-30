#!/usr/bin/env python3
"""
cn_gui.py — Standalone Native UTF-8 Chinese GUI Editor for CNote (v1, v2 & slots)

Provides a clean, native UTF-8 Chinese input/edit dialog and unified Font / TTF
Slot Mapping dialog launched asynchronously from Cadence Virtuoso via
ipcBeginProcess (bypassing Virtuoso's LANG=C hiForm limitation where typed/pasted
Chinese is corrupted to '????').

Backends:
  - gtk (primary): GTK3 via PyGObject (gi 3.0 + Pango) with native IBus/Fcitx
    IME, crisp CJK rendering, and native Ctrl+V UTF-8 clipboard support.
    Launch under: env -u LD_LIBRARY_PATH LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 /usr/bin/python3
  - tk (fallback): Tkinter (Tk 8.6 in Cadence's bundled python3), zero external
    dependencies, crisp Xft CJK rendering, native UTF-8 clipboard support.
    Launch under: env LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 <cadence_python3>

Input:
  --mode v1|v2|slots --backend auto|gtk|tk --init-hex <hex_of_utf8_json>

Output (stdout = ONE single-line pure-ASCII SKILL S-expression, or empty on
standalone --mode slots cancel):
  Cancel (v1/v2 clean):   ((ok nil))
  Cancel (v2 dirty):      ((ok t) (action "apply_fonts_only")
                           (registerFonts nil|((k path idx) ...))
                           (slotAssignments ((oaSlot keyOrNil) ...)))
  Cancel (slots):         <empty stdout, exit 0>
  OK (slots):             ((ok t) (action "apply_fonts_only")
                           (registerFonts nil|((k path idx) ...))
                           (slotAssignments ((oaSlot keyOrNil) ...)))
  OK (v2):                ((ok t) (text "...") (font "...") (style "...") (color "...")
                           (height <float>) (justify "...") (orient "...")
                           (lineSpacing <float>) (fallback "...")
                           (registerFont nil|("<key>" "<path>" <ttcIdx>))
                           (registerFonts nil|(("<key>" "<path>" <ttcIdx>) ...))
                           (slotAssignments nil|(("<oaSlot>" "<key>"|nil) ...)))
  OK (v1):                ((ok t) (text "...") (renderMode "...") (height <float>)
                           (justify "...") (orient "...") (fontStyle "...") (lpp "...")
                           (lineSpacing <float>))
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys

DEFAULT_V2_FALLBACK = "[CNote] Install CNote SKILL to view"
DEFAULT_OA_SLOTS = [
    "stick", "roman", "gothic", "fixed",
    "euroStyle", "milSpec", "script", "swedish",
]
HEIGHT_PRESETS = ["0.0625", "0.075", "0.1", "0.125", "0.15", "0.2", "0.25"]
JUSTIFY_CHOICES = [
    "lowerLeft", "centerLeft", "upperLeft",
    "lowerCenter", "centerCenter", "upperCenter",
    "lowerRight", "centerRight", "upperRight",
]
ORIENT_CHOICES = ["R0", "R90", "R180", "R270", "MX", "MY"]
V2_STYLE_ITEMS = [
    ("stroke", "stroke (单线矢量 / 原生常规)"),
    ("solid", "solid (实心粗体 / 原生粗体)"),
]
V2_COLOR_ITEMS = [
    ("white", "white (白)"),
    ("green", "green (绿)"),
    ("yellow", "yellow (黄)"),
    ("cyan", "cyan (青)"),
    ("red", "red (红)"),
]
V1_MODE_ITEMS = [
    ("auto", "auto (自动)"),
    ("native", "native (IC25.1 原生 TTF)"),
    ("bitmap", "bitmap (点阵几何)"),
]
V1_FONT_STYLE_ITEMS = [
    ("stick", "stick (常规)"),
    ("roman", "roman (粗体)"),
    ("gothic", "gothic"),
    ("fixed", "fixed"),
]
V1_LPP_ITEMS = [
    ("text/drawing2", "text/drawing2 (白实心)"),
    ("device/drawing1", "device/drawing1 (绿实心)"),
]

HEX_DIGITS = set("0123456789abcdefABCDEF")
# Legacy init-JSON compatibility parser only (UI always displays pure Chinese)
NATIVE_BADGE_RE = re.compile(r"(?:\[Native:|原生:)\s*([A-Za-z0-9_+-]+)")
VALID_REASONS = {"", "pre_ic251", "ttc_restart", "not_in_fc"}


# ---------------------------------------------------------------------------
# Bijective SKILL ASCII-Escape & S-Expression Serialization
# ---------------------------------------------------------------------------

def utf8_to_ascii_escapes(text: str) -> str:
    """
    Exact Python mirror of SKILL cnUtf8ToAsciiEscapes / cnV2Utf8ToAsciiEscapes.
    Strictly bijective with cnAsciiEscapesToUtf8 / cnV2AsciiEscapesToUtf8:
      - Run of k backslashes immediately followed by uXXXX or UXXXXXXXX -> k+1 backslashes.
      - Printable ASCII (32..126) and LF (10) -> verbatim.
      - BMP non-ASCII & control chars (incl. TAB 9, CR 13, DEL 127) -> \\uXXXX.
      - Non-BMP (U+10000..U+10FFFF) -> \\UXXXXXXXX.
    """
    out = []
    n = len(text)
    i = 0
    while i < n:
        ch = text[i]
        cp = ord(ch)
        if cp == 92:  # '\\'
            k = 0
            while i < n and ord(text[i]) == 92:
                k += 1
                i += 1
            if i < n:
                nxt = text[i]
                if (nxt == "u" and i + 5 <= n and
                        all(c in HEX_DIGITS for c in text[i + 1:i + 5])):
                    k += 1
                elif (nxt == "U" and i + 9 <= n and
                        all(c in HEX_DIGITS for c in text[i + 1:i + 9])):
                    k += 1
            out.append("\\" * k)
        elif (32 <= cp <= 126) or cp == 10:
            out.append(ch)
            i += 1
        elif 0 <= cp <= 0xFFFF:
            out.append(f"\\u{cp:04X}")
            i += 1
        elif 0x10000 <= cp <= 0x10FFFF:
            out.append(f"\\U{cp:08X}")
            i += 1
        else:
            out.append("\\uFFFD")
            i += 1
    return "".join(out)


def skill_quote(s: str) -> str:
    """Quote a pure-ASCII string as a single-line SKILL string literal."""
    out = ['"']
    for ch in s:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        else:
            cp = ord(ch)
            if 32 <= cp <= 126:
                out.append(ch)
            else:
                out.append(f"\\u{cp:04X}")
    out.append('"')
    return "".join(out)


def format_skill_float(val: float) -> str:
    """Format float cleanly for SKILL linereadstring (always contains decimal)."""
    s = f"{float(val):.10g}"
    if "e" not in s and "E" not in s and "." not in s:
        s += ".0"
    return s


def format_num_display(val: float) -> str:
    try:
        f = float(val)
    except (TypeError, ValueError):
        return "0.1"
    s = f"{f:.6f}".rstrip("0").rstrip(".")
    return s if s else "0"


def sanitize_font_key(filepath: str, existing: list) -> str:
    stem = os.path.splitext(os.path.basename(filepath))[0].lower()
    key = re.sub(r"[^a-z0-9._-]+", "-", stem).strip("-._")
    if not key:
        key = "custom-font"
    if key not in existing:
        return key
    idx = 2
    while f"{key}-{idx}" in existing:
        idx += 1
    return f"{key}-{idx}"


def canonical_path(filepath: str) -> str:
    if not filepath:
        return ""
    try:
        return os.path.realpath(filepath)
    except OSError:
        return os.path.abspath(filepath)


def infer_font_reason(
    eligible: bool,
    native_ready: bool,
    filepath: str = "",
    ttc_idx: int = 0,
    explicit_reason: str = "",
) -> str:
    """Normalize or infer the pure-ASCII eligibility reason code."""
    exp = str(explicit_reason or "").strip()
    if not native_ready:
        return "pre_ic251"
    if eligible:
        return ""
    if exp in VALID_REASONS and exp:
        return exp
    if (filepath or "").lower().endswith(".ttc") or int(ttc_idx or 0) > 0:
        return "ttc_restart"
    return "not_in_fc"


def _clean_fc_env() -> dict:
    """Subprocess env for system fc-query/fc-list (strips Cadence LD_LIBRARY_PATH)."""
    env = dict(os.environ)
    env.pop("LD_LIBRARY_PATH", None)
    return env


def probe_font_file(filepath: str) -> tuple:
    """
    Quickly probe a font file for (ps_name, ttc_idx, eligible) using fc-query/fc-list.
    Never hangs (short timeout); fails safe to ("", 0, False).
    A font is Native-TTF eligible in the current Virtuoso session when it is a
    single-face .ttf/.otf whose canonical path is indexed by active Fontconfig
    with a non-empty space-free PostScript name.
    """
    real_target = canonical_path(filepath)
    is_ttc = filepath.lower().endswith(".ttc")
    ps_name = ""
    ttc_idx = 0

    fc_query = shutil.which("fc-query") or (
        "/usr/bin/fc-query" if os.path.isfile("/usr/bin/fc-query") else None
    )
    fc_list = shutil.which("fc-list") or (
        "/usr/bin/fc-list" if os.path.isfile("/usr/bin/fc-list") else None
    )
    env = _clean_fc_env()

    if fc_query and os.path.isfile(filepath):
        try:
            proc = subprocess.run(
                [fc_query, "--format=%{index}\t%{postscriptname}\n", filepath],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                timeout=1.5,
                env=env,
            )
            if proc.returncode == 0 and proc.stdout:
                faces = []
                for line in proc.stdout.splitlines():
                    parts = line.split("\t")
                    if len(parts) >= 2:
                        try:
                            idx = int(parts[0].strip())
                        except ValueError:
                            idx = 0
                        ps = parts[1].strip()
                        faces.append((idx, ps))
                if faces:
                    chosen = None
                    if is_ttc:
                        for idx, ps in faces:
                            low = ps.lower()
                            if "sc" in low and "mono" not in low:
                                chosen = (idx, ps)
                                break
                        if chosen is None:
                            for idx, ps in faces:
                                if "sc" in ps.lower():
                                    chosen = (idx, ps)
                                    break
                    if chosen is None:
                        chosen = faces[0]
                    ttc_idx, ps_name = chosen
        except Exception:
            pass

    if is_ttc:
        return (ps_name, ttc_idx, False)

    eligible = False
    if fc_list and real_target:
        queries = []
        if ps_name and " " not in ps_name:
            queries.append([fc_list, f":postscriptname={ps_name}", "--format=%{file}\t%{postscriptname}\n"])
        queries.append([fc_list, "--format=%{file}\t%{postscriptname}\n"])
        for cmd in queries:
            try:
                proc = subprocess.run(
                    cmd,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.DEVNULL,
                    text=True,
                    timeout=1.5,
                    env=env,
                )
                if proc.returncode != 0 or not proc.stdout:
                    continue
                matched = False
                for line in proc.stdout.splitlines():
                    parts = line.split("\t")
                    if len(parts) < 2:
                        continue
                    fpath = parts[0].strip()
                    ps = parts[1].strip()
                    if not fpath or fpath.lower().endswith(".ttc"):
                        continue
                    if not ps or " " in ps:
                        continue
                    if fpath == filepath or canonical_path(fpath) == real_target:
                        ps_name = ps
                        eligible = True
                        matched = True
                        break
                if matched:
                    break
            except Exception:
                continue

    return (ps_name, ttc_idx, eligible)


# ---------------------------------------------------------------------------
# Backend-Independent Font Pool & OA Slot Mapping State Model (Plan A)
# ---------------------------------------------------------------------------

class FontSlotState:
    """
    Tracks font pool, Fontconfig eligibility + reason, newly added fonts,
    and active Native OA slot rows.
    Guarantees 1:1 consistency between the popup mapping table and main editor
    dropdown: non-eligible fonts can NEVER occupy an OA slot row.
    """

    def __init__(
        self,
        oa_slots: list,
        font_pool: list,
        rows: list,
        native_ready: bool = True,
        new_fonts: list = None,
        last_added_key=None,
    ):
        self.oa_slots = list(oa_slots) if oa_slots else list(DEFAULT_OA_SLOTS)
        self.native_ready = bool(native_ready)
        self.font_pool = [dict(m) for m in font_pool]
        self.new_fonts = [tuple(x) for x in (new_fonts or [])]
        self.last_added_key = last_added_key

        # Normalize reason & filter out any stale non-eligible slot rows
        for m in self.font_pool:
            el = bool(m.get("eligible", True)) and self.native_ready
            m["eligible"] = el
            m["reason"] = infer_font_reason(
                eligible=el,
                native_ready=self.native_ready,
                filepath=m.get("path", ""),
                ttc_idx=m.get("ttcIdx", 0),
                explicit_reason=m.get("reason", ""),
            )

        clean_rows = []
        used_slots = set()
        if self.native_ready:
            for pair in rows:
                s, fk = str(pair[0]), str(pair[1])
                if s not in self.oa_slots or s in used_slots:
                    continue
                meta = self.get_meta(fk)
                if meta is not None and meta.get("eligible", False):
                    clean_rows.append([s, fk])
                    used_slots.add(s)
        self.rows = clean_rows

    @classmethod
    def from_config(cls, cfg: dict) -> "FontSlotState":
        oa_slots = list(cfg.get("oaSlots") or DEFAULT_OA_SLOTS)
        native_ready = bool(cfg.get("nativeReady", True))
        legacy_labels = dict(cfg.get("fontLabels") or {})
        raw_meta = cfg.get("fontMeta") or []
        raw_fonts = list(cfg.get("fonts") or [])
        raw_slots = list(cfg.get("slots") or [])

        meta_by_key = {}
        ordered_keys = []

        def ensure_key(key: str, meta: dict = None):
            if not key:
                return
            if key not in meta_by_key:
                ordered_keys.append(key)
                meta_by_key[key] = {
                    "key": key,
                    "path": "",
                    "ttcIdx": 0,
                    "psName": "",
                    "eligible": native_ready,
                    "reason": "" if native_ready else "pre_ic251",
                    "isNew": False,
                }
            if meta:
                entry = meta_by_key[key]
                if meta.get("path"):
                    entry["path"] = str(meta["path"])
                if "ttcIdx" in meta and meta["ttcIdx"] is not None:
                    try:
                        entry["ttcIdx"] = int(meta["ttcIdx"])
                    except (TypeError, ValueError):
                        pass
                if meta.get("psName"):
                    entry["psName"] = str(meta["psName"])
                if "eligible" in meta and meta["eligible"] is not None:
                    entry["eligible"] = bool(meta["eligible"])
                if "reason" in meta and meta["reason"] is not None:
                    entry["reason"] = str(meta["reason"]).strip()

        for m in raw_meta:
            if isinstance(m, dict) and str(m.get("key", "")).strip():
                ensure_key(str(m["key"]).strip(), m)

        for fk in raw_fonts:
            fks = str(fk).strip()
            if fks:
                ensure_key(fks)

        # Build initial active rows from explicit slots -> fontMeta.slot -> legacy fontLabels
        rows = []
        used_slots = set()
        if raw_slots:
            for item in raw_slots:
                if isinstance(item, (list, tuple)) and len(item) >= 2:
                    s = str(item[0] or "").strip()
                    fk = str(item[1] or "").strip() if item[1] is not None else ""
                    if s in oa_slots and fk and s not in used_slots:
                        ensure_key(fk)
                        rows.append([s, fk])
                        used_slots.add(s)
        else:
            slot_to_key = {}
            for m in raw_meta:
                if isinstance(m, dict):
                    s = str(m.get("slot") or "").strip()
                    fk = str(m.get("key") or "").strip()
                    if s in oa_slots and fk and s not in slot_to_key:
                        slot_to_key[s] = fk
            if not slot_to_key and legacy_labels:
                for fk, lbl in legacy_labels.items():
                    match = NATIVE_BADGE_RE.search(str(lbl))
                    if match:
                        s = match.group(1)
                        if s in oa_slots and s not in slot_to_key:
                            slot_to_key[s] = fk
            for s in oa_slots:
                if s in slot_to_key:
                    fk = slot_to_key[s]
                    ensure_key(fk)
                    rows.append([s, fk])
                    used_slots.add(s)

        font_pool = [meta_by_key[k] for k in ordered_keys]
        return cls(
            oa_slots=oa_slots,
            font_pool=font_pool,
            rows=rows,
            native_ready=native_ready,
            new_fonts=[],
            last_added_key=None,
        )

    def clone(self) -> "FontSlotState":
        return FontSlotState(
            oa_slots=self.oa_slots,
            font_pool=self.font_pool,
            rows=self.rows,
            native_ready=self.native_ready,
            new_fonts=self.new_fonts,
            last_added_key=None,  # per-visit tracking for sub-dialog auto-select
        )

    def get_meta(self, font_key: str):
        for m in self.font_pool:
            if m["key"] == font_key:
                return m
        return None

    def font_keys(self) -> list:
        return [m["key"] for m in self.font_pool]

    def eligible_fonts(self) -> list:
        if not self.native_ready:
            return []
        return [m for m in self.font_pool if m.get("eligible", False)]

    def unmapped_fonts(self) -> list:
        mapped = {r[1] for r in self.rows}
        return [m for m in self.font_pool if m["key"] not in mapped]

    def ordered_main_font_keys(self) -> list:
        """
        Plan A 1:1 ordering for main editor 字体 dropdown:
          1. Mapped Native TTF fonts in exact row order of 原 -> 新 table.
          2. All remaining (unmapped / Vector-only) fonts in pool order.
        """
        ordered = []
        seen = set()
        if self.native_ready:
            for _slot, fk in self.rows:
                meta = self.get_meta(fk)
                if fk not in seen and meta is not None and meta.get("eligible", False):
                    ordered.append(fk)
                    seen.add(fk)
        for m in self.font_pool:
            fk = m["key"]
            if fk not in seen:
                ordered.append(fk)
                seen.add(fk)
        return ordered

    def find_duplicate(self, filepath: str, ttc_idx: int = 0):
        target_real = canonical_path(filepath)
        if not target_real:
            return None
        for m in self.font_pool:
            mp = m.get("path") or ""
            if not mp:
                continue
            if canonical_path(mp) == target_real and int(m.get("ttcIdx", 0)) == int(ttc_idx):
                return m["key"]
        return None

    def add_font_file(self, filepath: str, probe_fn=None) -> tuple:
        """
        Add a font file into the session pool with canonical-path + ttcIdx dedup.
        Computes exact eligibility & reason code.
        Returns (added: bool, font_key: str, meta: dict).
        """
        prober = probe_fn if probe_fn is not None else probe_font_file
        ps_name, ttc_idx, probed_eligible = prober(filepath)
        dup_key = self.find_duplicate(filepath, ttc_idx)
        if dup_key is not None:
            return (False, dup_key, self.get_meta(dup_key))

        if ttc_idx != 0:
            dup0 = self.find_duplicate(filepath, 0)
            if dup0 is not None and not filepath.lower().endswith(".ttc"):
                return (False, dup0, self.get_meta(dup0))

        fkey = sanitize_font_key(filepath, self.font_keys())
        eligible = bool(probed_eligible) and self.native_ready
        reason = infer_font_reason(
            eligible=eligible,
            native_ready=self.native_ready,
            filepath=filepath,
            ttc_idx=ttc_idx,
            explicit_reason="",
        )
        meta = {
            "key": fkey,
            "path": filepath,
            "ttcIdx": int(ttc_idx),
            "psName": ps_name or "",
            "eligible": eligible,
            "reason": reason,
            "isNew": True,
        }
        self.font_pool.append(meta)
        self.new_fonts.append((fkey, filepath, int(ttc_idx)))
        self.last_added_key = fkey
        return (True, fkey, meta)

    def first_unused_slot(self):
        used = {r[0] for r in self.rows}
        for s in self.oa_slots:
            if s not in used:
                return s
        return None

    def suggest_new_row_font(self) -> str:
        elig = self.eligible_fonts()
        if not elig:
            return ""
        elig_keys = {m["key"] for m in elig}
        mapped = {r[1] for r in self.rows}
        # 1. Most recently added unmapped eligible font
        for fkey, _path, _idx in reversed(self.new_fonts):
            if fkey in elig_keys and fkey not in mapped:
                return fkey
        # 2. First unmapped eligible font in pool
        for m in elig:
            if m["key"] not in mapped:
                return m["key"]
        # 3. Fallback to first eligible font
        return elig[0]["key"]

    def can_add_row(self) -> bool:
        return (
            self.native_ready
            and len(self.eligible_fonts()) > 0
            and len(self.rows) < len(self.oa_slots)
        )

    def add_row(self):
        if not self.can_add_row():
            return None
        slot = self.first_unused_slot()
        fkey = self.suggest_new_row_font()
        if slot is None or not fkey:
            return None
        self.rows.append([slot, fkey])
        return (len(self.rows) - 1, slot, fkey)

    def remove_row(self, idx: int):
        if 0 <= idx < len(self.rows):
            return tuple(self.rows.pop(idx))
        return None

    def change_row_slot(self, idx: int, new_slot: str) -> tuple:
        """
        Change row idx's OA slot to new_slot. If another row already uses new_slot,
        cleanly swap their OA slots so duplicates are impossible.
        Returns (changed: bool, swapped_idx: int|None, old_slot: str, new_slot: str).
        """
        if not (0 <= idx < len(self.rows)) or new_slot not in self.oa_slots:
            return (False, None, "", new_slot)
        old_slot = self.rows[idx][0]
        if new_slot == old_slot:
            return (False, None, old_slot, new_slot)
        swapped_idx = None
        for j, r in enumerate(self.rows):
            if j != idx and r[0] == new_slot:
                r[0] = old_slot
                swapped_idx = j
                break
        self.rows[idx][0] = new_slot
        return (True, swapped_idx, old_slot, new_slot)

    def change_row_font(self, idx: int, new_font_key: str) -> bool:
        meta = self.get_meta(new_font_key)
        if 0 <= idx < len(self.rows) and meta is not None and meta.get("eligible", False):
            self.rows[idx][1] = new_font_key
            return True
        return False

    def slot_for_font(self, font_key: str):
        if not self.native_ready:
            return None
        meta = self.get_meta(font_key)
        if meta is None or not meta.get("eligible", False):
            return None
        for s, fk in self.rows:
            if fk == font_key:
                return s
        return None

    def main_dropdown_label(self, font_key: str) -> str:
        """Pure-Chinese 1:1 aligned display label for main editor 字体 dropdown."""
        meta = self.get_meta(font_key)
        if not self.native_ready:
            return f"{font_key}  (矢量渲染)"
        slot = self.slot_for_font(font_key)
        if slot:
            return f"{font_key}  (原生: {slot})"
        if meta is None:
            return f"{font_key}  (矢量渲染 · 未被字体索引)"
        if meta.get("eligible", False):
            return f"{font_key}  (矢量渲染 · 未分配槽位)"
        reason = meta.get("reason") or infer_font_reason(
            False, self.native_ready, meta.get("path", ""), meta.get("ttcIdx", 0)
        )
        if reason == "ttc_restart":
            return f"{font_key}  (矢量渲染 · 重启后可进原生槽)"
        return f"{font_key}  (矢量渲染 · 未被字体索引)"

    def other_fonts_lines(self) -> list:
        """Lines for the lower '其他字体 (走矢量渲染，不占 8 个原生槽位)' panel."""
        unmapped = self.unmapped_fonts()
        if not unmapped:
            if not self.font_pool:
                return ["当前字体池为空 — 点击右上角「添加 ttf」导入字体"]
            return ["全部字体均已分配至原生槽位"]
        lines = []
        for m in unmapped:
            fk = m["key"]
            if not self.native_ready or m.get("reason") == "pre_ic251":
                lines.append(f"• {fk} — 矢量渲染（当前为矢量模式）")
            elif m.get("eligible", False):
                lines.append(f"• {fk} — 矢量渲染（未分配槽位，点上方 + New 可加入原生槽）")
            elif m.get("reason") == "ttc_restart":
                lines.append(f"• {fk} — 矢量渲染（重启 Virtuoso 后可分配至原生槽）")
            else:
                lines.append(f"• {fk} — 矢量渲染（未在系统字体目录，可直接矢量使用）")
        return lines

    def top_header_text(self) -> str:
        return f"原生 TTF 槽位映射 (已用 {len(self.rows)}/{len(self.oa_slots)}，槽内字体走原生渲染)"

    def new_button_spec(self) -> tuple:
        """Returns (label_text, enabled_bool) for the '+ New' button."""
        if not self.native_ready or len(self.eligible_fonts()) == 0:
            return ("+ New (无可用原生字体)", False)
        if len(self.rows) >= len(self.oa_slots):
            return (f"+ New (已满 {len(self.rows)}/{len(self.oa_slots)})", False)
        return ("+ New", True)

    def full_slot_assignments(self) -> list:
        """Return all OA slots in canonical order as [(oaSlot, fontKeyOrNone), ...]."""
        slot_map = {}
        if self.native_ready:
            for s, fk in self.rows:
                meta = self.get_meta(fk)
                if s in self.oa_slots and s not in slot_map and meta and meta.get("eligible", False):
                    slot_map[s] = fk
        return [(s, slot_map.get(s)) for s in self.oa_slots]

    def register_font_for_key(self, font_key: str):
        for item in self.new_fonts:
            if item[0] == font_key:
                return item
        return None

    def status_summary(self) -> str:
        vec_cnt = len(self.unmapped_fonts())
        return (
            f"原生槽位: {len(self.rows)}/{len(self.oa_slots)}  |  "
            f"矢量字体: {vec_cnt}  |  总计: {len(self.font_pool)}"
        )


def decode_init_hex(hex_str: str) -> dict:
    if not hex_str:
        return {}
    raw = bytes.fromhex(hex_str.strip())
    data = json.loads(raw.decode("utf-8"))
    return data if isinstance(data, dict) else {}


def normalize_config(mode: str, raw: dict) -> dict:
    action = str(raw.get("action", "place") or "place").lower()
    if action not in ("place", "edit"):
        action = "place"

    text = raw.get("text", "")
    if not isinstance(text, str):
        text = str(text)

    try:
        height = float(raw.get("height", 0.1 if mode != "v1" else 0.0625))
        if height <= 0:
            height = 0.1 if mode != "v1" else 0.0625
    except (TypeError, ValueError):
        height = 0.1 if mode != "v1" else 0.0625

    try:
        line_spacing = float(raw.get("lineSpacing", 1.25))
        if line_spacing <= 0:
            line_spacing = 1.25
    except (TypeError, ValueError):
        line_spacing = 1.25

    justify = str(raw.get("justify", "lowerLeft") or "lowerLeft")
    if justify not in JUSTIFY_CHOICES:
        justify = "lowerLeft"

    orient = str(raw.get("orient", "R0") or "R0")
    orient_list = list(ORIENT_CHOICES)
    if orient not in orient_list:
        if orient in ("MXR90", "MYR90"):
            orient_list.append(orient)
        else:
            orient = "R0"

    status = str(raw.get("status", "") or "")

    cfg = {
        "mode": mode,
        "action": action,
        "text": text,
        "height": height,
        "justify": justify,
        "orient": orient,
        "orientList": orient_list,
        "lineSpacing": line_spacing,
        "status": status,
    }

    if mode in ("v2", "slots"):
        raw_meta = raw.get("fontMeta")
        font_meta = []
        if isinstance(raw_meta, list):
            for entry in raw_meta:
                if isinstance(entry, dict) and str(entry.get("key", "")).strip():
                    font_meta.append({
                        "key": str(entry["key"]).strip(),
                        "path": str(entry.get("path") or ""),
                        "ttcIdx": int(entry.get("ttcIdx", 0) or 0),
                        "psName": str(entry.get("psName") or ""),
                        "eligible": bool(entry.get("eligible", True)),
                        "slot": str(entry["slot"]).strip() if entry.get("slot") else None,
                        "reason": str(entry.get("reason") or "").strip(),
                    })

        fonts = raw.get("fonts", None)
        if isinstance(fonts, list) and fonts:
            fonts = [str(f).strip() for f in fonts if str(f).strip()]
        else:
            fonts = []
        for m in font_meta:
            if m["key"] not in fonts:
                fonts.append(m["key"])
        if not fonts:
            fonts = ["sarasa-regular", "sarasa-bold"]

        font = str(raw.get("font", fonts[0]) or fonts[0])
        if font not in fonts:
            fonts.append(font)

        style = str(raw.get("style", "stroke") or "stroke")
        if style not in ("stroke", "solid"):
            style = "stroke"
        color = str(raw.get("color", "white") or "white")
        valid_colors = [c[0] for c in V2_COLOR_ITEMS]
        if color not in valid_colors:
            color = "white"

        raw_fl = raw.get("fontLabels")
        font_labels = {}
        if isinstance(raw_fl, dict):
            for k, v in raw_fl.items():
                ks = str(k).strip()
                vs = str(v).strip()
                if ks and vs:
                    font_labels[ks] = vs

        raw_oa = raw.get("oaSlots")
        oa_slots = []
        if isinstance(raw_oa, list):
            for s in raw_oa:
                ss = str(s).strip()
                if ss and ss not in oa_slots:
                    oa_slots.append(ss)
        if not oa_slots:
            oa_slots = list(DEFAULT_OA_SLOTS)

        raw_slots = raw.get("slots")
        slots = []
        seen_slots = set()
        if isinstance(raw_slots, list):
            for pair in raw_slots:
                if isinstance(pair, (list, tuple)) and len(pair) >= 2:
                    s = str(pair[0] or "").strip()
                    fk = str(pair[1] or "").strip() if pair[1] is not None else ""
                    if s in oa_slots and fk and s not in seen_slots:
                        slots.append([s, fk])
                        seen_slots.add(s)

        if "nativeReady" in raw:
            native_ready = bool(raw.get("nativeReady"))
        elif mode == "slots":
            native_ready = True
        else:
            native_ready = bool(slots) or any(
                NATIVE_BADGE_RE.search(v) for v in font_labels.values()
            )

        fallback = str(raw.get("fallback", DEFAULT_V2_FALLBACK) or DEFAULT_V2_FALLBACK)
        cfg.update({
            "fonts": fonts,
            "font": font,
            "fontLabels": font_labels,
            "fontMeta": font_meta,
            "oaSlots": oa_slots,
            "slots": slots,
            "nativeReady": native_ready,
            "style": style,
            "color": color,
            "fallback": fallback,
        })
    else:
        render_mode = str(raw.get("renderMode", "auto") or "auto")
        if render_mode not in ("auto", "native", "bitmap"):
            render_mode = "auto"
        font_style = str(raw.get("fontStyle", "stick") or "stick")
        valid_fs = [x[0] for x in V1_FONT_STYLE_ITEMS]
        if font_style not in valid_fs:
            font_style = "stick"
        lpp = str(raw.get("lpp", "text/drawing2") or "text/drawing2")
        cfg.update({
            "renderMode": render_mode,
            "fontStyle": font_style,
            "lpp": lpp,
        })

    return cfg


def _format_reg_fonts_sexp(reg_fonts) -> str:
    if not reg_fonts or not isinstance(reg_fonts, (list, tuple)):
        return "nil"
    entries = []
    for item in reg_fonts:
        if isinstance(item, (list, tuple)) and len(item) >= 2:
            key = str(item[0])
            path = str(item[1])
            idx = int(item[2]) if len(item) >= 3 else 0
            entries.append(f"({skill_quote(key)} {skill_quote(path)} {idx})")
    if not entries:
        return "nil"
    return "(" + " ".join(entries) + ")"


def _format_slot_assignments_sexp(slot_assignments) -> str:
    if not slot_assignments or not isinstance(slot_assignments, (list, tuple)):
        return "nil"
    entries = []
    for item in slot_assignments:
        if isinstance(item, (list, tuple)) and len(item) >= 2:
            oa_slot = str(item[0])
            fkey = item[1]
            val = skill_quote(str(fkey)) if (fkey is not None and str(fkey) != "") else "nil"
            entries.append(f"({skill_quote(oa_slot)} {val})")
    if not entries:
        return "nil"
    return "(" + " ".join(entries) + ")"


def build_result_sexp(mode: str, result: dict) -> str:
    if mode == "slots":
        if not result or not result.get("ok"):
            return ""
        reg_fonts_sexp = _format_reg_fonts_sexp(result.get("registerFonts"))
        slots_sexp = _format_slot_assignments_sexp(result.get("slotAssignments"))
        return (
            f'((ok t) (action "apply_fonts_only") '
            f"(registerFonts {reg_fonts_sexp}) "
            f"(slotAssignments {slots_sexp}))"
        )

    if not result:
        return "((ok nil))"

    if mode == "v2" and result.get("action") == "apply_fonts_only":
        reg_fonts_sexp = _format_reg_fonts_sexp(result.get("registerFonts"))
        slots_sexp = _format_slot_assignments_sexp(result.get("slotAssignments"))
        return (
            f'((ok t) (action "apply_fonts_only") '
            f"(registerFonts {reg_fonts_sexp}) "
            f"(slotAssignments {slots_sexp}))"
        )

    if not result.get("ok"):
        return "((ok nil))"

    text_esc = utf8_to_ascii_escapes(result["text"])
    if mode == "v2":
        reg = result.get("registerFont")
        if reg and isinstance(reg, (list, tuple)) and len(reg) == 3:
            reg_sexp = (
                f"({skill_quote(str(reg[0]))} "
                f"{skill_quote(str(reg[1]))} "
                f"{int(reg[2])})"
            )
        else:
            reg_sexp = "nil"
        reg_fonts_sexp = _format_reg_fonts_sexp(result.get("registerFonts"))
        slots_sexp = _format_slot_assignments_sexp(result.get("slotAssignments"))
        fallback_str = result.get("fallback", DEFAULT_V2_FALLBACK) or DEFAULT_V2_FALLBACK
        parts = [
            "(ok t)",
            f"(text {skill_quote(text_esc)})",
            f"(font {skill_quote(str(result['font']))})",
            f"(style {skill_quote(str(result['style']))})",
            f"(color {skill_quote(str(result['color']))})",
            f"(height {format_skill_float(result['height'])})",
            f"(justify {skill_quote(str(result['justify']))})",
            f"(orient {skill_quote(str(result['orient']))})",
            f"(lineSpacing {format_skill_float(result['lineSpacing'])})",
            f"(fallback {skill_quote(str(fallback_str))})",
            f"(registerFont {reg_sexp})",
            f"(registerFonts {reg_fonts_sexp})",
            f"(slotAssignments {slots_sexp})",
        ]
        return "(" + " ".join(parts) + ")"
    else:
        parts = [
            "(ok t)",
            f"(text {skill_quote(text_esc)})",
            f"(renderMode {skill_quote(str(result['renderMode']))})",
            f"(height {format_skill_float(result['height'])})",
            f"(justify {skill_quote(str(result['justify']))})",
            f"(orient {skill_quote(str(result['orient']))})",
            f"(fontStyle {skill_quote(str(result['fontStyle']))})",
            f"(lpp {skill_quote(str(result['lpp']))})",
            f"(lineSpacing {format_skill_float(result['lineSpacing'])})",
        ]
        return "(" + " ".join(parts) + ")"


def validate_inputs(mode: str, text: str, height_str: str, ls_str: str, fallback_str: str = ""):
    """Validate form fields. Returns (err_msg_or_None, parsed_height, parsed_ls, clean_fallback)."""
    clean_text = text.replace("\r\n", "\n").replace("\r", "\n")
    if not clean_text or not clean_text.strip():
        return ("注释内容不能为空", None, None, None)

    try:
        height = float(height_str.strip())
    except (ValueError, AttributeError):
        return ("字高 (Height) 必须为有效数字", None, None, None)
    if height <= 0 or not (height < 1e9):
        return ("字高 (Height) 必须大于 0", None, None, None)

    try:
        ls = float(ls_str.strip())
    except (ValueError, AttributeError):
        return ("行距 (Line Spacing) 必须为有效数字", None, None, None)
    if ls <= 0 or not (ls < 1e6):
        return ("行距 (Line Spacing) 必须大于 0", None, None, None)

    clean_fb = DEFAULT_V2_FALLBACK
    if mode == "v2":
        fb = (fallback_str or "").strip()
        if not fb:
            clean_fb = DEFAULT_V2_FALLBACK
        else:
            if any(ord(c) < 32 or ord(c) > 126 for c in fb):
                return ("无插件提示 (Fallback) 必须为纯 ASCII 字符", None, None, None)
            clean_fb = fb

    return (None, height, ls, clean_fb)


def compute_counts(text: str) -> str:
    clean = text.replace("\r\n", "\n").replace("\r", "\n")
    chars = len(clean.replace("\n", ""))
    lines = clean.count("\n") + 1 if clean else 0
    return f"字数: {chars}  |  行数: {lines}"


def default_font_dir() -> str:
    cand = os.path.expanduser("~/.local/share/fonts")
    if os.path.isdir(cand):
        return cand
    if os.path.isdir("/usr/share/fonts"):
        return "/usr/share/fonts"
    return os.path.expanduser("~")


# ---------------------------------------------------------------------------
# Backend 1: GTK3 (Primary — native IBus/Fcitx IME + Pango CJK)
# ---------------------------------------------------------------------------

GTK_DARK_CSS = b"""
window.cn-dialog { background-color: #2b2d30; color: #e8eaed; }
window.cn-dialog label { color: #dfe1e5; }
window.cn-dialog label:disabled { color: #888c94; }
window.cn-dialog label.cn-status { color: #9aa0a6; font-size: 11px; }
window.cn-dialog label.cn-hint { color: #9aa0a6; font-size: 11px; }
window.cn-dialog label.cn-subtitle { color: #d5d9e0; font-size: 12px; font-weight: bold; }
window.cn-dialog label.cn-col-hdr { color: #aeb4be; font-size: 11px; font-weight: bold; }
window.cn-dialog label.cn-arrow { color: #9aa0a6; font-size: 14px; font-weight: bold; }
window.cn-dialog label.cn-info { color: #7cc4fa; font-size: 11px; }
window.cn-dialog label.cn-empty { color: #888c94; font-size: 12px; }
window.cn-dialog label.cn-other-hdr { color: #aeb4be; font-size: 11px; font-weight: bold; }
window.cn-dialog label.cn-other-item { color: #c4c9d1; font-size: 11px; }
window.cn-dialog label.cn-other-all { color: #81c784; font-size: 11px; }
window.cn-dialog label.cn-error { color: #ff8a80; font-weight: bold; }
window.cn-dialog separator { background-color: #42454a; min-height: 1px; }
window.cn-dialog scrolledwindow.cn-slot-scroll {
    background-color: #222427;
    border: 1px solid #44474c;
    border-radius: 4px;
}
window.cn-dialog scrolledwindow.cn-slot-scroll viewport,
window.cn-dialog scrolledwindow.cn-slot-scroll box {
    background-color: #222427;
}
window.cn-dialog scrolledwindow.cn-other-scroll {
    background-color: #232528;
    border: 1px solid #3f4247;
    border-radius: 4px;
}
window.cn-dialog scrolledwindow.cn-other-scroll viewport,
window.cn-dialog scrolledwindow.cn-other-scroll box {
    background-color: #232528;
}
window.cn-dialog textview { font-family: "Sarasa UI SC", "Noto Sans CJK SC", "Sans"; font-size: 13pt; }
window.cn-dialog textview text { background-color: #1e1f22; color: #f1f3f4; caret-color: #6ab0ff; }
window.cn-dialog entry { background-image: none; background-color: #1e1f22; color: #f1f3f4; border: 1px solid #55585a; caret-color: #6ab0ff; }
window.cn-dialog entry:disabled { background-color: #242629; color: #888c94; border-color: #3f4247; }
window.cn-dialog button { background-image: none; background-color: #3c3f41; color: #f1f3f4; border: 1px solid #5a5d61; box-shadow: none; text-shadow: none; }
window.cn-dialog button:hover { background-color: #4b4f52; }
window.cn-dialog button:active { background-color: #2e3033; }
window.cn-dialog button:disabled { background-color: #303236; color: #888c94; border-color: #42454a; }
window.cn-dialog button label { color: #f1f3f4; }
window.cn-dialog button:disabled label { color: #888c94; }
window.cn-dialog button.cn-new-btn { background-color: #323a45; border-color: #4c6482; padding: 4px 14px; }
window.cn-dialog button.cn-new-btn:hover { background-color: #3b4757; }
window.cn-dialog button.cn-new-btn:disabled { background-color: #2d2f33; border-color: #3f4247; }
window.cn-dialog button.cn-remove-btn { background-color: #383a3e; border-color: #52555a; padding: 2px 8px; min-width: 28px; }
window.cn-dialog button.cn-remove-btn:hover { background-color: #5c2b2e; border-color: #a84a4f; }
window.cn-dialog button.cn-remove-btn:hover label { color: #ffd6d6; }
window.cn-dialog combobox button.combo { background-image: none; background-color: #1e1f22; color: #f1f3f4; border: 1px solid #55585a; box-shadow: none; text-shadow: none; }
window.cn-dialog combobox button.combo:hover { background-color: #2a2c30; }
window.cn-dialog combobox button.combo:disabled { background-color: #242629; color: #888c94; border-color: #3f4247; }
window.cn-dialog combobox cellview,
window.cn-dialog combobox button.combo arrow { color: #f1f3f4; }
window.cn-dialog combobox:disabled cellview,
window.cn-dialog combobox button.combo:disabled cellview,
window.cn-dialog combobox button.combo:disabled arrow { color: #888c94; }
window.cn-dialog button.suggested-action { background-image: none; background-color: #3574f0; color: #ffffff; border: 1px solid #4c86f7; font-weight: bold; }
window.cn-dialog button.suggested-action:hover { background-color: #4280f5; }
window.cn-dialog button.suggested-action label { color: #ffffff; }
menu, .menu, window.popup, window.popup decoration, window.popup menu,
combobox window.popup, combobox window.popup menu,
window.popup scrolledwindow, window.popup viewport,
popover, popover.menu, popover.background {
    background-image: none;
    background-color: #2b2d30;
    color: #f0f2f5;
    border: 1px solid #4a4d52;
    box-shadow: none;
}
menu > arrow, window.popup menu > arrow {
    background-image: none;
    background-color: #2b2d30;
    color: #dfe1e5;
}
menu menuitem, .menu menuitem, window.popup menuitem,
combobox window.popup menuitem, popover menuitem {
    background-image: none;
    background-color: #2b2d30;
    color: #f0f2f5;
}
menu menuitem *, .menu menuitem *,
window.popup menuitem *, combobox window.popup menuitem *,
popover menuitem * {
    color: #f0f2f5;
}
menu menuitem:disabled, .menu menuitem:disabled,
window.popup menuitem:disabled, window.popup menuitem:disabled * {
    color: #888c94;
}
menu menuitem:hover, .menu menuitem:hover,
window.popup menuitem:hover, combobox window.popup menuitem:hover,
popover menuitem:hover {
    background-image: none;
    background-color: #2b79d7;
    color: #ffffff;
}
menu menuitem:hover *, .menu menuitem:hover *,
window.popup menuitem:hover *, combobox window.popup menuitem:hover *,
popover menuitem:hover * {
    color: #ffffff;
}
window.popup treeview.view, combobox window.popup treeview.view {
    background-image: none;
    background-color: #2b2d30;
    color: #f0f2f5;
}
window.popup treeview.view:selected, combobox window.popup treeview.view:selected {
    background-image: none;
    background-color: #2b79d7;
    color: #ffffff;
}
"""


def _gtk_init_and_theme():
    if os.environ.get("DISPLAY"):
        os.environ.setdefault("GDK_BACKEND", "x11")
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, GLib, Gtk

    ok_init, _ = Gtk.init_check([])
    if not ok_init:
        raise RuntimeError("GTK3 display initialization failed")

    gtk_settings = Gtk.Settings.get_default()
    if gtk_settings is not None:
        try:
            gtk_settings.set_property("gtk-application-prefer-dark-theme", True)
        except Exception:
            pass

    provider = Gtk.CssProvider()
    try:
        provider.load_from_data(GTK_DARK_CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_USER,
        )
    except Exception:
        pass

    return Gtk, Gdk, GLib


def open_gtk_slot_dialog(
    Gtk,
    Gdk,
    GLib,
    parent_win,
    state: FontSlotState,
    standalone: bool = False,
    auto_submit_ms=None,
):
    """
    Show the Plan A unified Font / TTF Slot Mapping dialog.
    Upper table: ONLY Native-eligible fonts in 新; 6 rows fit cleanly without clipping.
    Lower panel: live list of unmapped / Vector-only fonts with clear Chinese reasons.
    Returns (confirmed: bool, updated_state: FontSlotState | None).
    """
    draft = state.clone()
    outcome = {"ok": False}
    alive = {"open": True}
    suppress = {"active": False}
    row_widgets = []  # list of (orig_cb, new_cb)

    dlg = Gtk.Window(title="CNote - 字体与映射管理")
    dlg.get_style_context().add_class("cn-dialog")
    dlg.set_default_size(665, 595)
    dlg.set_border_width(14)
    if parent_win is not None and not standalone:
        dlg.set_transient_for(parent_win)
        dlg.set_modal(True)
        dlg.set_position(Gtk.WindowPosition.CENTER_ON_PARENT)
    else:
        dlg.set_position(Gtk.WindowPosition.CENTER)

    root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=9)
    dlg.add(root)

    # 1. Top bar: dynamic header on left + "添加 ttf" button on right
    top_bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    sub_lbl = Gtk.Label(label=draft.top_header_text())
    sub_lbl.set_xalign(0.0)
    sub_lbl.get_style_context().add_class("cn-subtitle")
    add_ttf_btn = Gtk.Button(label="添加 ttf")
    top_bar.pack_start(sub_lbl, True, True, 0)
    top_bar.pack_end(add_ttf_btn, False, False, 0)
    root.pack_start(top_bar, False, False, 0)

    # Shared size groups for crisp column alignment
    sg_orig = Gtk.SizeGroup(mode=Gtk.SizeGroupMode.HORIZONTAL)
    sg_arrow = Gtk.SizeGroup(mode=Gtk.SizeGroupMode.HORIZONTAL)
    sg_rm = Gtk.SizeGroup(mode=Gtk.SizeGroupMode.HORIZONTAL)

    # 2. Column headers: 原 (Cadence 槽位)  |  新 (原生可用 TTF)
    hdr_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    hdr_row.set_margin_start(10)
    hdr_row.set_margin_end(14)

    hdr_orig = Gtk.Label(label="原 (Cadence 槽位)")
    hdr_orig.set_xalign(0.0)
    hdr_orig.set_size_request(185, -1)
    hdr_orig.get_style_context().add_class("cn-col-hdr")
    sg_orig.add_widget(hdr_orig)

    hdr_arrow = Gtk.Label(label="")
    hdr_arrow.set_size_request(24, -1)
    sg_arrow.add_widget(hdr_arrow)

    hdr_new = Gtk.Label(label="新 (原生可用 TTF)")
    hdr_new.set_xalign(0.0)
    hdr_new.get_style_context().add_class("cn-col-hdr")

    hdr_rm = Gtk.Label(label="")
    hdr_rm.set_size_request(34, -1)
    sg_rm.add_widget(hdr_rm)

    hdr_row.pack_start(hdr_orig, False, False, 0)
    hdr_row.pack_start(hdr_arrow, False, False, 0)
    hdr_row.pack_start(hdr_new, True, True, 0)
    hdr_row.pack_end(hdr_rm, False, False, 0)
    root.pack_start(hdr_row, False, False, 0)

    # 3. Scrollable dynamic rows list (sized so 6 rows fit comfortably without clipping)
    scroll = Gtk.ScrolledWindow()
    scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
    scroll.set_min_content_height(268)
    scroll.get_style_context().add_class("cn-slot-scroll")

    rows_vbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
    rows_vbox.set_margin_start(8)
    rows_vbox.set_margin_end(8)
    rows_vbox.set_margin_top(8)
    rows_vbox.set_margin_bottom(8)
    scroll.add(rows_vbox)
    root.pack_start(scroll, True, True, 0)

    # 4. "+ New" button (bottom-left of row list)
    new_bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    new_row_btn = Gtk.Button(label="+ New")
    new_row_btn.get_style_context().add_class("cn-new-btn")
    new_bar.pack_start(new_row_btn, False, False, 0)
    root.pack_start(new_bar, False, False, 0)

    # 5. Lower compact info box: 其他字体 (走矢量渲染，不占 8 个原生槽位)
    other_hdr = Gtk.Label(label="其他字体 (走矢量渲染，不占 8 个原生槽位)")
    other_hdr.set_xalign(0.0)
    other_hdr.set_margin_top(2)
    other_hdr.get_style_context().add_class("cn-other-hdr")
    root.pack_start(other_hdr, False, False, 0)

    other_scroll = Gtk.ScrolledWindow()
    other_scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
    other_scroll.set_min_content_height(88)
    other_scroll.set_max_content_height(115)
    other_scroll.get_style_context().add_class("cn-other-scroll")

    other_vbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
    other_vbox.set_margin_start(10)
    other_vbox.set_margin_end(10)
    other_vbox.set_margin_top(7)
    other_vbox.set_margin_bottom(7)
    other_scroll.add(other_vbox)
    root.pack_start(other_scroll, False, False, 0)

    sep = Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL)
    root.pack_start(sep, False, False, 1)

    # 6. Footer: status bar + notice + 取消 / 确定
    footer_status = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    status_lbl = Gtk.Label(label="")
    status_lbl.set_xalign(0.0)
    status_lbl.get_style_context().add_class("cn-status")
    notice_lbl = Gtk.Label(label="")
    notice_lbl.set_xalign(1.0)
    notice_lbl.get_style_context().add_class("cn-info")
    footer_status.pack_start(status_lbl, True, True, 0)
    footer_status.pack_end(notice_lbl, False, False, 0)
    root.pack_start(footer_status, False, False, 0)

    btn_bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    cancel_btn = Gtk.Button(label="取消")
    ok_btn = Gtk.Button(label="确定")
    ok_btn.get_style_context().add_class("suggested-action")
    btn_bar.pack_end(ok_btn, False, False, 0)
    btn_bar.pack_end(cancel_btn, False, False, 0)
    root.pack_end(btn_bar, False, False, 0)

    def set_notice(msg: str):
        notice_lbl.set_text(msg or "")

    def refresh_other_fonts():
        for ch in list(other_vbox.get_children()):
            other_vbox.remove(ch)
        lines = draft.other_fonts_lines()
        all_mapped = (len(draft.unmapped_fonts()) == 0 and len(draft.font_pool) > 0)
        for text_line in lines:
            lb = Gtk.Label(label=text_line)
            lb.set_xalign(0.0)
            lb.set_line_wrap(True)
            lb.get_style_context().add_class("cn-other-all" if all_mapped else "cn-other-item")
            other_vbox.pack_start(lb, False, False, 0)
        other_vbox.show_all()

    def refresh_controls():
        sub_lbl.set_text(draft.top_header_text())
        status_lbl.set_text(draft.status_summary())
        lbl_txt, enabled = draft.new_button_spec()
        new_row_btn.set_label(lbl_txt)
        new_row_btn.set_sensitive(enabled)
        refresh_other_fonts()

    def populate_new_combo(cb, selected_key: str):
        cb.remove_all()
        elig = draft.eligible_fonts()
        for meta in elig:
            cb.append(meta["key"], meta["key"])
        elig_keys = [m["key"] for m in elig]
        if selected_key and selected_key in elig_keys:
            cb.set_active_id(selected_key)
        elif elig:
            cb.set_active(0)

    def rebuild_rows(scroll_to_bottom: bool = False):
        suppress["active"] = True
        try:
            for child in list(rows_vbox.get_children()):
                rows_vbox.remove(child)
            row_widgets.clear()

            if not draft.rows:
                hint_txt = (
                    "当前无可用原生 TTF 字体 — 所有字体自动走矢量渲染"
                    if (not draft.native_ready or not draft.eligible_fonts())
                    else "暂无原生槽位映射 — 点击下方「+ New」添加一行"
                )
                empty_lbl = Gtk.Label(label=hint_txt)
                empty_lbl.set_xalign(0.5)
                empty_lbl.set_margin_top(42)
                empty_lbl.set_margin_bottom(42)
                empty_lbl.get_style_context().add_class("cn-empty")
                rows_vbox.pack_start(empty_lbl, False, False, 0)
            else:
                for idx, pair in enumerate(draft.rows):
                    cur_slot, cur_font = pair[0], pair[1]
                    rbox = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)

                    orig_cb = Gtk.ComboBoxText()
                    orig_cb.set_size_request(185, -1)
                    for s in draft.oa_slots:
                        orig_cb.append(s, s)
                    orig_cb.set_active_id(cur_slot)
                    sg_orig.add_widget(orig_cb)

                    arrow_lbl = Gtk.Label(label="→")
                    arrow_lbl.set_size_request(24, -1)
                    arrow_lbl.get_style_context().add_class("cn-arrow")
                    sg_arrow.add_widget(arrow_lbl)

                    new_cb = Gtk.ComboBoxText()
                    new_cb.set_hexpand(True)
                    populate_new_combo(new_cb, cur_font)

                    rm_btn = Gtk.Button(label="×")
                    rm_btn.set_tooltip_text("移除此槽位映射")
                    rm_btn.set_size_request(34, -1)
                    rm_btn.get_style_context().add_class("cn-remove-btn")
                    sg_rm.add_widget(rm_btn)

                    def make_on_orig_changed(row_i):
                        def _cb(combo):
                            if suppress["active"]:
                                return
                            picked = combo.get_active_id()
                            if not picked:
                                return
                            changed, swapped_j, old_s, new_s = draft.change_row_slot(row_i, picked)
                            if not changed:
                                return
                            if swapped_j is not None and swapped_j < len(row_widgets):
                                suppress["active"] = True
                                try:
                                    row_widgets[swapped_j][0].set_active_id(old_s)
                                finally:
                                    suppress["active"] = False
                                set_notice(f"已交换槽位: {old_s} ↔ {new_s}")
                            else:
                                set_notice("")
                            refresh_controls()
                        return _cb

                    def make_on_new_changed(row_i):
                        def _cb(combo):
                            if suppress["active"]:
                                return
                            picked = combo.get_active_id()
                            if picked and draft.change_row_font(row_i, picked):
                                refresh_controls()
                        return _cb

                    def make_on_remove(row_i):
                        def _cb(_btn):
                            removed = draft.remove_row(row_i)
                            if removed:
                                set_notice(f"已移除槽位: {removed[0]}")
                            rebuild_rows()
                        return _cb

                    orig_cb.connect("changed", make_on_orig_changed(idx))
                    new_cb.connect("changed", make_on_new_changed(idx))
                    rm_btn.connect("clicked", make_on_remove(idx))

                    rbox.pack_start(orig_cb, False, False, 0)
                    rbox.pack_start(arrow_lbl, False, False, 0)
                    rbox.pack_start(new_cb, True, True, 0)
                    rbox.pack_end(rm_btn, False, False, 0)
                    rows_vbox.pack_start(rbox, False, False, 0)
                    row_widgets.append((orig_cb, new_cb))

            rows_vbox.show_all()
            refresh_controls()
        finally:
            suppress["active"] = False

        if scroll_to_bottom:
            def _scroll_end():
                if not alive["open"]:
                    return False
                adj = scroll.get_vadjustment()
                if adj is not None:
                    adj.set_value(max(0.0, adj.get_upper() - adj.get_page_size()))
                return False
            GLib.idle_add(_scroll_end)

    def on_add_ttf(_btn):
        fchooser = Gtk.FileChooserDialog(
            title="选择字体文件 (.ttf / .otf / .ttc)",
            parent=dlg,
            action=Gtk.FileChooserAction.OPEN,
        )
        fchooser.add_buttons(
            Gtk.STOCK_CANCEL, Gtk.ResponseType.CANCEL,
            Gtk.STOCK_OPEN, Gtk.ResponseType.OK,
        )
        fchooser.set_current_folder(default_font_dir())
        flt = Gtk.FileFilter()
        flt.set_name("TrueType / OpenType Fonts (*.ttf, *.otf, *.ttc)")
        for pat in ("*.ttf", "*.TTF", "*.otf", "*.OTF", "*.ttc", "*.TTC"):
            flt.add_pattern(pat)
        fchooser.add_filter(flt)
        flt_all = Gtk.FileFilter()
        flt_all.set_name("All Files")
        flt_all.add_pattern("*")
        fchooser.add_filter(flt_all)

        resp = fchooser.run()
        chosen = fchooser.get_filename() if resp == Gtk.ResponseType.OK else None
        fchooser.destroy()

        if chosen and os.path.isfile(chosen):
            added, fkey, meta = draft.add_font_file(chosen)
            if not added:
                set_notice(f"已存在: {fkey}")
                return
            if meta.get("eligible", False):
                suppress["active"] = True
                try:
                    for row_i, (_orig_cb, new_cb) in enumerate(row_widgets):
                        cur_fk = draft.rows[row_i][1] if row_i < len(draft.rows) else ""
                        populate_new_combo(new_cb, cur_fk)
                finally:
                    suppress["active"] = False
                set_notice(f"已添加: {fkey} (可进原生槽)")
            else:
                set_notice(f"已添加: {fkey} (矢量渲染)")
            refresh_controls()

    def on_new_row(_btn):
        added = draft.add_row()
        if added is None:
            return
        _idx, slot, fkey = added
        set_notice(f"已新增映射: {slot} → {fkey}")
        rebuild_rows(scroll_to_bottom=True)

    def do_cancel(*_args):
        alive["open"] = False
        outcome["ok"] = False
        dlg.destroy()
        Gtk.main_quit()

    def do_confirm(*_args):
        alive["open"] = False
        outcome["ok"] = True
        dlg.destroy()
        Gtk.main_quit()

    def on_key_press(_w, ev):
        if ev.keyval == Gdk.KEY_Escape:
            do_cancel()
            return True
        if (ev.state & Gdk.ModifierType.CONTROL_MASK) and ev.keyval in (
            Gdk.KEY_Return, Gdk.KEY_KP_Enter
        ):
            do_confirm()
            return True
        return False

    add_ttf_btn.connect("clicked", on_add_ttf)
    new_row_btn.connect("clicked", on_new_row)
    cancel_btn.connect("clicked", do_cancel)
    ok_btn.connect("clicked", do_confirm)
    dlg.connect("delete-event", lambda *_: (do_cancel(), True)[1])
    dlg.connect("key-press-event", on_key_press)

    rebuild_rows()
    dlg.show_all()

    if auto_submit_ms is not None and standalone:
        def _auto_ok():
            ok_btn.clicked()
            return False
        GLib.timeout_add(max(100, int(auto_submit_ms)), _auto_ok)

    Gtk.main()
    if outcome["ok"]:
        return (True, draft)
    return (False, None)


def run_gtk_gui(cfg: dict, auto_submit_ms=None, test_text=None):
    Gtk, Gdk, GLib = _gtk_init_and_theme()

    mode = cfg["mode"]
    if mode == "slots":
        state = FontSlotState.from_config(cfg)
        confirmed, updated = open_gtk_slot_dialog(
            Gtk, Gdk, GLib, None, state, standalone=True, auto_submit_ms=auto_submit_ms
        )
        if not confirmed or updated is None:
            return {"ok": False}
        return {
            "ok": True,
            "action": "apply_fonts_only",
            "registerFonts": list(updated.new_fonts),
            "slotAssignments": updated.full_slot_assignments(),
        }

    action = cfg["action"]
    is_edit = (action == "edit")
    title = "编辑 CNote" if is_edit else "放置 CNote"

    result_holder = {"result": None}
    slot_state = FontSlotState.from_config(cfg) if mode == "v2" else None
    mappings_dirty = {"value": False}

    win = Gtk.Window(title=title)
    win.get_style_context().add_class("cn-dialog")
    win.set_default_size(640, 525 if mode == "v2" else 490)
    win.set_border_width(12)
    win.set_position(Gtk.WindowPosition.CENTER)

    root_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
    win.add(root_box)

    if cfg["status"]:
        st_lbl = Gtk.Label(label=cfg["status"])
        st_lbl.set_xalign(0.0)
        st_lbl.set_line_wrap(True)
        st_lbl.get_style_context().add_class("cn-status")
        root_box.pack_start(st_lbl, False, False, 0)

    # Text editor section
    prompt_lbl = Gtk.Label(label="中文注释内容（支持直接中文输入 / Ctrl+V 粘贴 / 多行）：")
    prompt_lbl.set_xalign(0.0)
    root_box.pack_start(prompt_lbl, False, False, 0)

    scroll = Gtk.ScrolledWindow()
    scroll.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
    scroll.set_shadow_type(Gtk.ShadowType.IN)
    scroll.set_min_content_height(155)
    tv = Gtk.TextView()
    tv.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
    tv.set_left_margin(8)
    tv.set_right_margin(8)
    tv.set_top_margin(6)
    tv.set_bottom_margin(6)
    tbuf = tv.get_buffer()
    tbuf.set_text(cfg["text"])
    scroll.add(tv)
    root_box.pack_start(scroll, True, True, 0)

    # Live counter + shortcut hint row
    meta_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    count_lbl = Gtk.Label(label=compute_counts(cfg["text"]))
    count_lbl.set_xalign(0.0)
    count_lbl.get_style_context().add_class("cn-hint")
    hint_lbl = Gtk.Label(label="Ctrl+Enter 确认  |  Esc 取消")
    hint_lbl.set_xalign(1.0)
    hint_lbl.get_style_context().add_class("cn-hint")
    meta_row.pack_start(count_lbl, True, True, 0)
    meta_row.pack_end(hint_lbl, False, False, 0)
    root_box.pack_start(meta_row, False, False, 0)

    def get_buf_text():
        return tbuf.get_text(tbuf.get_start_iter(), tbuf.get_end_iter(), True)

    def on_buf_changed(_buf):
        count_lbl.set_text(compute_counts(get_buf_text()))

    tbuf.connect("changed", on_buf_changed)

    # Options grid
    grid = Gtk.Grid()
    grid.set_row_spacing(7)
    grid.set_column_spacing(10)
    root_box.pack_start(grid, False, False, 4)

    def make_lbl(txt):
        lb = Gtk.Label(label=txt)
        lb.set_xalign(1.0)
        return lb

    def make_combo(items, selected_key):
        cb = Gtk.ComboBoxText()
        active_idx = 0
        for idx, (k, label) in enumerate(items):
            cb.append(k, label)
            if k == selected_key:
                active_idx = idx
        cb.set_active(active_idx)
        return cb

    row = 0
    widgets = {}

    if mode == "v2":
        grid.attach(make_lbl("字体:"), 0, row, 1, 1)
        font_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        font_cb = Gtk.ComboBoxText()
        font_cb.set_hexpand(True)

        def refresh_main_font_combo(selected_key: str):
            font_cb.remove_all()
            keys = slot_state.ordered_main_font_keys()
            active_idx = 0
            for idx, fk in enumerate(keys):
                font_cb.append(fk, slot_state.main_dropdown_label(fk))
                if fk == selected_key:
                    active_idx = idx
            if keys:
                font_cb.set_active(active_idx)

        refresh_main_font_combo(cfg["font"])
        reg_btn = Gtk.Button(label="字体与映射...")
        font_box.pack_start(font_cb, True, True, 0)
        font_box.pack_end(reg_btn, False, False, 0)
        grid.attach(font_box, 1, row, 3, 1)
        widgets["font"] = font_cb
        row += 1

        # Style & Color
        grid.attach(make_lbl("渲染风格:"), 0, row, 1, 1)
        style_cb = make_combo(V2_STYLE_ITEMS, cfg["style"])
        style_cb.set_hexpand(True)
        grid.attach(style_cb, 1, row, 1, 1)
        widgets["style"] = style_cb

        grid.attach(make_lbl("颜色:"), 2, row, 1, 1)
        color_cb = make_combo(V2_COLOR_ITEMS, cfg["color"])
        color_cb.set_hexpand(True)
        grid.attach(color_cb, 3, row, 1, 1)
        widgets["color"] = color_cb
        row += 1
    else:
        grid.attach(make_lbl("渲染模式:"), 0, row, 1, 1)
        mode_cb = make_combo(V1_MODE_ITEMS, cfg["renderMode"])
        mode_cb.set_hexpand(True)
        grid.attach(mode_cb, 1, row, 1, 1)
        widgets["renderMode"] = mode_cb

        grid.attach(make_lbl("原生字体:"), 2, row, 1, 1)
        fs_cb = make_combo(V1_FONT_STYLE_ITEMS, cfg["fontStyle"])
        fs_cb.set_hexpand(True)
        grid.attach(fs_cb, 3, row, 1, 1)
        widgets["fontStyle"] = fs_cb
        row += 1

        grid.attach(make_lbl("点阵图层:"), 0, row, 1, 1)
        lpp_items = list(V1_LPP_ITEMS)
        if cfg["lpp"] not in [x[0] for x in lpp_items]:
            lpp_items.append((cfg["lpp"], cfg["lpp"]))
        lpp_cb = make_combo(lpp_items, cfg["lpp"])
        lpp_cb.set_hexpand(True)
        grid.attach(lpp_cb, 1, row, 3, 1)
        widgets["lpp"] = lpp_cb
        row += 1

    # Height (editable combo with presets) & Line Spacing
    grid.attach(make_lbl("字高 (UU):"), 0, row, 1, 1)
    h_cb = Gtk.ComboBoxText.new_with_entry()
    for hp in HEIGHT_PRESETS:
        h_cb.append_text(hp)
    h_entry = h_cb.get_child()
    h_entry.set_text(format_num_display(cfg["height"]))
    h_cb.set_hexpand(True)
    grid.attach(h_cb, 1, row, 1, 1)
    widgets["height"] = h_entry

    grid.attach(make_lbl("行距倍率:"), 2, row, 1, 1)
    ls_entry = Gtk.Entry()
    ls_entry.set_text(format_num_display(cfg["lineSpacing"]))
    ls_entry.set_hexpand(True)
    grid.attach(ls_entry, 3, row, 1, 1)
    widgets["lineSpacing"] = ls_entry
    row += 1

    # Justify & Orient
    grid.attach(make_lbl("对齐方式:"), 0, row, 1, 1)
    just_cb = make_combo([(j, j) for j in JUSTIFY_CHOICES], cfg["justify"])
    just_cb.set_hexpand(True)
    grid.attach(just_cb, 1, row, 1, 1)
    widgets["justify"] = just_cb

    grid.attach(make_lbl("方向:"), 2, row, 1, 1)
    ori_cb = make_combo([(o, o) for o in cfg["orientList"]], cfg["orient"])
    ori_cb.set_hexpand(True)
    grid.attach(ori_cb, 3, row, 1, 1)
    widgets["orient"] = ori_cb
    row += 1

    if mode == "v2":
        grid.attach(make_lbl("无插件提示:"), 0, row, 1, 1)
        fb_entry = Gtk.Entry()
        fb_entry.set_text(cfg["fallback"])
        fb_entry.set_hexpand(True)
        grid.attach(fb_entry, 1, row, 3, 1)
        widgets["fallback"] = fb_entry
        row += 1

    # Inline error / info line
    err_lbl = Gtk.Label(label="")
    err_lbl.set_xalign(0.0)
    err_lbl.set_line_wrap(True)
    err_lbl.get_style_context().add_class("cn-error")
    root_box.pack_start(err_lbl, False, False, 0)

    # 字体与映射... -> open modal Unified Font & Slot Mapping sub-dialog
    if mode == "v2":
        def on_register_ttf(_btn):
            nonlocal slot_state
            cur_sel = font_cb.get_active_id() or cfg["font"]
            confirmed, updated = open_gtk_slot_dialog(
                Gtk, Gdk, GLib, win, slot_state, standalone=False
            )
            if confirmed and updated is not None:
                slot_state = updated
                mappings_dirty["value"] = True
                target_key = updated.last_added_key or cur_sel
                refresh_main_font_combo(target_key)
                err_lbl.set_text("")

        reg_btn.connect("clicked", on_register_ttf)

    # Action buttons
    btn_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    cancel_btn = Gtk.Button(label="取消 (Esc)")
    ok_label = "确定保存 (Ctrl+Enter)" if is_edit else "确定并放置 (Ctrl+Enter)"
    ok_btn = Gtk.Button(label=ok_label)
    ok_btn.get_style_context().add_class("suggested-action")
    btn_box.pack_end(ok_btn, False, False, 0)
    btn_box.pack_end(cancel_btn, False, False, 0)
    root_box.pack_end(btn_box, False, False, 0)

    def do_cancel(*_args):
        if mode == "v2" and mappings_dirty["value"] and slot_state is not None:
            result_holder["result"] = {
                "ok": True,
                "action": "apply_fonts_only",
                "registerFonts": list(slot_state.new_fonts),
                "slotAssignments": slot_state.full_slot_assignments(),
            }
        else:
            result_holder["result"] = {"ok": False}
        win.destroy()
        Gtk.main_quit()

    def do_submit(*_args):
        text = get_buf_text()
        fb_val = widgets["fallback"].get_text() if mode == "v2" else ""
        err, h_val, ls_val, clean_fb = validate_inputs(
            mode,
            text,
            widgets["height"].get_text(),
            widgets["lineSpacing"].get_text(),
            fb_val,
        )
        if err:
            err_lbl.set_text(err)
            return
        clean_text = text.replace("\r\n", "\n").replace("\r", "\n")
        res = {
            "ok": True,
            "text": clean_text,
            "height": h_val,
            "justify": widgets["justify"].get_active_id() or "lowerLeft",
            "orient": widgets["orient"].get_active_id() or "R0",
            "lineSpacing": ls_val,
        }
        if mode == "v2":
            sel_font = widgets["font"].get_active_id() or cfg["font"]
            res.update({
                "font": sel_font,
                "style": widgets["style"].get_active_id() or "stroke",
                "color": widgets["color"].get_active_id() or "white",
                "fallback": clean_fb,
                "registerFont": slot_state.register_font_for_key(sel_font),
                "registerFonts": list(slot_state.new_fonts) if slot_state.new_fonts else None,
                "slotAssignments": (
                    slot_state.full_slot_assignments() if mappings_dirty["value"] else None
                ),
            })
        else:
            res.update({
                "renderMode": widgets["renderMode"].get_active_id() or "auto",
                "fontStyle": widgets["fontStyle"].get_active_id() or "stick",
                "lpp": widgets["lpp"].get_active_id() or "text/drawing2",
            })
        result_holder["result"] = res
        win.destroy()
        Gtk.main_quit()

    def on_key_press(_w, ev):
        if ev.keyval == Gdk.KEY_Escape:
            do_cancel()
            return True
        if (ev.state & Gdk.ModifierType.CONTROL_MASK) and ev.keyval in (
            Gdk.KEY_Return, Gdk.KEY_KP_Enter
        ):
            do_submit()
            return True
        return False

    cancel_btn.connect("clicked", do_cancel)
    ok_btn.connect("clicked", do_submit)
    win.connect("delete-event", lambda *_: (do_cancel(), True)[1])
    win.connect("key-press-event", on_key_press)
    tv.connect("key-press-event", on_key_press)

    win.show_all()
    tv.grab_focus()

    if test_text is not None:
        def apply_test_text():
            tbuf.set_text(test_text)
            return False
        GLib.timeout_add(max(50, (auto_submit_ms or 300) // 3), apply_test_text)

    if auto_submit_ms is not None:
        def trigger_auto():
            ok_btn.clicked()
            return False
        GLib.timeout_add(max(100, int(auto_submit_ms)), trigger_auto)

    Gtk.main()
    return result_holder["result"]


# ---------------------------------------------------------------------------
# Backend 2: Tkinter (Fallback — bundled in Cadence IC25.1/IC26.1 Python)
# ---------------------------------------------------------------------------

def _tk_setup_dark_style(ttk, root):
    bg_main = "#2b2d30"
    bg_input = "#1e1f22"
    fg_main = "#e8eaed"
    fg_muted = "#9aa0a6"
    fg_err = "#ff8a80"
    root.configure(bg=bg_main)

    style = ttk.Style(root)
    try:
        style.theme_use("clam")
    except Exception:
        pass
    style.configure("TFrame", background=bg_main)
    style.configure("SlotList.TFrame", background="#222427")
    style.configure("OtherList.TFrame", background="#232528")
    style.configure("TLabel", background=bg_main, foreground=fg_main, font=("Sarasa UI SC", 10))
    style.configure("Dim.TLabel", background=bg_main, foreground="#888c94", font=("Sarasa UI SC", 10))
    style.configure("Muted.TLabel", background=bg_main, foreground=fg_muted, font=("Sarasa UI SC", 9))
    style.configure("Subtitle.TLabel", background=bg_main, foreground="#d5d9e0", font=("Sarasa UI SC", 10, "bold"))
    style.configure("ColHdr.TLabel", background=bg_main, foreground="#aeb4be", font=("Sarasa UI SC", 9, "bold"))
    style.configure("Arrow.TLabel", background="#222427", foreground="#9aa0a6", font=("Sarasa UI SC", 11, "bold"))
    style.configure("Empty.TLabel", background="#222427", foreground="#888c94", font=("Sarasa UI SC", 10))
    style.configure("OtherItem.TLabel", background="#232528", foreground="#c4c9d1", font=("Sarasa UI SC", 9))
    style.configure("OtherAll.TLabel", background="#232528", foreground="#81c784", font=("Sarasa UI SC", 9))
    style.configure("Info.TLabel", background=bg_main, foreground="#7cc4fa", font=("Sarasa UI SC", 9))
    style.configure("Err.TLabel", background=bg_main, foreground=fg_err, font=("Sarasa UI SC", 10, "bold"))
    style.configure(
        "TButton",
        background="#3c3f41",
        foreground="#f1f3f4",
        bordercolor="#5a5d61",
        lightcolor="#3c3f41",
        darkcolor="#3c3f41",
        font=("Sarasa UI SC", 10),
        padding=5,
    )
    style.map(
        "TButton",
        background=[("disabled", "#303236"), ("active", "#4b4f52"), ("pressed", "#2e3033")],
        foreground=[("disabled", "#888c94"), ("active", "#ffffff")],
    )
    style.configure(
        "NewRow.TButton",
        background="#323a45",
        foreground="#f1f3f4",
        bordercolor="#4c6482",
        lightcolor="#323a45",
        darkcolor="#323a45",
        font=("Sarasa UI SC", 10),
        padding=(12, 4),
    )
    style.map(
        "NewRow.TButton",
        background=[("disabled", "#2d2f33"), ("active", "#3b4757"), ("pressed", "#2a3340")],
        foreground=[("disabled", "#888c94"), ("active", "#ffffff")],
    )
    style.configure(
        "Remove.TButton",
        background="#383a3e",
        foreground="#f1f3f4",
        bordercolor="#52555a",
        lightcolor="#383a3e",
        darkcolor="#383a3e",
        font=("Sarasa UI SC", 10),
        padding=(6, 2),
    )
    style.map(
        "Remove.TButton",
        background=[("active", "#5c2b2e"), ("pressed", "#4a2224")],
        foreground=[("active", "#ffd6d6")],
    )
    style.configure(
        "Accent.TButton",
        background="#3574f0",
        foreground="#ffffff",
        bordercolor="#4c86f7",
        lightcolor="#3574f0",
        darkcolor="#3574f0",
        font=("Sarasa UI SC", 10, "bold"),
        padding=6,
    )
    style.map(
        "Accent.TButton",
        background=[("active", "#2b62d0"), ("pressed", "#2351b0")],
        foreground=[("active", "#ffffff")],
    )
    style.configure(
        "TCombobox",
        fieldbackground=bg_input,
        background="#3c3f41",
        foreground="#f1f3f4",
        arrowcolor="#dfe1e5",
        bordercolor="#55585a",
        lightcolor="#3c3f41",
        darkcolor="#3c3f41",
        insertcolor="#6ab0ff",
        selectbackground="#3574f0",
        selectforeground="#ffffff",
        font=("Sarasa UI SC", 10),
    )
    style.map(
        "TCombobox",
        fieldbackground=[("disabled", "#242629"), ("readonly", bg_input), ("focus", bg_input), ("!disabled", bg_input)],
        background=[("disabled", "#303236"), ("readonly", "#3c3f41"), ("active", "#4b4f52")],
        foreground=[("disabled", "#888c94"), ("readonly", "#f1f3f4"), ("!disabled", "#f1f3f4")],
        arrowcolor=[("disabled", "#6e727a"), ("!disabled", "#dfe1e5")],
        selectbackground=[("readonly", bg_input)],
        selectforeground=[("readonly", "#f1f3f4")],
    )
    style.configure(
        "TEntry",
        fieldbackground=bg_input,
        foreground="#f1f3f4",
        insertcolor="#6ab0ff",
        bordercolor="#55585a",
        selectbackground="#2b79d7",
        selectforeground="#ffffff",
        font=("Sarasa UI SC", 10),
    )
    style.map(
        "TEntry",
        fieldbackground=[("disabled", "#242629")],
        foreground=[("disabled", "#888c94")],
    )
    root.option_add("*TCombobox*Listbox.background", "#2b2d30")
    root.option_add("*TCombobox*Listbox.foreground", "#f0f2f5")
    root.option_add("*TCombobox*Listbox.selectBackground", "#2b79d7")
    root.option_add("*TCombobox*Listbox.selectForeground", "#ffffff")
    root.option_add("*TCombobox*Listbox.font", ("Sarasa UI SC", 10))
    return bg_main, bg_input


def open_tk_slot_dialog(
    tk,
    ttk,
    filedialog,
    parent_root,
    state: FontSlotState,
    standalone: bool = False,
    auto_submit_ms=None,
):
    """
    Tkinter equivalent of the Plan A unified Font / TTF Slot Mapping dialog.
    Returns (confirmed: bool, updated_state: FontSlotState | None).
    """
    draft = state.clone()
    outcome = {"ok": False}
    suppress = {"active": False}
    row_controls = []  # list of (orig_var, new_var, new_cb)

    if standalone:
        dlg = parent_root
    else:
        dlg = tk.Toplevel(parent_root)
        dlg.configure(bg="#2b2d30")
        dlg.transient(parent_root)
        dlg.grab_set()

    dlg.title("CNote - 字体与映射管理")
    dlg.geometry("675x615")
    dlg.minsize(580, 500)

    outer = ttk.Frame(dlg, padding=14)
    outer.pack(fill="both", expand=True)

    # 1. Top bar
    top_bar = ttk.Frame(outer)
    top_bar.pack(side="top", fill="x", pady=(0, 8))
    header_var = tk.StringVar(value=draft.top_header_text())
    ttk.Label(top_bar, textvariable=header_var, style="Subtitle.TLabel").pack(side="left")

    # 2. Column headers
    hdr_bar = ttk.Frame(outer)
    hdr_bar.pack(side="top", fill="x", padx=(8, 22), pady=(0, 4))
    hdr_bar.columnconfigure(0, minsize=185)
    hdr_bar.columnconfigure(1, minsize=28)
    hdr_bar.columnconfigure(2, weight=1)
    hdr_bar.columnconfigure(3, minsize=38)
    ttk.Label(hdr_bar, text="原 (Cadence 槽位)", style="ColHdr.TLabel").grid(row=0, column=0, sticky="w")
    ttk.Label(hdr_bar, text="新 (原生可用 TTF)", style="ColHdr.TLabel").grid(row=0, column=2, sticky="w")

    # Pack bottom chrome BEFORE expanding list_wrap so buttons & lower panel are never clipped
    btn_bar = ttk.Frame(outer)
    btn_bar.pack(side="bottom", fill="x")

    status_bar = ttk.Frame(outer)
    status_bar.pack(side="bottom", fill="x", pady=(0, 8))
    status_var = tk.StringVar(value="")
    notice_var = tk.StringVar(value="")
    ttk.Label(status_bar, textvariable=status_var, style="Muted.TLabel").pack(side="left")
    ttk.Label(status_bar, textvariable=notice_var, style="Info.TLabel").pack(side="right")

    ttk.Separator(outer, orient="horizontal").pack(side="bottom", fill="x", pady=(4, 6))

    # Lower compact info panel: 其他字体 (走矢量渲染，不占 8 个原生槽位)
    other_wrap = tk.Frame(outer, bg="#232528", highlightbackground="#3f4247", highlightthickness=1)
    other_wrap.pack(side="bottom", fill="x", pady=(0, 4))

    other_canvas = tk.Canvas(other_wrap, bg="#232528", highlightthickness=0, bd=0, height=92)
    other_scroll = ttk.Scrollbar(other_wrap, orient="vertical", command=other_canvas.yview)
    other_canvas.configure(yscrollcommand=other_scroll.set)
    other_scroll.pack(side="right", fill="y")
    other_canvas.pack(side="left", fill="both", expand=True)

    other_inner = ttk.Frame(other_canvas, style="OtherList.TFrame", padding=(10, 6))
    other_win = other_canvas.create_window((0, 0), window=other_inner, anchor="nw")
    other_inner.bind("<Configure>", lambda _e: other_canvas.configure(scrollregion=other_canvas.bbox("all")))
    other_canvas.bind("<Configure>", lambda e: other_canvas.itemconfigure(other_win, width=e.width))

    ttk.Label(
        outer,
        text="其他字体 (走矢量渲染，不占 8 个原生槽位)",
        style="ColHdr.TLabel",
    ).pack(side="bottom", anchor="w", pady=(2, 4))

    new_bar = ttk.Frame(outer)
    new_bar.pack(side="bottom", fill="x", pady=(8, 4))
    new_row_btn = ttk.Button(new_bar, text="+ New", style="NewRow.TButton")
    new_row_btn.pack(side="left")

    # 3. Scrollable row container (sized for 6 rows comfortably without clipping)
    list_wrap = tk.Frame(outer, bg="#222427", highlightbackground="#44474c", highlightthickness=1)
    list_wrap.pack(side="top", fill="both", expand=True)

    canvas = tk.Canvas(list_wrap, bg="#222427", highlightthickness=0, bd=0, height=255)
    vscroll = ttk.Scrollbar(list_wrap, orient="vertical", command=canvas.yview)
    canvas.configure(yscrollcommand=vscroll.set)
    vscroll.pack(side="right", fill="y")
    canvas.pack(side="left", fill="both", expand=True)

    inner = ttk.Frame(canvas, style="SlotList.TFrame", padding=8)
    inner_win = canvas.create_window((0, 0), window=inner, anchor="nw")
    inner.bind("<Configure>", lambda _e: canvas.configure(scrollregion=canvas.bbox("all")))
    canvas.bind("<Configure>", lambda e: canvas.itemconfigure(inner_win, width=e.width))

    def _on_wheel(ev):
        if getattr(ev, "num", None) == 4:
            canvas.yview_scroll(-2, "units")
        elif getattr(ev, "num", None) == 5:
            canvas.yview_scroll(2, "units")
        elif getattr(ev, "delta", 0):
            canvas.yview_scroll(int(-1 * (ev.delta / 120)), "units")

    canvas.bind("<Button-4>", _on_wheel)
    canvas.bind("<Button-5>", _on_wheel)
    canvas.bind("<MouseWheel>", _on_wheel)

    def refresh_other_fonts():
        for ch in list(other_inner.winfo_children()):
            ch.destroy()
        lines = draft.other_fonts_lines()
        all_mapped = (len(draft.unmapped_fonts()) == 0 and len(draft.font_pool) > 0)
        st_name = "OtherAll.TLabel" if all_mapped else "OtherItem.TLabel"
        for text_line in lines:
            ttk.Label(other_inner, text=text_line, style=st_name, justify="left").pack(anchor="w", pady=1)
        dlg.update_idletasks()
        other_canvas.configure(scrollregion=other_canvas.bbox("all"))

    def refresh_controls():
        header_var.set(draft.top_header_text())
        status_var.set(draft.status_summary())
        lbl_txt, enabled = draft.new_button_spec()
        new_row_btn.configure(text=lbl_txt, state="normal" if enabled else "disabled")
        refresh_other_fonts()

    def rebuild_rows(scroll_to_bottom: bool = False):
        suppress["active"] = True
        try:
            for child in list(inner.winfo_children()):
                child.destroy()
            row_controls.clear()

            inner.columnconfigure(0, minsize=185)
            inner.columnconfigure(1, minsize=28)
            inner.columnconfigure(2, weight=1)
            inner.columnconfigure(3, minsize=38)

            elig_keys = [m["key"] for m in draft.eligible_fonts()]
            if not draft.rows:
                hint_txt = (
                    "当前无可用原生 TTF 字体 — 所有字体自动走矢量渲染"
                    if (not draft.native_ready or not elig_keys)
                    else "暂无原生槽位映射 — 点击下方「+ New」添加一行"
                )
                ttk.Label(inner, text=hint_txt, style="Empty.TLabel").grid(
                    row=0, column=0, columnspan=4, pady=42
                )
            else:
                for idx, pair in enumerate(draft.rows):
                    cur_slot, cur_font = pair[0], pair[1]
                    orig_var = tk.StringVar(value=cur_slot)
                    orig_cb = ttk.Combobox(
                        inner,
                        textvariable=orig_var,
                        values=list(draft.oa_slots),
                        state="readonly",
                        width=20,
                    )
                    orig_cb.grid(row=idx, column=0, sticky="ew", pady=3)

                    ttk.Label(inner, text="→", style="Arrow.TLabel", anchor="center").grid(
                        row=idx, column=1, sticky="ew", padx=4, pady=3
                    )

                    new_var = tk.StringVar(
                        value=cur_font if cur_font in elig_keys else (elig_keys[0] if elig_keys else "")
                    )
                    new_cb = ttk.Combobox(
                        inner,
                        textvariable=new_var,
                        values=list(elig_keys),
                        state="readonly",
                    )
                    new_cb.grid(row=idx, column=2, sticky="ew", pady=3)

                    def make_orig_cb(row_i, ovar):
                        def _cb(_ev=None):
                            if suppress["active"]:
                                return
                            picked = ovar.get()
                            changed, swapped_j, old_s, new_s = draft.change_row_slot(row_i, picked)
                            if not changed:
                                return
                            if swapped_j is not None and swapped_j < len(row_controls):
                                suppress["active"] = True
                                try:
                                    row_controls[swapped_j][0].set(old_s)
                                finally:
                                    suppress["active"] = False
                                notice_var.set(f"已交换槽位: {old_s} ↔ {new_s}")
                            else:
                                notice_var.set("")
                            refresh_controls()
                        return _cb

                    def make_new_cb(row_i, nvar):
                        def _cb(_ev=None):
                            if suppress["active"]:
                                return
                            fk = nvar.get()
                            if fk and draft.change_row_font(row_i, fk):
                                refresh_controls()
                        return _cb

                    def make_rm_cb(row_i):
                        def _cb():
                            removed = draft.remove_row(row_i)
                            if removed:
                                notice_var.set(f"已移除槽位: {removed[0]}")
                            rebuild_rows()
                        return _cb

                    orig_cb.bind("<<ComboboxSelected>>", make_orig_cb(idx, orig_var))
                    new_cb.bind("<<ComboboxSelected>>", make_new_cb(idx, new_var))

                    rm_btn = ttk.Button(
                        inner,
                        text="×",
                        width=3,
                        style="Remove.TButton",
                        command=make_rm_cb(idx),
                    )
                    rm_btn.grid(row=idx, column=3, sticky="e", padx=(6, 0), pady=3)
                    row_controls.append((orig_var, new_var, new_cb))

            refresh_controls()
            dlg.update_idletasks()
            canvas.configure(scrollregion=canvas.bbox("all"))
            if scroll_to_bottom:
                canvas.yview_moveto(1.0)
        finally:
            suppress["active"] = False

    def on_add_ttf():
        chosen = filedialog.askopenfilename(
            parent=dlg,
            title="选择字体文件 (.ttf / .otf / .ttc)",
            initialdir=default_font_dir(),
            filetypes=[
                ("TrueType / OpenType Fonts", "*.ttf *.TTF *.otf *.OTF *.ttc *.TTC"),
                ("All Files", "*.*"),
            ],
        )
        if chosen and os.path.isfile(chosen):
            added, fkey, meta = draft.add_font_file(chosen)
            if not added:
                notice_var.set(f"已存在: {fkey}")
                return
            if meta.get("eligible", False):
                elig_keys = [m["key"] for m in draft.eligible_fonts()]
                suppress["active"] = True
                try:
                    for row_i, (_ovar, nvar, ncb) in enumerate(row_controls):
                        cur_fk = draft.rows[row_i][1] if row_i < len(draft.rows) else ""
                        ncb["values"] = list(elig_keys)
                        if cur_fk in elig_keys:
                            nvar.set(cur_fk)
                finally:
                    suppress["active"] = False
                notice_var.set(f"已添加: {fkey} (可进原生槽)")
            else:
                notice_var.set(f"已添加: {fkey} (矢量渲染)")
            refresh_controls()

    def on_new_row():
        added = draft.add_row()
        if added is None:
            return
        _idx, slot, fkey = added
        notice_var.set(f"已新增映射: {slot} → {fkey}")
        rebuild_rows(scroll_to_bottom=True)

    def do_cancel(_ev=None):
        outcome["ok"] = False
        dlg.destroy()
        return "break"

    def do_confirm(_ev=None):
        outcome["ok"] = True
        dlg.destroy()
        return "break"

    ttk.Button(top_bar, text="添加 ttf", command=on_add_ttf).pack(side="right")
    new_row_btn.configure(command=on_new_row)

    ok_btn = ttk.Button(btn_bar, text="确定", style="Accent.TButton", command=do_confirm)
    ok_btn.pack(side="right")
    ttk.Button(btn_bar, text="取消", command=do_cancel).pack(side="right", padx=(0, 8))

    dlg.protocol("WM_DELETE_WINDOW", do_cancel)
    dlg.bind("<Escape>", do_cancel)
    dlg.bind("<Control-Return>", do_confirm)
    dlg.bind("<Control-KP_Enter>", do_confirm)

    rebuild_rows()

    if auto_submit_ms is not None and standalone:
        dlg.after(max(100, int(auto_submit_ms)), do_confirm)

    if standalone:
        dlg.mainloop()
    else:
        parent_root.wait_window(dlg)

    if outcome["ok"]:
        return (True, draft)
    return (False, None)


def run_tk_gui(cfg: dict, auto_submit_ms=None, test_text=None):
    import tkinter as tk
    from tkinter import filedialog, ttk

    mode = cfg["mode"]
    root = tk.Tk()
    _bg_main, bg_input = _tk_setup_dark_style(ttk, root)

    if mode == "slots":
        state = FontSlotState.from_config(cfg)
        confirmed, updated = open_tk_slot_dialog(
            tk, ttk, filedialog, root, state, standalone=True, auto_submit_ms=auto_submit_ms
        )
        if not confirmed or updated is None:
            return {"ok": False}
        return {
            "ok": True,
            "action": "apply_fonts_only",
            "registerFonts": list(updated.new_fonts),
            "slotAssignments": updated.full_slot_assignments(),
        }

    action = cfg["action"]
    is_edit = (action == "edit")
    title = "编辑 CNote" if is_edit else "放置 CNote"

    result_holder = {"result": None}
    slot_state = FontSlotState.from_config(cfg) if mode == "v2" else None
    mappings_dirty = {"value": False}

    root.title(title)
    root.geometry("650x545" if mode == "v2" else "620x510")
    root.minsize(540, 440)

    outer = ttk.Frame(root, padding=12)
    outer.pack(fill="both", expand=True)

    if cfg["status"]:
        st = ttk.Label(outer, text=cfg["status"], style="Muted.TLabel", wraplength=590, justify="left")
        st.pack(anchor="w", pady=(0, 6))

    ttk.Label(outer, text="中文注释内容（支持直接中文输入 / Ctrl+V 粘贴 / 多行）：").pack(anchor="w", pady=(0, 4))

    text_frame = ttk.Frame(outer)
    text_frame.pack(fill="both", expand=True)
    yscroll = ttk.Scrollbar(text_frame, orient="vertical")
    yscroll.pack(side="right", fill="y")
    txt = tk.Text(
        text_frame,
        height=7,
        wrap="word",
        font=("Sarasa UI SC", 13),
        bg=bg_input,
        fg="#f1f3f4",
        insertbackground="#6ab0ff",
        relief="solid",
        borderwidth=1,
        padx=8,
        pady=6,
        undo=True,
        yscrollcommand=yscroll.set,
    )
    txt.pack(side="left", fill="both", expand=True)
    yscroll.config(command=txt.yview)
    txt.insert("1.0", cfg["text"])

    meta_bar = ttk.Frame(outer)
    meta_bar.pack(fill="x", pady=(4, 8))
    count_var = tk.StringVar(value=compute_counts(cfg["text"]))
    ttk.Label(meta_bar, textvariable=count_var, style="Muted.TLabel").pack(side="left")
    ttk.Label(meta_bar, text="Ctrl+Enter 确认  |  Esc 取消", style="Muted.TLabel").pack(side="right")

    def on_text_modified(_ev=None):
        count_var.set(compute_counts(txt.get("1.0", "end-1c")))
        txt.edit_modified(False)

    txt.bind("<<Modified>>", on_text_modified)
    txt.bind("<KeyRelease>", lambda _e: count_var.set(compute_counts(txt.get("1.0", "end-1c"))))

    grid = ttk.Frame(outer)
    grid.pack(fill="x", pady=(0, 6))
    grid.columnconfigure(1, weight=1)
    grid.columnconfigure(3, weight=1)

    def make_mapped_combo(parent, items, selected_key):
        labels = [lbl for _, lbl in items]
        lbl_to_key = {lbl: k for k, lbl in items}
        key_to_lbl = {k: lbl for k, lbl in items}
        var = tk.StringVar(value=key_to_lbl.get(selected_key, labels[0]))
        cb = ttk.Combobox(parent, textvariable=var, values=labels, state="readonly")
        return cb, var, lbl_to_key

    row = 0
    vars_map = {}
    err_var = tk.StringVar(value="")

    if mode == "v2":
        ttk.Label(grid, text="字体:").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        font_var = tk.StringVar(value="")
        font_lbl_to_key = {}
        font_sub = ttk.Frame(grid)
        font_sub.grid(row=row, column=1, columnspan=3, sticky="ew", pady=4)
        font_cb = ttk.Combobox(font_sub, textvariable=font_var, values=[], state="readonly")
        font_cb.pack(side="left", fill="x", expand=True)

        def refresh_main_font_combo(selected_key: str):
            font_lbl_to_key.clear()
            key_to_lbl = {}
            display_vals = []
            for fk in slot_state.ordered_main_font_keys():
                disp = slot_state.main_dropdown_label(fk)
                if disp in font_lbl_to_key:
                    disp = f"{disp} ({fk})"
                key_to_lbl[fk] = disp
                font_lbl_to_key[disp] = fk
                display_vals.append(disp)
            font_cb["values"] = list(display_vals)
            if selected_key in key_to_lbl:
                font_var.set(key_to_lbl[selected_key])
            elif display_vals:
                font_var.set(display_vals[0])

        refresh_main_font_combo(cfg["font"])

        def on_reg_ttf():
            nonlocal slot_state
            cur_sel = font_lbl_to_key.get(font_var.get(), cfg["font"])
            confirmed, updated = open_tk_slot_dialog(
                tk, ttk, filedialog, root, slot_state, standalone=False
            )
            if confirmed and updated is not None:
                slot_state = updated
                mappings_dirty["value"] = True
                target_key = updated.last_added_key or cur_sel
                refresh_main_font_combo(target_key)
                err_var.set("")

        ttk.Button(font_sub, text="字体与映射...", command=on_reg_ttf).pack(side="right", padx=(6, 0))
        vars_map["font"] = (font_var, font_lbl_to_key)
        row += 1

        ttk.Label(grid, text="渲染风格:").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        st_cb, st_var, st_map = make_mapped_combo(grid, V2_STYLE_ITEMS, cfg["style"])
        st_cb.grid(row=row, column=1, sticky="ew", padx=(0, 12), pady=4)
        vars_map["style"] = (st_var, st_map)

        ttk.Label(grid, text="颜色:").grid(row=row, column=2, sticky="e", padx=(0, 6), pady=4)
        co_cb, co_var, co_map = make_mapped_combo(grid, V2_COLOR_ITEMS, cfg["color"])
        co_cb.grid(row=row, column=3, sticky="ew", pady=4)
        vars_map["color"] = (co_var, co_map)
        row += 1
    else:
        ttk.Label(grid, text="渲染模式:").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        rm_cb, rm_var, rm_map = make_mapped_combo(grid, V1_MODE_ITEMS, cfg["renderMode"])
        rm_cb.grid(row=row, column=1, sticky="ew", padx=(0, 12), pady=4)
        vars_map["renderMode"] = (rm_var, rm_map)

        ttk.Label(grid, text="原生字体:").grid(row=row, column=2, sticky="e", padx=(0, 6), pady=4)
        fs_cb, fs_var, fs_map = make_mapped_combo(grid, V1_FONT_STYLE_ITEMS, cfg["fontStyle"])
        fs_cb.grid(row=row, column=3, sticky="ew", pady=4)
        vars_map["fontStyle"] = (fs_var, fs_map)
        row += 1

        ttk.Label(grid, text="点阵图层:").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        lpp_items = list(V1_LPP_ITEMS)
        if cfg["lpp"] not in [x[0] for x in lpp_items]:
            lpp_items.append((cfg["lpp"], cfg["lpp"]))
        lp_cb, lp_var, lp_map = make_mapped_combo(grid, lpp_items, cfg["lpp"])
        lp_cb.grid(row=row, column=1, columnspan=3, sticky="ew", pady=4)
        vars_map["lpp"] = (lp_var, lp_map)
        row += 1

    # Height & Line Spacing
    ttk.Label(grid, text="字高 (UU):").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
    h_var = tk.StringVar(value=format_num_display(cfg["height"]))
    h_cb = ttk.Combobox(grid, textvariable=h_var, values=HEIGHT_PRESETS)
    h_cb.grid(row=row, column=1, sticky="ew", padx=(0, 12), pady=4)
    vars_map["height"] = h_var

    ttk.Label(grid, text="行距倍率:").grid(row=row, column=2, sticky="e", padx=(0, 6), pady=4)
    ls_var = tk.StringVar(value=format_num_display(cfg["lineSpacing"]))
    ttk.Entry(grid, textvariable=ls_var).grid(row=row, column=3, sticky="ew", pady=4)
    vars_map["lineSpacing"] = ls_var
    row += 1

    # Justify & Orient
    ttk.Label(grid, text="对齐方式:").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
    j_var = tk.StringVar(value=cfg["justify"])
    ttk.Combobox(grid, textvariable=j_var, values=JUSTIFY_CHOICES, state="readonly").grid(
        row=row, column=1, sticky="ew", padx=(0, 12), pady=4
    )
    vars_map["justify"] = j_var

    ttk.Label(grid, text="方向:").grid(row=row, column=2, sticky="e", padx=(0, 6), pady=4)
    o_var = tk.StringVar(value=cfg["orient"])
    ttk.Combobox(grid, textvariable=o_var, values=cfg["orientList"], state="readonly").grid(
        row=row, column=3, sticky="ew", pady=4
    )
    vars_map["orient"] = o_var
    row += 1

    if mode == "v2":
        ttk.Label(grid, text="无插件提示:").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        fb_var = tk.StringVar(value=cfg["fallback"])
        ttk.Entry(grid, textvariable=fb_var).grid(row=row, column=1, columnspan=3, sticky="ew", pady=4)
        vars_map["fallback"] = fb_var
        row += 1

    ttk.Label(outer, textvariable=err_var, style="Err.TLabel").pack(anchor="w", pady=(2, 4))

    def do_cancel(_ev=None):
        if mode == "v2" and mappings_dirty["value"] and slot_state is not None:
            result_holder["result"] = {
                "ok": True,
                "action": "apply_fonts_only",
                "registerFonts": list(slot_state.new_fonts),
                "slotAssignments": slot_state.full_slot_assignments(),
            }
        else:
            result_holder["result"] = {"ok": False}
        root.destroy()
        return "break"

    def do_submit(_ev=None):
        text = txt.get("1.0", "end-1c")
        fb_val = vars_map["fallback"].get() if mode == "v2" else ""
        err, h_val, ls_val, clean_fb = validate_inputs(
            mode, text, vars_map["height"].get(), vars_map["lineSpacing"].get(), fb_val
        )
        if err:
            err_var.set(err)
            return "break"
        clean_text = text.replace("\r\n", "\n").replace("\r", "\n")
        res = {
            "ok": True,
            "text": clean_text,
            "height": h_val,
            "justify": vars_map["justify"].get() or "lowerLeft",
            "orient": vars_map["orient"].get() or "R0",
            "lineSpacing": ls_val,
        }
        if mode == "v2":
            f_v, f_m = vars_map["font"]
            sel_font = f_m.get(f_v.get(), f_v.get() or cfg["font"])
            st_v, st_m = vars_map["style"]
            co_v, co_m = vars_map["color"]
            res.update({
                "font": sel_font,
                "style": st_m.get(st_v.get(), "stroke"),
                "color": co_m.get(co_v.get(), "white"),
                "fallback": clean_fb,
                "registerFont": slot_state.register_font_for_key(sel_font),
                "registerFonts": list(slot_state.new_fonts) if slot_state.new_fonts else None,
                "slotAssignments": (
                    slot_state.full_slot_assignments() if mappings_dirty["value"] else None
                ),
            })
        else:
            rm_v, rm_m = vars_map["renderMode"]
            fs_v, fs_m = vars_map["fontStyle"]
            lp_v, lp_m = vars_map["lpp"]
            res.update({
                "renderMode": rm_m.get(rm_v.get(), "auto"),
                "fontStyle": fs_m.get(fs_v.get(), "stick"),
                "lpp": lp_m.get(lp_v.get(), "text/drawing2"),
            })
        result_holder["result"] = res
        root.destroy()
        return "break"

    btn_bar = ttk.Frame(outer)
    btn_bar.pack(fill="x", pady=(6, 0))
    ok_label = "确定保存 (Ctrl+Enter)" if is_edit else "确定并放置 (Ctrl+Enter)"
    ok_btn = ttk.Button(btn_bar, text=ok_label, style="Accent.TButton", command=do_submit)
    ok_btn.pack(side="right")
    ttk.Button(btn_bar, text="取消 (Esc)", command=do_cancel).pack(side="right", padx=(0, 8))

    root.protocol("WM_DELETE_WINDOW", do_cancel)
    root.bind("<Escape>", do_cancel)
    root.bind("<Control-Return>", do_submit)
    root.bind("<Control-KP_Enter>", do_submit)
    txt.bind("<Control-Return>", do_submit)
    txt.bind("<Control-KP_Enter>", do_submit)

    txt.focus_set()

    if test_text is not None:
        def apply_test():
            txt.delete("1.0", "end")
            txt.insert("1.0", test_text)
            count_var.set(compute_counts(test_text))
        root.after(max(50, (auto_submit_ms or 300) // 3), apply_test)

    if auto_submit_ms is not None:
        root.after(max(100, int(auto_submit_ms)), do_submit)

    root.mainloop()
    return result_holder["result"]


# ---------------------------------------------------------------------------
# Self-Test (headless unit test for codec, Plan A slot state & S-exp contract)
# ---------------------------------------------------------------------------

def run_self_test() -> int:
    samples = [
        "基准电源 VDD_1V2",
        "第一行\n第二行\t10kΩ ±1% 20µA",
        'Quote "here" and backslash \\ and \\n literal',
        r"Literal \u4E2D and \\u4E2D and \U00020000",
        "ExtB 𠀀 & Emoji 😀 & Traditional 繁體龍",
    ]
    for s in samples:
        esc = utf8_to_ascii_escapes(s)
        quoted = skill_quote(esc)
        assert all(32 <= ord(c) <= 126 for c in quoted), f"Non-ASCII in quoted: {quoted!r}"
        assert "\n" not in quoted and "\r" not in quoted

    # Backward compatibility with legacy init JSON (omits reason/fontMeta/slots)
    assert normalize_config("v2", {"engine": "native"})["style"] == "stroke"
    fl_cfg = normalize_config("v2", {
        "fonts": ["sarasa-regular", "my-kaiti"],
        "font": "my-kaiti",
        "fontLabels": {
            "sarasa-regular": "sarasa-regular  [Native: stick]",
            "my-kaiti": "my-kaiti  [Vector Overlay]",
        },
    })
    assert fl_cfg["font"] == "my-kaiti"
    assert fl_cfg["nativeReady"] is True
    legacy_st = FontSlotState.from_config(fl_cfg)
    assert legacy_st.rows == [["stick", "sarasa-regular"]]
    assert legacy_st.main_dropdown_label("sarasa-regular") == "sarasa-regular  (原生: stick)"
    assert legacy_st.main_dropdown_label("my-kaiti") == "my-kaiti  (矢量渲染 · 未分配槽位)"

    # Plan A strict eligibility guard: stale non-eligible slot row filtered on load!
    rich_cfg = normalize_config("v2", {
        "oaSlots": DEFAULT_OA_SLOTS,
        "nativeReady": True,
        "slots": [
            ["stick", "sarasa-regular"],
            ["roman", "sarasa-bold"],
            ["fixed", "noto-sc"],  # stale invalid non-eligible row -> MUST be filtered!
        ],
        "fontMeta": [
            {"key": "sarasa-regular", "path": "/fonts/Sarasa-Regular.ttf", "ttcIdx": 0, "psName": "Sarasa-UI-SC-Regular", "eligible": True, "slot": "stick", "reason": ""},
            {"key": "sarasa-bold", "path": "/fonts/Sarasa-Bold.ttf", "ttcIdx": 0, "psName": "Sarasa-UI-SC-Bold", "eligible": True, "slot": "roman", "reason": ""},
            {"key": "chill-bitmap", "path": "/fonts/ChillBitmap_16px.ttf", "ttcIdx": 0, "psName": "ChillBitmap_16px", "eligible": True, "slot": None, "reason": ""},
            {"key": "noto-sc", "path": "/fonts/NotoSansCJK-Regular.ttc", "ttcIdx": 2, "psName": "", "eligible": False, "slot": None, "reason": "ttc_restart"},
            {"key": "custom-unindexed", "path": "/tmp/custom.ttf", "ttcIdx": 0, "psName": "Custom", "eligible": False, "slot": None},  # reason omitted -> inferred not_in_fc
        ],
    })
    st = FontSlotState.from_config(rich_cfg)
    assert st.rows == [["stick", "sarasa-regular"], ["roman", "sarasa-bold"]], st.rows
    assert [m["key"] for m in st.eligible_fonts()] == ["sarasa-regular", "sarasa-bold", "chill-bitmap"]
    assert st.get_meta("custom-unindexed")["reason"] == "not_in_fc"
    assert st.change_row_font(0, "noto-sc") is False  # non-eligible font blocked!

    # 1:1 main dropdown ordering & exact Chinese labels
    assert st.ordered_main_font_keys() == [
        "sarasa-regular", "sarasa-bold", "chill-bitmap", "noto-sc", "custom-unindexed"
    ]
    assert st.main_dropdown_label("sarasa-regular") == "sarasa-regular  (原生: stick)"
    assert st.main_dropdown_label("chill-bitmap") == "chill-bitmap  (矢量渲染 · 未分配槽位)"
    assert st.main_dropdown_label("noto-sc") == "noto-sc  (矢量渲染 · 重启后可进原生槽)"
    assert st.main_dropdown_label("custom-unindexed") == "custom-unindexed  (矢量渲染 · 未被字体索引)"

    # Lower panel lines
    other = st.other_fonts_lines()
    assert any("chill-bitmap" in x and "点上方 + New" in x for x in other), other
    assert any("noto-sc" in x and "重启 Virtuoso" in x for x in other), other
    assert any("custom-unindexed" in x and "未在系统字体目录" in x for x in other), other

    # Pre-IC25.1 / non-native mode
    pre_cfg = normalize_config("v2", {
        "nativeReady": False,
        "fonts": ["sarasa-regular", "noto-sc"],
    })
    pre_st = FontSlotState.from_config(pre_cfg)
    assert pre_st.rows == []
    assert pre_st.new_button_spec() == ("+ New (无可用原生字体)", False)
    assert pre_st.main_dropdown_label("sarasa-regular") == "sarasa-regular  (矢量渲染)"
    assert any("当前为矢量模式" in x for x in pre_st.other_fonts_lines())

    # Dedup on duplicate path
    added, key, _meta = st.add_font_file("/fonts/ChillBitmap_16px.ttf", probe_fn=lambda p: ("ChillBitmap_16px", 0, True))
    assert added is False and key == "chill-bitmap" and len(st.new_fonts) == 0

    # Add brand-new eligible font -> auto-suggested by + New
    added2, key2, _meta2 = st.add_font_file("/fonts/NewSong.ttf", probe_fn=lambda p: ("NewSong", 0, True))
    assert added2 is True and key2 == "newsong" and st.last_added_key == "newsong"
    new_row = st.add_row()
    assert new_row == (2, "gothic", "newsong")

    # Add unindexed font -> gets reason=not_in_fc, NOT suggested by + New (next + New picks chill-bitmap!)
    added3, key3, meta3 = st.add_font_file("/tmp/Another.ttf", probe_fn=lambda p: ("Another", 0, False))
    assert added3 is True and key3 == "another" and meta3["reason"] == "not_in_fc"
    new_row2 = st.add_row()
    assert new_row2 == (3, "fixed", "chill-bitmap")

    # Duplicate-slot swap: row 0 (stick) -> roman swaps row 1 to stick
    changed, swapped_j, old_s, new_s = st.change_row_slot(0, "roman")
    assert changed is True and swapped_j == 1 and old_s == "stick" and new_s == "roman"
    assert st.rows[0][0] == "roman" and st.rows[1][0] == "stick"

    # Fill up to 8/8 -> cap enforced, then remove_row re-enables
    while st.can_add_row():
        st.add_row()
    assert len(st.rows) == 8 and st.new_button_spec() == ("+ New (已满 8/8)", False)
    removed = st.remove_row(7)
    assert removed is not None and len(st.rows) == 7 and st.new_button_spec() == ("+ New", True)

    # Full 8-slot assignment output has unmapped slot as None
    full_assign = st.full_slot_assignments()
    assert len(full_assign) == 8
    assert dict(full_assign)[removed[0]] is None

    # S-expression contracts (pure ASCII, single-line)
    s_v2 = build_result_sexp("v2", {
        "ok": True,
        "text": "中文\n测试",
        "font": "newsong",
        "style": "stroke",
        "color": "white",
        "height": 0.1,
        "justify": "lowerLeft",
        "orient": "R0",
        "lineSpacing": 1.25,
        "fallback": DEFAULT_V2_FALLBACK,
        "registerFont": ("newsong", "/fonts/NewSong.ttf", 0),
        "registerFonts": [("newsong", "/fonts/NewSong.ttf", 0)],
        "slotAssignments": full_assign,
    })
    assert "\n" not in s_v2 and all(32 <= ord(c) <= 126 for c in s_v2)
    assert '(registerFonts (("newsong" "/fonts/NewSong.ttf" 0)))' in s_v2
    assert f'("{removed[0]}" nil)' in s_v2

    s_apply_only = build_result_sexp("v2", {
        "ok": True,
        "action": "apply_fonts_only",
        "registerFonts": [("newsong", "/fonts/NewSong.ttf", 0)],
        "slotAssignments": full_assign,
    })
    assert "\n" not in s_apply_only and all(32 <= ord(c) <= 126 for c in s_apply_only)
    assert '(action "apply_fonts_only")' in s_apply_only and "(ok t)" in s_apply_only

    s_slots_ok = build_result_sexp("slots", {
        "ok": True,
        "action": "apply_fonts_only",
        "registerFonts": None,
        "slotAssignments": full_assign,
    })
    assert '(action "apply_fonts_only")' in s_slots_ok and "(registerFonts nil)" in s_slots_ok
    assert build_result_sexp("slots", {"ok": False}) == ""

    s_v1 = build_result_sexp("v1", {
        "ok": True,
        "text": "中文\n测试",
        "renderMode": "auto",
        "height": 0.0625,
        "justify": "centerCenter",
        "orient": "R90",
        "fontStyle": "roman",
        "lpp": "device/drawing1",
        "lineSpacing": 1.25,
    })
    assert "\n" not in s_v1 and all(32 <= ord(c) <= 126 for c in s_v1)
    assert build_result_sexp("v2", {"ok": False}) == "((ok nil))"
    assert sanitize_font_key("/path/NotoSansCJK-Regular.ttc", []) == "notosanscjk-regular"
    assert sanitize_font_key("/path/Sarasa.ttf", ["sarasa"]) == "sarasa-2"
    print("SELF_TEST_PASS")
    return 0


# ---------------------------------------------------------------------------
# Main Entrypoint
# ---------------------------------------------------------------------------

def main() -> int:
    parser = argparse.ArgumentParser(description="CNote UTF-8 Chinese GUI Editor")
    parser.add_argument("--mode", choices=("v1", "v2", "slots"), default="v2")
    parser.add_argument("--backend", choices=("auto", "gtk", "tk"), default="auto")
    parser.add_argument("--init-hex", default="", help="Hex-encoded UTF-8 JSON init payload")
    parser.add_argument("--auto-submit-ms", type=int, default=None, help="Auto-click OK after ms (QA)")
    parser.add_argument("--test-text-hex", default=None, help="Hex-encoded UTF-8 text to inject in widget (QA)")
    parser.add_argument("--self-test", action="store_true", help="Run headless codec/contract self-test")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    try:
        raw_init = decode_init_hex(args.init_hex) if args.init_hex else {}
    except Exception as exc:
        sys.stderr.write(f"cn_gui.py: invalid --init-hex payload: {exc}\n")
        return 2

    test_text = None
    if args.test_text_hex is not None:
        try:
            test_text = bytes.fromhex(args.test_text_hex.strip()).decode("utf-8")
        except Exception as exc:
            sys.stderr.write(f"cn_gui.py: invalid --test-text-hex payload: {exc}\n")
            return 2

    cfg = normalize_config(args.mode, raw_init)

    backends = ["gtk", "tk"] if args.backend == "auto" else [args.backend]
    last_err = None
    result = None
    ran = False

    for bk in backends:
        try:
            if bk == "gtk":
                result = run_gtk_gui(cfg, auto_submit_ms=args.auto_submit_ms, test_text=test_text)
            else:
                result = run_tk_gui(cfg, auto_submit_ms=args.auto_submit_ms, test_text=test_text)
            ran = True
            break
        except Exception as exc:
            last_err = exc
            continue

    if not ran:
        sys.stderr.write(f"cn_gui.py: no usable GUI backend ({args.backend}): {last_err}\n")
        return 2

    sexp = build_result_sexp(args.mode, result)
    if sexp:
        sys.stdout.write(sexp + "\n")
        sys.stdout.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())
