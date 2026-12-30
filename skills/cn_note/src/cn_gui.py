#!/usr/bin/env python3
"""
cn_gui.py — Standalone Native UTF-8 Chinese GUI Editor for CNFont (v1 & v2)

Provides a clean, native UTF-8 Chinese input/edit dialog launched asynchronously
from Cadence Virtuoso via ipcBeginProcess (bypassing Virtuoso's LANG=C hiForm
limitation where typed/pasted Chinese is corrupted to '????').

Backends:
  - gtk (primary): GTK3 via PyGObject (gi 3.0 + Pango) with native IBus/Fcitx
    IME, crisp CJK rendering, and native Ctrl+V UTF-8 clipboard support.
    Launch under: env -u LD_LIBRARY_PATH LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 /usr/bin/python3
  - tk (fallback): Tkinter (Tk 8.6 in Cadence's bundled python3), zero external
    dependencies, crisp Xft CJK rendering, native UTF-8 clipboard support.
    Launch under: env LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 <cadence_python3>

Input:
  --mode v1|v2 --backend auto|gtk|tk --init-hex <hex_of_utf8_json>

Output (stdout = ONE single-line pure-ASCII SKILL S-expression):
  Cancel: ((ok nil))
  OK (v2): ((ok t) (text "...") (font "...") (style "...") (color "...")
            (height <float>) (justify "...") (orient "...") (lineSpacing <float>)
            (fallback "...") (registerFont nil|("<key>" "<path>" <ttcIdx>)))
  OK (v1): ((ok t) (text "...") (renderMode "...") (height <float>)
            (justify "...") (orient "...") (fontStyle "...") (lpp "...")
            (lineSpacing <float>))
"""

import argparse
import json
import os
import re
import sys

DEFAULT_V2_FALLBACK = "[CNNote] Install cnfont_v2 SKILL to view"
HEIGHT_PRESETS = ["0.0625", "0.075", "0.1", "0.125", "0.15", "0.2", "0.25"]
JUSTIFY_CHOICES = [
    "lowerLeft", "centerLeft", "upperLeft",
    "lowerCenter", "centerCenter", "upperCenter",
    "lowerRight", "centerRight", "upperRight",
]
ORIENT_CHOICES = ["R0", "R90", "R180", "R270", "MX", "MY"]
V2_ENGINE_ITEMS = [
    ("auto", "auto (IC25.1+ 原生TTF / 老版本矢量)"),
    ("native", "native (IC25.1+ 原生 TrueType)"),
    ("overlay", "overlay (Pre-IC25.1 矢量 + 无插件提示)"),
]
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
        height = float(raw.get("height", 0.1 if mode == "v2" else 0.0625))
        if height <= 0:
            height = 0.1 if mode == "v2" else 0.0625
    except (TypeError, ValueError):
        height = 0.1 if mode == "v2" else 0.0625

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

    if mode == "v2":
        engine = str(raw.get("engine", "auto") or "auto").strip().lower()
        if engine not in ("auto", "native", "overlay"):
            engine = "auto"
        fonts = raw.get("fonts", None)
        if not isinstance(fonts, list) or not fonts:
            fonts = ["sarasa-regular", "sarasa-bold"]
        else:
            fonts = [str(f) for f in fonts if str(f).strip()]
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
        fallback = str(raw.get("fallback", DEFAULT_V2_FALLBACK) or DEFAULT_V2_FALLBACK)
        cfg.update({
            "engine": engine,
            "fonts": fonts,
            "font": font,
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


def build_result_sexp(mode: str, result: dict) -> str:
    if not result or not result.get("ok"):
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
        fallback_str = result.get("fallback", DEFAULT_V2_FALLBACK) or DEFAULT_V2_FALLBACK
        engine_str = str(result.get("engine", "auto") or "auto").strip().lower()
        if engine_str not in ("auto", "native", "overlay"):
            engine_str = "auto"
        parts = [
            "(ok t)",
            f"(text {skill_quote(text_esc)})",
            f"(engine {skill_quote(engine_str)})",
            f"(font {skill_quote(str(result['font']))})",
            f"(style {skill_quote(str(result['style']))})",
            f"(color {skill_quote(str(result['color']))})",
            f"(height {format_skill_float(result['height'])})",
            f"(justify {skill_quote(str(result['justify']))})",
            f"(orient {skill_quote(str(result['orient']))})",
            f"(lineSpacing {format_skill_float(result['lineSpacing'])})",
            f"(fallback {skill_quote(str(fallback_str))})",
            f"(registerFont {reg_sexp})",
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
    # Normalize CRLF / CR to LF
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

def run_gtk_gui(cfg: dict, auto_submit_ms=None, test_text=None):
    # Ensure GTK3 binds to Virtuoso's X11 DISPLAY (not a stray $XDG_RUNTIME_DIR/wayland-0 socket).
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

    mode = cfg["mode"]
    action = cfg["action"]
    is_edit = (action == "edit")
    title = (
        ("CN Note v2 — 编辑中文注释" if is_edit else "CN Note v2 — 放置中文注释")
        if mode == "v2"
        else ("CN Note — 编辑中文注释" if is_edit else "CN Note — 放置中文注释")
    )

    result_holder = {"result": None}
    registered_fonts = {}  # key -> (key, path, ttcIdx)

    # High-contrast dark CSS for dialog, popup combo menus, and disabled states
    css = b"""
    window.cn-dialog { background-color: #2b2d30; color: #e8eaed; }
    window.cn-dialog label { color: #dfe1e5; }
    window.cn-dialog label:disabled { color: #888c94; }
    window.cn-dialog label.cn-status { color: #9aa0a6; font-size: 11px; }
    window.cn-dialog label.cn-hint { color: #9aa0a6; font-size: 11px; }
    window.cn-dialog label.cn-error { color: #ff8a80; font-weight: bold; }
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
    provider = Gtk.CssProvider()
    try:
        provider.load_from_data(css)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_USER,
        )
    except Exception:
        pass

    win = Gtk.Window(title=title)
    win.get_style_context().add_class("cn-dialog")
    win.set_default_size(620, 560 if mode == "v2" else 490)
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

    v2_overlay_widgets = []

    if mode == "v2":
        # Render Engine selector (top of v2 parameters)
        grid.attach(make_lbl("渲染引擎:"), 0, row, 1, 1)
        eng_cb = make_combo(V2_ENGINE_ITEMS, cfg["engine"])
        eng_cb.set_hexpand(True)
        grid.attach(eng_cb, 1, row, 3, 1)
        widgets["engine"] = eng_cb
        row += 1

        # Font dropdown + "注册 .ttf..." button
        font_lbl = make_lbl("外部字体:")
        grid.attach(font_lbl, 0, row, 1, 1)
        font_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        font_cb = Gtk.ComboBoxText()
        font_list = list(cfg["fonts"])
        active_fi = 0
        for idx, fk in enumerate(font_list):
            font_cb.append(fk, fk)
            if fk == cfg["font"]:
                active_fi = idx
        font_cb.set_active(active_fi)
        font_cb.set_hexpand(True)
        reg_btn = Gtk.Button(label="注册 .ttf...")
        font_box.pack_start(font_cb, True, True, 0)
        font_box.pack_end(reg_btn, False, False, 0)
        grid.attach(font_box, 1, row, 3, 1)
        widgets["font"] = font_cb
        v2_overlay_widgets.extend([font_lbl, font_cb, reg_btn])
        row += 1

        # Style & Color
        grid.attach(make_lbl("渲染风格:"), 0, row, 1, 1)
        style_cb = make_combo(V2_STYLE_ITEMS, cfg["style"])
        style_cb.set_hexpand(True)
        grid.attach(style_cb, 1, row, 1, 1)
        widgets["style"] = style_cb

        color_lbl = make_lbl("颜色:")
        grid.attach(color_lbl, 2, row, 1, 1)
        color_cb = make_combo(V2_COLOR_ITEMS, cfg["color"])
        color_cb.set_hexpand(True)
        grid.attach(color_cb, 3, row, 1, 1)
        widgets["color"] = color_cb
        v2_overlay_widgets.extend([color_lbl, color_cb])
        row += 1
    else:
        # v1 Mode & Native Font Style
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

        # v1 Bitmap LPP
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
        fb_lbl = make_lbl("无插件提示:")
        grid.attach(fb_lbl, 0, row, 1, 1)
        fb_entry = Gtk.Entry()
        fb_entry.set_text(cfg["fallback"])
        fb_entry.set_hexpand(True)
        grid.attach(fb_entry, 1, row, 3, 1)
        widgets["fallback"] = fb_entry
        v2_overlay_widgets.extend([fb_lbl, fb_entry])
        row += 1

        def sync_v2_engine_sensitivity(*_args):
            en_overlay = (widgets["engine"].get_active_id() != "native")
            for w in v2_overlay_widgets:
                w.set_sensitive(en_overlay)

        widgets["engine"].connect("changed", sync_v2_engine_sensitivity)
        sync_v2_engine_sensitivity()

    # Inline error / info line
    err_lbl = Gtk.Label(label="")
    err_lbl.set_xalign(0.0)
    err_lbl.set_line_wrap(True)
    err_lbl.get_style_context().add_class("cn-error")
    root_box.pack_start(err_lbl, False, False, 0)

    # Register .ttf handler for v2
    if mode == "v2":
        def on_register_ttf(_btn):
            dlg = Gtk.FileChooserDialog(
                title="选择外部中文字体文件 (.ttf / .otf / .ttc)",
                parent=win,
                action=Gtk.FileChooserAction.OPEN,
            )
            dlg.add_buttons(
                Gtk.STOCK_CANCEL, Gtk.ResponseType.CANCEL,
                Gtk.STOCK_OPEN, Gtk.ResponseType.OK,
            )
            dlg.set_current_folder(default_font_dir())
            flt = Gtk.FileFilter()
            flt.set_name("TrueType / OpenType Fonts (*.ttf, *.otf, *.ttc)")
            for pat in ("*.ttf", "*.TTF", "*.otf", "*.OTF", "*.ttc", "*.TTC"):
                flt.add_pattern(pat)
            dlg.add_filter(flt)
            flt_all = Gtk.FileFilter()
            flt_all.set_name("All Files")
            flt_all.add_pattern("*")
            dlg.add_filter(flt_all)
            resp = dlg.run()
            chosen = dlg.get_filename() if resp == Gtk.ResponseType.OK else None
            dlg.destroy()
            if chosen and os.path.isfile(chosen):
                fkey = sanitize_font_key(chosen, font_list)
                font_list.append(fkey)
                registered_fonts[fkey] = (fkey, chosen, 0)
                font_cb.append(fkey, f"{fkey}  [新]")
                font_cb.set_active_id(fkey)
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
        result_holder["result"] = {"ok": False}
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
                "engine": widgets["engine"].get_active_id() or "auto",
                "font": sel_font,
                "style": widgets["style"].get_active_id() or "stroke",
                "color": widgets["color"].get_active_id() or "white",
                "fallback": clean_fb,
                "registerFont": registered_fonts.get(sel_font),
            })
        else:
            res.update({
                "renderMode": widgets["renderMode"].get_active_id() or "auto",
                "fontStyle": widgets["fontStyle"].get_active_id() or "stick",
                "lpp": widgets["lpp"].get_active_id() or "text/drawing2",
            })
        result_holder["result"] = res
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

def run_tk_gui(cfg: dict, auto_submit_ms=None, test_text=None):
    import tkinter as tk
    from tkinter import filedialog, ttk

    mode = cfg["mode"]
    action = cfg["action"]
    is_edit = (action == "edit")
    title = (
        ("CN Note v2 — 编辑中文注释" if is_edit else "CN Note v2 — 放置中文注释")
        if mode == "v2"
        else ("CN Note — 编辑中文注释" if is_edit else "CN Note — 放置中文注释")
    )

    result_holder = {"result": None}
    registered_fonts = {}

    root = tk.Tk()
    root.title(title)
    root.geometry("640x580" if mode == "v2" else "620x510")
    root.minsize(520, 440)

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
    style.configure("TLabel", background=bg_main, foreground=fg_main, font=("Sarasa UI SC", 10))
    style.configure("Dim.TLabel", background=bg_main, foreground="#888c94", font=("Sarasa UI SC", 10))
    style.configure("Muted.TLabel", background=bg_main, foreground=fg_muted, font=("Sarasa UI SC", 9))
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

    outer = ttk.Frame(root, padding=12)
    outer.pack(fill="both", expand=True)

    if cfg["status"]:
        st = ttk.Label(outer, text=cfg["status"], style="Muted.TLabel", wraplength=580, justify="left")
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

    tk_v2_overlay_labels = []
    tk_v2_overlay_combos = []
    tk_v2_overlay_normal = []

    if mode == "v2":
        ttk.Label(grid, text="渲染引擎:").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        eng_cb, eng_var, eng_map = make_mapped_combo(grid, V2_ENGINE_ITEMS, cfg["engine"])
        eng_cb.grid(row=row, column=1, columnspan=3, sticky="ew", pady=4)
        vars_map["engine"] = (eng_var, eng_map)
        row += 1

        font_lbl = ttk.Label(grid, text="外部字体:")
        font_lbl.grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        font_list = list(cfg["fonts"])
        font_var = tk.StringVar(value=cfg["font"])
        font_sub = ttk.Frame(grid)
        font_sub.grid(row=row, column=1, columnspan=3, sticky="ew", pady=4)
        font_cb = ttk.Combobox(font_sub, textvariable=font_var, values=font_list, state="readonly")
        font_cb.pack(side="left", fill="x", expand=True)

        def on_reg_ttf():
            chosen = filedialog.askopenfilename(
                parent=root,
                title="选择外部中文字体文件 (.ttf / .otf / .ttc)",
                initialdir=default_font_dir(),
                filetypes=[
                    ("TrueType / OpenType Fonts", "*.ttf *.TTF *.otf *.OTF *.ttc *.TTC"),
                    ("All Files", "*.*"),
                ],
            )
            if chosen and os.path.isfile(chosen):
                fkey = sanitize_font_key(chosen, font_list)
                font_list.append(fkey)
                registered_fonts[fkey] = (fkey, chosen, 0)
                font_cb["values"] = font_list
                font_var.set(fkey)
                err_var.set("")

        reg_btn = ttk.Button(font_sub, text="注册 .ttf...", command=on_reg_ttf)
        reg_btn.pack(side="right", padx=(6, 0))
        vars_map["font"] = font_var
        tk_v2_overlay_labels.append(font_lbl)
        tk_v2_overlay_combos.append(font_cb)
        tk_v2_overlay_normal.append(reg_btn)
        row += 1

        ttk.Label(grid, text="渲染风格:").grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        st_cb, st_var, st_map = make_mapped_combo(grid, V2_STYLE_ITEMS, cfg["style"])
        st_cb.grid(row=row, column=1, sticky="ew", padx=(0, 12), pady=4)
        vars_map["style"] = (st_var, st_map)

        color_lbl = ttk.Label(grid, text="颜色:")
        color_lbl.grid(row=row, column=2, sticky="e", padx=(0, 6), pady=4)
        co_cb, co_var, co_map = make_mapped_combo(grid, V2_COLOR_ITEMS, cfg["color"])
        co_cb.grid(row=row, column=3, sticky="ew", pady=4)
        vars_map["color"] = (co_var, co_map)
        tk_v2_overlay_labels.append(color_lbl)
        tk_v2_overlay_combos.append(co_cb)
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
        fb_lbl = ttk.Label(grid, text="无插件提示:")
        fb_lbl.grid(row=row, column=0, sticky="e", padx=(0, 6), pady=4)
        fb_var = tk.StringVar(value=cfg["fallback"])
        fb_entry = ttk.Entry(grid, textvariable=fb_var)
        fb_entry.grid(row=row, column=1, columnspan=3, sticky="ew", pady=4)
        vars_map["fallback"] = fb_var
        tk_v2_overlay_labels.append(fb_lbl)
        tk_v2_overlay_normal.append(fb_entry)
        row += 1

        def sync_tk_engine_state(_ev=None):
            e_var, e_map = vars_map["engine"]
            is_native = (e_map.get(e_var.get(), "auto") == "native")
            lbl_style = "Dim.TLabel" if is_native else "TLabel"
            cb_state = "disabled" if is_native else "readonly"
            w_state = "disabled" if is_native else "normal"
            for lb in tk_v2_overlay_labels:
                lb.configure(style=lbl_style)
            for cb in tk_v2_overlay_combos:
                cb.configure(state=cb_state)
            for w in tk_v2_overlay_normal:
                w.configure(state=w_state)

        eng_cb.bind("<<ComboboxSelected>>", sync_tk_engine_state)
        sync_tk_engine_state()

    ttk.Label(outer, textvariable=err_var, style="Err.TLabel").pack(anchor="w", pady=(2, 4))

    def do_cancel(_ev=None):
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
            sel_font = vars_map["font"].get() or cfg["font"]
            eng_v, eng_m = vars_map["engine"]
            st_v, st_m = vars_map["style"]
            co_v, co_m = vars_map["color"]
            res.update({
                "engine": eng_m.get(eng_v.get(), "auto"),
                "font": sel_font,
                "style": st_m.get(st_v.get(), "stroke"),
                "color": co_m.get(co_v.get(), "white"),
                "fallback": clean_fb,
                "registerFont": registered_fonts.get(sel_font),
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
# Self-Test (headless unit test for codec & S-expression contract)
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
    # Check v2 + v1 sexp formatting
    assert normalize_config("v2", {})["engine"] == "auto"
    assert normalize_config("v2", {"engine": "native"})["engine"] == "native"
    assert normalize_config("v2", {"engine": "overlay"})["engine"] == "overlay"
    assert normalize_config("v2", {"engine": "bogus"})["engine"] == "auto"
    s_v2 = build_result_sexp("v2", {
        "ok": True,
        "text": "中文\n测试",
        "engine": "native",
        "font": "sarasa-regular",
        "style": "stroke",
        "color": "white",
        "height": 0.1,
        "justify": "lowerLeft",
        "orient": "R0",
        "lineSpacing": 1.25,
        "fallback": DEFAULT_V2_FALLBACK,
        "registerFont": ("my-font", "/tmp/My Font.ttf", 0),
    })
    assert "\n" not in s_v2 and all(32 <= ord(c) <= 126 for c in s_v2)
    assert '(engine "native")' in s_v2, f"Missing engine in s_v2: {s_v2}"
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
    parser = argparse.ArgumentParser(description="CNFont UTF-8 Chinese GUI Editor")
    parser.add_argument("--mode", choices=("v1", "v2"), default="v2")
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
    sys.stdout.write(sexp + "\n")
    sys.stdout.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())
