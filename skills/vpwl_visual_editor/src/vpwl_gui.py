#!/usr/bin/env python3
"""Cadence Virtuoso IC25.1 — Minimalist Visual VPWL / VPWLF Editor (GTK3 + Cairo)."""
import argparse, codecs, errno, json, math, os, random, re, sys, tempfile
import cairo, gi

for _m, _v in (("Gtk", "3.0"), ("Gdk", "3.0"), ("Pango", "1.0"), ("PangoCairo", "1.0")):
    gi.require_version(_m, _v)
from gi.repository import Gdk, GLib, Gtk, Pango, PangoCairo  # noqa: E402

try:
    gi.require_version("GdkX11", "3.0")
    from gi.repository import GdkX11  # noqa: E402
except Exception:
    GdkX11 = None

MODS = (
    "td", "vo", "scale", "stretch", "pwlperiod", "twidth", "edgetype", "vdc",
    "abstime", "rms", "fundname", "pwlfilter", "rolloff", "pwlbandwidth",
)
MOD_SPECS = {
    "td": ("td", "t", None,
           "Delay Time (td)",
           "Shifts the entire waveform in time (positive delays it, negative advances it).\nFormula: effective time = td + time \u00d7 stretch\nDefault: 0 s \u00b7 Units: time (e.g. 10n, 1u)"),
    "vo": ("vo", "v", None,
           "Offset Voltage (vo)",
           "Adds a constant voltage offset to every point (applied after RMS and Scale).\nDefault: 0 V \u00b7 Units: voltage (e.g. 0.5, -200m)"),
    "scale": ("scale", "g", None,
              "Voltage Scale Factor (scale)",
              "Multiplies all waveform voltages by this factor (negative values invert it).\nDefault: 1 \u00b7 Plain number (no unit letters like V or s)"),
    "stretch": ("stretch", "g", None,
                "Time Scale Factor (stretch)",
                "Stretches or compresses all timestamps horizontally (also scales Period and Wrap Width).\nDefault: 1 \u00b7 Plain number > 0 (e.g. 2 doubles duration, 0.5 halves it)"),
    "pwlperiod": ("period", "t", None,
                  "Repeat Period (pwlperiod)",
                  "Repeats the waveform every period (scaled by stretch).\nDefault: off (runs once) \u00b7 Units: time > 0 (e.g. 100n)\nHolds the last voltage until just before the repeat, then ramps linearly back to the first point over twidth."),
    "twidth": ("twidth", "t", None,
               "Transition Width (twidth)",
               "Linear ramp duration when wrapping from the end of one period back to the start of the next.\nDefault: Period / 1000 \u00b7 Units: time (0 or greater, and smaller than Period)"),
    "edgetype": ("edge", "c", (("", "default"), ("linear", "linear"), ("halfsine", "halfsine")),
                 "Edge Shape (edgetype)",
                 "How points are connected between samples.\nDefault: linear \u00b7 Choices: default, linear, halfsine\n\u2022 linear: straight lines between points\n\u2022 halfsine: smooth S-curve transitions (ideal for XO, LC ringing, chirps)"),
    "vdc": ("vdc", "v", None,
            "DC Operating Voltage (vdc)",
            "Voltage used for DC operating-point analysis only (does not shift the transient waveform).\nDefault: uses voltage at t = 0 \u00b7 Units: voltage (e.g. 0.9, 0)"),
    "abstime": ("abstime", "c", (("", "default"), ("1", "1 (Abs)"), ("0", "0 (\u0394t)")),
                "Time Mode (abstime)",
                "Controls whether each point's time is measured from t = 0 or as a step from the previous point.\nDefault: 1 (Absolute)\n\u2022 1 (Abs): each time is measured from t = 0 and must stay increasing\n\u2022 0 (\u0394t): each time is the step duration after the previous point"),
    "rms": ("rms", "v", None,
            "Target RMS Voltage (rms)",
            "Rescales waveform amplitude so its RMS value between the first and last point matches this target.\nDefault: off (no rescaling) \u00b7 Units: voltage (0 or greater, e.g. 500m)"),
    "fundname": ("fund", "raw", None,
                 "Fundamental Tone Name (fundname)",
                 "Optional tone name for the repeat frequency (1 / pwlperiod) in SpectreRF qpss or envlp analyses.\nDefault: unset \u00b7 Plain text label (e.g. rf, lo)"),
    "pwlfilter": ("filter", "c", (("", "default"), ("none", "none"), ("nrc", "nrc")),
                  "Cosine Filter (pwlfilter)",
                  "Baseband interpolation filter for SpectreRF / FastEnvlp simulations.\nDefault: none \u00b7 Choices: default, none, nrc\n\u2022 nrc: Raised-Cosine filter for evenly spaced samples (reveals Rolloff and Bandwidth)"),
    "rolloff": ("rolloff", "g", None,
                "Raised-Cosine Rolloff (rolloff)",
                "Controls how sharp the raised-cosine filter transition is (used when filter = nrc).\nDefault: 0.2 \u00b7 Plain number between 0 and 1 (0 = sharpest sinc, 1 = gentlest cosine)"),
    "pwlbandwidth": ("bw", "f", None,
                     "Signal Bandwidth (pwlbandwidth)",
                     "Input baseband bandwidth for the raised-cosine filter (used when filter = nrc).\nDefault: unset \u00b7 Units: frequency > 0 (e.g. 100M, 20MHz)\nFor best results, space samples evenly by 1 / (2 \u00d7 bandwidth)."),
}
MOD_NAMES = {
    "td": ("Delay (td)", "10n"),
    "vo": ("Offset (vo)", "0.5"),
    "scale": ("Scale", "1.5"),
    "stretch": ("Time Scale (stretch)", "2"),
    "pwlperiod": ("Period (pwlperiod)", "100n"),
    "twidth": ("Transition Width (twidth)", "5n"),
    "edgetype": ("Edge Shape (edgetype)", "linear"),
    "vdc": ("DC Voltage (vdc)", "0.9"),
    "abstime": ("Time Mode (abstime)", "1"),
    "rms": ("Target RMS (rms)", "0.5"),
    "fundname": ("Tone Name (fundname)", "rf"),
    "pwlfilter": ("Filter (pwlfilter)", "nrc"),
    "rolloff": ("Rolloff", "0.2"),
    "pwlbandwidth": ("Bandwidth (pwlbandwidth)", "100M"),
}
SI_P = ("a", "f", "p", "n", "u", "m", "", "k", "M", "G", "T", "P")
SPECTRE_SI_OK = frozenset(("P", "T", "G", "M", "K", "k", "%", "c", "m", "u", "n", "p", "f", "a"))
VPWLF_CAP = 5000
SI_M = {
    "y": 1e-24, "z": 1e-21, "a": 1e-18, "f": 1e-15, "p": 1e-12, "n": 1e-9,
    "u": 1e-6, "\u00b5": 1e-6, "m": 1e-3, "c": 1e-2, "%": 1e-2,
    "": 1.0, "_": 1.0, "k": 1e3, "K": 1e3, "M": 1e6, "meg": 1e6,
    "G": 1e9, "T": 1e12, "P": 1e15, "E": 1e18, "Z": 1e21, "Y": 1e24,
}
UNITS = tuple((p + "s", SI_M[p]) for p in ("p", "n", "u", "m", ""))
_NUM = re.compile(r"^\s*([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)\s*([Mm][Ee][Gg]|[yzafpnu\u00b5mc%kKMGTPZY_]|E)?\s*([Ss][Ee][Cc]|[Ss]|[Vv]|[Hh][Zz])?\s*$")
_EXPR_OK = re.compile(r"^[A-Za-z0-9_.*+\-/() \t\"'\u00b5,?:><=!^%&|]+$")
_QSTR = re.compile(r'"[^"]*"|\'[^\']*\'')
_SCI = re.compile(r"(?<![A-Za-z0-9_.])(?:\d+(?:\.\d*)?|\.\d+)[eE][+-]?\d+(?![A-Za-z0-9_.])")
_NUMTOK = re.compile(r"(?<![A-Za-z0-9_])(?:\d|\.\d)[A-Za-z0-9_.\u00b5%]*")
FM, FS = "DejaVu Sans Mono ", "Liberation Sans "


def norm_theme(val):
    return "light" if isinstance(val, str) and val.strip().lower() == "light" else "dark"


THEMES = {
    "dark": {
        "gtk_dark": True, "win_bg": "#4b4b4b", "fg": "#e8ecf5", "red": "#cc0000", "bar_bg": "#3e3e3e", "tb_bg": "#444444",
        "bdr_dk": "#252525", "bdr": "#707070", "bdr_hov": "#8c8c8c", "bdr_sub": "#606060", "brand_fg": "#ffffff",
        "inst_fg": "#64aec1", "inp_bg": "#353535", "inp_foc_bg": "#2f3338", "inp_dis_bg": "#3d3d3d", "inp_dis_fg": "#7a808a",
        "inp_dis_bdr": "#555555", "sym_fg": "#7ad0e6", "accent": "#64aec1", "act_bg": "#31515e", "act_fg": "#ffffff",
        "sel_bg": "#355866", "sel_fg": "#ffffff", "btn_bg": "#505050", "btn_fg": "#eef1f7", "btn_hov_bg": "#5f5f5f",
        "btn_hov_fg": "#ffffff", "btn_dis_bg": "#424242", "btn_dis_fg": "#888888", "btn_dis_bdr": "#555555",
        "rb_fg": "#d6dce6", "rb_bdr": "#646464", "ok_bg": "#b81d24", "ok_bdr": "#e04a50", "ok_hov_bg": "#d4242c",
        "ok_hov_bdr": "#ff6b70", "ok_dis_bg": "#553535", "ok_dis_fg": "#a08080", "ok_dis_bdr": "#704848",
        "err_bar_bg": "#521d1d", "err_bar_bdr": "#cc0000", "err_txt_fg": "#ffd2d2", "fix_bg": "#7a2525", "fix_fg": "#ffffff",
        "fix_bdr": "#d85050", "fix_hov_bg": "#992e2e", "fix_hov_bdr": "#ff7878", "mid_fg": "#fffe66", "mdim_fg": "#8a909a",
        "modl_fg": "#7ec4d6", "b_warn_bg": "#4a3b20", "b_warn_fg": "#ffcf66", "b_warn_bdr": "#c98c24",
        "b_lim_bg": "#552222", "b_lim_fg": "#ff9999", "b_lim_bdr": "#cc0000", "cbox_bg": "#0d1014",
        "tv_hdr_bg": "#424242", "tv_hdr_fg": "#d8dde6", "tv_hdr_bdr": "#595959", "tv_grid": "#4f4f4f",
        "mbox_bg": "#424242", "mbox_bdr": "#5c5c5c", "st_info": "#b8bec9", "st_ok": "#5ee69c", "st_warn": "#ffcf66",
        "st_err": "#ff8585", "sb_bg": "#333333", "sb_sl": "#666666", "vs_bg": "#626262", "tt_bg": "#2b2e33", "tt_fg": "#e8ecf5",
        "tv_fg": "#e8ecf5", "tv_dim": "#8f96a3", "tv_sym": "#64aec1", "tv_err": "#ff8080",
        "tv_bg": "#353535", "tv_err_bg": "#4d2222", "tv_idx": "#9aa3b0",
        "pbar_bg": "#364249", "pbar_bdr": "#252525", "ptag_bg": "#2a3e48", "ptag_bdr": "#64aec1", "ptag_fg": "#ffffff",
        "plbl_fg": "#b8d8e2", "pinp_bg": "#2c3338", "pinp_bdr": "#5f7682", "perr_bg": "#4d2222", "perr_bdr": "#ff5555",
        "qm_bg": "#373c41", "qm_fg": "#9bb3bf", "qm_bdr": "#5a666f", "qm_hov_bg": "#2e5463", "qm_hov_fg": "#ffffff", "qm_hov_bdr": "#64aec1",
        "hp_bg": "#22262b", "hp_fg": "#dce2ec", "hp_t_fg": "#7ad0e6", "hp_sep": "#3b454f",
        "c_out": (0.05, 0.06, 0.08), "c_bg": (0.04, 0.05, 0.065), "c_fg": (0.88, 0.92, 0.96),
        "c_grd_min": (0.50, 0.64, 0.78, 0.08), "c_grd_maj": (0.50, 0.64, 0.78, 0.17),
        "c_grd_zero": (0.50, 0.64, 0.78, 0.38), "c_frame": (0.50, 0.64, 0.78, 0.65),
        "c_cg": (0.0, 0.80, 0.40), "c_fill_a": (0.17, 0.02), "c_glow_a": 0.20,
        "c_cy": (1.0, 0.996, 0.0), "c_cy_txt": (1.0, 0.996, 0.0, 0.95),
        "c_cc": (0.392, 0.682, 0.757), "c_co": (0.996, 0.502, 0.0), "c_cr": (1.0, 0.23, 0.23),
        "c_pil_bg": (0.13, 0.22, 0.28, 0.94), "c_pil_fg": (0.88, 0.92, 0.96, 1.0),
        "c_axpil_bg": (0.13, 0.22, 0.28, 0.96), "c_axpil_fg": (1.0, 1.0, 1.0, 1.0),
        "c_v_stroke": (1.0, 1.0, 1.0, 0.95), "c_dot_in": (0.75, 1.0, 0.88, 1.0), "c_dot_bad": (1.0, 0.78, 0.78, 1.0),
        "c_plus_fg": (1.0, 1.0, 1.0, 0.95), "c_xhair": (0.88, 0.92, 0.96, 0.25),
        "c_hud_bg": (0.10, 0.13, 0.17, 0.92), "c_hud_fg": (1.0, 0.996, 0.70, 1.0),
        "c_hud_lim_bg": (0.18, 0.09, 0.10, 0.94), "c_hud_lim_fg": (1.0, 0.80, 0.80, 1.0),
        "c_ax_hov": (0.392, 0.682, 0.757, 0.16), "c_ax_line": (0.392, 0.682, 0.757, 0.95), "c_ax_txt": (0.58, 0.86, 0.94, 0.96),
    },
    "light": {
        "gtk_dark": False, "win_bg": "#f6f6f6", "fg": "#1e1e1e", "red": "#cc0000", "bar_bg": "#e6e6e6", "tb_bg": "#efefef",
        "bdr_dk": "#b8b8b8", "bdr": "#a8a8a8", "bdr_hov": "#8c8c8c", "bdr_sub": "#b8b8b8", "brand_fg": "#111111",
        "inst_fg": "#075985", "inp_bg": "#ffffff", "inp_foc_bg": "#ffffff", "inp_dis_bg": "#ececec", "inp_dis_fg": "#8c8c8c",
        "inp_dis_bdr": "#c4c4c4", "sym_fg": "#0369a1", "accent": "#0369a1", "act_bg": "#d0e3f2", "act_fg": "#0c4a6e",
        "sel_bg": "#cfe4f8", "sel_fg": "#0f172a", "btn_bg": "#e6e6e6", "btn_fg": "#1e1e1e", "btn_hov_bg": "#dce4ec",
        "btn_hov_fg": "#111111", "btn_dis_bg": "#ededed", "btn_dis_fg": "#8c8c8c", "btn_dis_bdr": "#c8c8c8",
        "rb_fg": "#1e1e1e", "rb_bdr": "#a8a8a8", "ok_bg": "#cc0000", "ok_bdr": "#a30000", "ok_hov_bg": "#e01414",
        "ok_hov_bdr": "#b80000", "ok_dis_bg": "#dfb5b5", "ok_dis_fg": "#7a4a4a", "ok_dis_bdr": "#c99c9c",
        "err_bar_bg": "#fde8e8", "err_bar_bdr": "#dc2626", "err_txt_fg": "#991b1b", "fix_bg": "#dc2626", "fix_fg": "#ffffff",
        "fix_bdr": "#991b1b", "fix_hov_bg": "#b91c1c", "fix_hov_bdr": "#7f1d1d", "mid_fg": "#a14207", "mdim_fg": "#555555",
        "modl_fg": "#075985", "b_warn_bg": "#fef3c7", "b_warn_fg": "#92400e", "b_warn_bdr": "#d97706",
        "b_lim_bg": "#fde8e8", "b_lim_fg": "#991b1b", "b_lim_bdr": "#dc2626", "cbox_bg": "#f2f4f7",
        "tv_hdr_bg": "#d8d8d8", "tv_hdr_fg": "#1e1e1e", "tv_hdr_bdr": "#b8b8b8", "tv_grid": "#d4d8de",
        "mbox_bg": "#f6f6f6", "mbox_bdr": "#b8b8b8", "st_info": "#505150", "st_ok": "#157347", "st_warn": "#9a4a00",
        "st_err": "#b91c1c", "sb_bg": "#f6f6f6", "sb_sl": "#b8b8b8", "vs_bg": "#b8b8b8", "tt_bg": "#1e293b", "tt_fg": "#f8fafc",
        "tv_fg": "#1e1e1e", "tv_dim": "#6b7280", "tv_sym": "#0369a1", "tv_err": "#991b1b",
        "tv_bg": "#ffffff", "tv_err_bg": "#fde8e8", "tv_idx": "#555555",
        "pbar_bg": "#e4eff7", "pbar_bdr": "#b8b8b8", "ptag_bg": "#cfe4f8", "ptag_bdr": "#7cb3d4", "ptag_fg": "#0c4a6e",
        "plbl_fg": "#075985", "pinp_bg": "#ffffff", "pinp_bdr": "#8ea8bc", "perr_bg": "#fde8e8", "perr_bdr": "#dc2626",
        "qm_bg": "#e4ebf0", "qm_fg": "#3d6378", "qm_bdr": "#9db4c2", "qm_hov_bg": "#0369a1", "qm_hov_fg": "#ffffff", "qm_hov_bdr": "#0369a1",
        "hp_bg": "#ffffff", "hp_fg": "#334155", "hp_t_fg": "#075985", "hp_sep": "#cbd5e1",
        "c_out": (0.949, 0.957, 0.969), "c_bg": (1.0, 1.0, 1.0), "c_fg": (0.118, 0.161, 0.231),
        "c_grd_min": (0.910, 0.933, 0.961, 1.0), "c_grd_maj": (0.796, 0.835, 0.882, 1.0),
        "c_grd_zero": (0.392, 0.455, 0.545, 0.85), "c_frame": (0.580, 0.639, 0.722, 1.0),
        "c_cg": (0.0, 0.541, 0.275), "c_fill_a": (0.10, 0.01), "c_glow_a": 0.13,
        "c_cy": (0.851, 0.467, 0.024), "c_cy_txt": (0.573, 0.251, 0.055, 1.0),
        "c_cc": (0.012, 0.412, 0.631), "c_co": (0.851, 0.325, 0.0), "c_cr": (0.863, 0.149, 0.149),
        "c_pil_bg": (0.878, 0.949, 0.996, 0.96), "c_pil_fg": (0.047, 0.290, 0.431, 1.0),
        "c_axpil_bg": (0.012, 0.412, 0.631, 0.96), "c_axpil_fg": (1.0, 1.0, 1.0, 1.0),
        "c_v_stroke": (0.059, 0.090, 0.165, 0.85), "c_dot_in": (0.0, 0.541, 0.275, 1.0), "c_dot_bad": (0.863, 0.149, 0.149, 1.0),
        "c_plus_fg": (0.047, 0.290, 0.431, 1.0), "c_xhair": (0.118, 0.161, 0.231, 0.28),
        "c_hud_bg": (1.0, 0.984, 0.922, 0.96), "c_hud_fg": (0.471, 0.208, 0.059, 1.0),
        "c_hud_lim_bg": (0.992, 0.910, 0.910, 0.97), "c_hud_lim_fg": (0.600, 0.106, 0.106, 1.0),
        "c_ax_hov": (0.012, 0.412, 0.631, 0.13), "c_ax_line": (0.012, 0.412, 0.631, 0.95), "c_ax_txt": (0.012, 0.412, 0.631, 0.96),
    },
}


def _no_sync(w):
    gw = w.get_window()
    if gw and GdkX11 and isinstance(gw, GdkX11.X11Window):
        try:
            gw.set_frame_sync_enabled(False)
        except Exception:
            pass


def ulp_eps(a, b=0.0):
    return max(1e-24, 1e-12 * max(abs(a), abs(b)))


def _mnum(s, k="g"):
    m = _NUM.match(str(s).strip()) if s is not None else None
    if not m:
        return None
    n, p, u = m.group(1), m.group(2) or "", (m.group(3) or "").lower()
    if p and ("e" in n or "E" in n):
        return None
    if k == "g" and u:
        return None
    if (k == "t" and u in ("v", "hz")) or (k == "v" and u in ("s", "sec", "hz")) or (k == "f" and u in ("s", "sec", "v")):
        return None
    return (n, p)


def parse_eng(s, k="g"):
    if isinstance(s, (int, float)):
        return float(s) if math.isfinite(s) else None
    m = _mnum(s, k)
    if not m:
        return None
    pk = "meg" if m[1].lower() == "meg" else m[1]
    v = float(m[0]) * SI_M.get(pk, 1.0)
    return v if math.isfinite(v) else None


def norm_cdf(s, k="g"):
    t = "" if s is None else str(s).strip()
    if k == "raw":
        return t
    m = _mnum(t, k)
    if not m:
        return t
    p = "M" if m[1].lower() == "meg" else {"\u00b5": "u", "K": "k", "_": ""}.get(m[1], m[1])
    return "0" if (not p and float(m[0]) == 0) else f"{m[0]}{p}"


def _fmt_sci(v, prec=12):
    if not math.isfinite(v) or v == 0.0:
        return "0"
    s = f"{v:.{prec}g}"
    s = re.sub(r"[eE]\+0*(\d+)", r"e\1", s)
    s = re.sub(r"[eE]-0*(\d+)", r"e-\1", s)
    return "0" if s == "-0" else s


def norm_pwl_val(s, k="g"):
    """Normalize a value for Spectre 25.1 .pwl files: bare legal SI {a..P,%,c,k,K} or scientific, zero unit letters."""
    t = "" if s is None else str(s).strip()
    if not t:
        return ""
    m = _mnum(t, k)
    if not m:
        return t
    n, p = m
    if p.lower() == "meg":
        p = "M"
    elif p == "\u00b5":
        p = "u"
    elif p == "K":
        p = "k"
    elif p == "_":
        p = ""
    if p and p not in SPECTRE_SI_OK:
        return _fmt_sci(float(n) * SI_M[p])
    fv = float(n)
    if fv == 0.0:
        return "0"
    if not p and ("e" in n or "E" in n):
        return _fmt_sci(fv)
    return f"{n}{p}"


def resolve_pwl_path(file_name, cwd=""):
    """Expand ~ and $VAR / ${VAR}, then resolve relative paths against cwd."""
    raw = "" if file_name is None else str(file_name).strip()
    if not raw:
        return ""
    exp = os.path.expandvars(os.path.expanduser(raw))
    if os.path.isabs(exp):
        return os.path.normpath(exp)
    base = cwd.strip() if isinstance(cwd, str) and cwd.strip() else os.getcwd()
    return os.path.normpath(os.path.join(base, exp))


class PwlFileError(ValueError):
    def __init__(self, msg, kind="parse"):
        super().__init__(msg)
        self.kind = kind


_PWL_BIN_OPS = frozenset(("+", "-", "*", "/", "^", "?", ":", "==", "!=", "<=", ">=", "<", ">", "&&", "||", "%"))
_PWL_END_OP = re.compile(r"[+\-*/^?:=<>|&,]$")
_PWL_HDR_TIME = re.compile(r"(?<![A-Za-z0-9_])time(?![A-Za-z0-9_])", re.I)


def _strip_inline_hash(line):
    in_q = None
    for idx, ch in enumerate(line):
        if in_q:
            if ch == in_q:
                in_q = None
        elif ch in ('"', "'"):
            in_q = ch
        elif ch == "#":
            return line[:idx]
    return line


def _has_illegal_inline_comment(line):
    in_q = None
    n = len(line)
    for idx, ch in enumerate(line):
        if in_q:
            if ch == in_q:
                in_q = None
        elif ch in ('"', "'"):
            in_q = ch
        elif ch == ";":
            return ";"
        elif ch == "/" and idx + 1 < n and line[idx + 1] == "/":
            return "//"
    return None


def _split_top_commas(line):
    parts, buf, depth, in_q = [], [], 0, None
    for ch in line:
        if in_q:
            buf.append(ch)
            if ch == in_q:
                in_q = None
        elif ch in ('"', "'"):
            in_q = ch
            buf.append(ch)
        elif ch == "(":
            depth += 1
            buf.append(ch)
        elif ch == ")":
            depth = max(0, depth - 1)
            buf.append(ch)
        elif ch == "," and depth == 0:
            parts.append("".join(buf).strip())
            buf = []
        else:
            buf.append(ch)
    parts.append("".join(buf).strip())
    return parts


def _tokenize_pwl_ws(line):
    toks, buf, depth, in_q = [], [], 0, None
    for ch in line:
        if in_q:
            buf.append(ch)
            if ch == in_q:
                in_q = None
        elif ch in ('"', "'"):
            in_q = ch
            buf.append(ch)
        elif ch == "(":
            depth += 1
            buf.append(ch)
        elif ch == ")":
            depth = max(0, depth - 1)
            buf.append(ch)
        elif ch.isspace() and depth == 0:
            if buf:
                toks.append("".join(buf))
                buf = []
        else:
            buf.append(ch)
    if buf:
        toks.append("".join(buf))
    return toks


def _split_pwl_line(line, lineno):
    bad_c = _has_illegal_inline_comment(line)
    if bad_c:
        raise PwlFileError(f"Line {lineno} has an inline '{bad_c}' comment \u2014 Spectre .pwl only allows '#' inline", kind="parse")
    cparts = _split_top_commas(line)
    if len(cparts) > 1:
        if len(cparts) != 2 or not cparts[0] or not cparts[1]:
            raise PwlFileError(f"Line {lineno} has {len(cparts)} comma values \u2014 put one 'time, voltage' pair per line", kind="parse")
        return cparts[0], cparts[1]
    toks = _tokenize_pwl_ws(line)
    if len(toks) == 2:
        return toks[0], toks[1]
    if len(toks) < 2:
        raise PwlFileError(f"Line {lineno} is incomplete ('{line}') \u2014 enter a time and a voltage", kind="parse")
    chunks = []
    for tok in toks:
        if not chunks:
            chunks.append(tok)
        elif tok in _PWL_BIN_OPS or _PWL_END_OP.search(chunks[-1]) or (len(tok) > 1 and tok[0] in "*/^?:=<>&|"):
            chunks[-1] = f"{chunks[-1]} {tok}"
        else:
            chunks.append(tok)
    if len(chunks) != 2:
        raise PwlFileError(f"Line {lineno} has {len(chunks)} values \u2014 put one 'time voltage' pair per line", kind="parse")
    return chunks[0], chunks[1]


def read_pwl_file(path, max_pts=VPWLF_CAP):
    """Parse a Spectre 25.1-compliant .pwl file. Returns (points, meta_dict) or raises PwlFileError."""
    if not path:
        raise PwlFileError("Enter a PWL file path first, or click Browse...", kind="missing")
    if not os.path.isfile(path):
        raise PwlFileError(f"File not found: '{os.path.basename(path) or path}' \u2014 check path or click Browse", kind="missing")
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError as exc:
        raise PwlFileError(f"Could not read '{os.path.basename(path) or path}': {exc.strerror or exc}", kind="io")
    lines = text.splitlines()
    for raw in lines:
        s0 = raw.lstrip("\ufeff").strip()
        if not s0:
            continue
        if s0.lower().startswith(";version"):
            raise PwlFileError("This is a ViVA .vcsv file \u2014 edit in Raw CDF, or Browse for a .pwl file", kind="vcsv")
        break
    pts, skipped_hdr, total_pairs = [], False, 0
    cap = VPWLF_CAP if (max_pts is None or int(max_pts) <= 0) else int(max_pts)
    for lineno, raw in enumerate(lines, 1):
        s = (raw.lstrip("\ufeff") if lineno == 1 else raw).strip()
        if not s:
            continue
        if s.startswith((";", "*", "//", "#")):
            continue
        s = _strip_inline_hash(s).strip()
        if not s:
            continue
        if not pts and not skipped_hdr and _PWL_HDR_TIME.search(s):
            ftok = re.split(r"[\s,]+", s, 1)[0]
            if parse_eng(ftok, "t") is None:
                skipped_hdr = True
                continue
        ts, vs = _split_pwl_line(s, lineno)
        if not valid_cdf_val(ts, "t"):
            raise PwlFileError(f"Line {lineno}: {_explain_val_err(ts, 't', 'time')}", kind="parse")
        if not valid_cdf_val(vs, "v"):
            raise PwlFileError(f"Line {lineno}: {_explain_val_err(vs, 'v', 'voltage')}", kind="parse")
        total_pairs += 1
        if len(pts) < cap:
            pts.append(mk_pt(ts, vs))
    return pts, {"skipped_header": skipped_hdr, "total_pairs": total_pairs, "truncated": total_pairs > len(pts)}


def write_pwl_file(path, pts):
    """Atomically write strictly 1-pair/line Spectre 25.1-valid .pwl file (creates parent dir if needed)."""
    if not path:
        raise PwlFileError("Enter a PWL file path before saving", kind="io")
    abs_path = os.path.abspath(path)
    parent = os.path.dirname(abs_path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    out_lines = []
    for p in pts:
        ts = norm_pwl_val(p["t"], "t")
        vs = norm_pwl_val(p["v"], "v") or "0"
        sep = ", " if (any(c.isspace() for c in ts) or any(c.isspace() for c in vs)) else " "
        out_lines.append(f"{ts}{sep}{vs}\n")
    content = "".join(out_lines)
    tmp_path = None
    try:
        fd, tmp_path = tempfile.mkstemp(prefix=".vpwlf_tmp_", suffix=".pwl", dir=parent or ".")
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(content)
            f.flush()
            try:
                os.fsync(f.fileno())
            except OSError:
                pass
        os.replace(tmp_path, abs_path)
        tmp_path = None
    except OSError as exc:
        raise PwlFileError(f"Could not save '{os.path.basename(abs_path) or abs_path}': {exc.strerror or exc}", kind="io")
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass
    return len(out_lines)


def _atomic_write_bytes(path, data):
    abs_path = os.path.abspath(path)
    parent = os.path.dirname(abs_path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp_path = None
    try:
        fd, tmp_path = tempfile.mkstemp(prefix=".vpwlf_rb_", dir=parent or ".")
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            try:
                os.fsync(f.fileno())
            except OSError:
                pass
        os.replace(tmp_path, abs_path)
        tmp_path = None
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def _explain_val_err(raw, k="g", label="value", ex=None):
    """Return a plain-English explanation for an invalid numeric/unit/expression value."""
    t = "" if raw is None else str(raw).strip()
    if not t:
        if k == "t":
            return f"Enter a {label} like {ex or '10n'} or a variable"
        if k == "v":
            return f"Enter a {label} like {ex or '1.8'} or a variable"
        if k == "f":
            return f"Enter a {label} like {ex or '100M'} or a variable"
        return f"Enter a {label} like {ex or '1'}"
    if k == "raw":
        return f"{label} cannot contain control characters"
    m = _NUM.match(t)
    if m:
        n_part, p_part, u_part = m.group(1), m.group(2) or "", m.group(3) or ""
        if p_part and ("e" in n_part or "E" in n_part):
            return f"Invalid {label} '{t}' \u2014 don't mix 'e' notation with SI suffix '{p_part}'"
        if u_part:
            if k == "g":
                return f"Unit letters like '{u_part}' aren't allowed in {label} (use a plain number like {ex or '1.5'})"
            ul = u_part.lower()
            if k == "t" and ul in ("v", "hz"):
                return f"Unit '{u_part}' isn't valid for {label} \u2014 use a time like {ex or '10n'} or 1.5u"
            if k == "v" and ul in ("s", "sec", "hz"):
                return f"Unit '{u_part}' isn't valid for {label} \u2014 use a voltage like {ex or '1.8'} or -500m"
            if k == "f" and ul in ("s", "sec", "v"):
                return f"Unit '{u_part}' isn't valid for {label} \u2014 use a frequency like {ex or '100M'}"
    if k == "t":
        return f"Invalid {label} '{t}' \u2014 use SI units like {ex or '10n'}, 1.5u, or a variable"
    if k == "v":
        return f"Invalid {label} '{t}' \u2014 use {ex or '1.8'}, -500m, or a variable like vdd"
    if k == "f":
        return f"Invalid {label} '{t}' \u2014 use {ex or '100M'}, 20MHz, or a variable"
    return f"Invalid {label} '{t}' \u2014 use a plain number like {ex or '1.5'} or a variable"


def valid_cdf_val(s, k="g", allow_empty=False):
    """Accept valid SI numbers or Cadence/Spectre symbolic expressions; reject malformed numbers/syntax."""
    t = "" if s is None else str(s).strip()
    if not t:
        return allow_empty
    if k == "raw":
        return not any(ord(ch) < 32 for ch in t)
    if parse_eng(t, k) is not None:
        return True
    if not _EXPR_OK.match(t) or "()" in t or t[0] in "*/,?:=<>^&|" or t[-1] in "+-*/,?:=<>!^&|" or t.count('"') % 2 or t.count("'") % 2:
        return False
    cl = _QSTR.sub("_q", t)
    bal = 0
    for ch in cl:
        if ch == "(":
            bal += 1
        elif ch == ")":
            bal -= 1
            if bal < 0:
                return False
        elif ch == "," and bal == 0:
            return False
    if bal != 0 or ("?" in cl) != (":" in cl):
        return False
    if re.search(r"[+/]{2}|--|\.\.|\*\*\*|,\s*[),]|[(]\s*,|[A-Za-z0-9_.)]\s+[A-Za-z0-9_.(]", cl):
        return False
    cl = _SCI.sub("0", cl)
    if any(parse_eng(tok, k) is None for tok in _NUMTOK.findall(cl)):
        return False
    return bool(re.search(r"[A-Za-z_]", _NUMTOK.sub("0", cl)) or re.search(r"[+\-*/^?:><=!]", cl))


def fmt_eng(v, u="", pref=None, step=None, prec=4):
    if not math.isfinite(v) or abs(v) < (max(abs(step) * 1e-6, 1e-24) if step else 1e-30):
        return f"0{u}" if (u and (step is None or u == "V")) else "0"
    av = abs(v)
    if step is None and (av < 1e-18 or av >= 1e18):
        return f"{_fmt_sci(v, prec)}{u}"
    i = max(0, min(len(SI_P) - 1, (int(round(math.log10(pref) / 3)) if pref and 0.05 <= av / pref < 5000 else math.floor(math.log10(av * (1 + 1e-9)) / 3)) + 6))
    sc = 10.0 ** ((i - 6) * 3)
    if step is not None:
        ss = abs(step) / sc
        t = f"{v / sc:.{0 if ss >= 1 else 1 if ss >= 0.1 else 2 if ss >= 0.01 else 3}f}"
    else:
        if i < len(SI_P) - 1 and float(f"{av / sc:.{prec}g}") >= 1000.0:
            i += 1
            sc *= 1000.0
        t = f"{v / sc:.{prec}g}"
        if "e" in t or "E" in t:
            t = f"{v / sc:.{prec + 2}f}"
    if "." in t:
        t = t.rstrip("0").rstrip(".")
    return f"{'0' if t == '-0' else t}{SI_P[i]}{u}"


def nice_step(sp, tgt=6):
    if sp <= 0 or not math.isfinite(sp):
        return 1.0
    r = sp / max(1, tgt)
    b = 10.0 ** math.floor(math.log10(r))
    f = r / b
    return (1 if f <= 1.5 else 2 if f <= 3 else 5 if f <= 7 else 10) * b


def _esc(x):
    return ("" if x is None else str(x)).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "")


def sexpr(cmd, pts=None, mods=None, pos=None):
    if pts is None:
        return f'("{_esc(cmd)}")'
    ps = " ".join(f'("{_esc(p["t"])}" "{_esc(p["v"])}")' for p in pts)
    ms = " ".join(f'("{k}" "{_esc(mods.get(k, ""))}")' for k in MODS)
    if pos is not None and len(pos) >= 2:
        return f'("{_esc(cmd)}" ({ps}) ({ms}) ({int(round(pos[0]))} {int(round(pos[1]))}))'
    return f'("{_esc(cmd)}" ({ps}) ({ms}))'


def sexpr_file(cmd, file_name, file_as_var, mods, pos=None):
    fv = "t" if file_as_var else "nil"
    ms = " ".join(f'("{k}" "{_esc(mods.get(k, ""))}")' for k in MODS)
    if pos is not None and len(pos) >= 2:
        return f'("{_esc(cmd)}" "{_esc(file_name)}" {fv} ({ms}) ({int(round(pos[0]))} {int(round(pos[1]))}))'
    return f'("{_esc(cmd)}" "{_esc(file_name)}" {fv} ({ms}))'


def mk_pt(ts, vs, tn=None, vn=None):
    return {"t": "" if ts is None else str(ts), "v": "0" if vs is None else str(vs),
            "tNum": float(tn) if isinstance(tn, (int, float)) else parse_eng(ts, "t"),
            "vNum": float(vn) if isinstance(vn, (int, float)) else parse_eng(vs, "v")}


def is_blank(pts):
    return not pts or all(not str(p["t"]).strip() for p in pts)


class PresetError(ValueError):
    def __init__(self, msg, bad_keys=()):
        super().__init__(msg)
        self.bad_keys = tuple(bad_keys)


PRESET_DEFS = (
    ("xo", "XO Startup (Growing Sine)", "XO Startup", "halfsine", (
        ("freq", "Freq", "24M", "freq", 7, "Oscillation frequency (e.g. 32.768k, 24M, 100M)"),
        ("cycles", "Cycles", "12", "int", 3, "Number of cycles (3 to 24 in vpwl; use vpwlf for more)"),
        ("v0", "V0", "30m", "volt", 5, "Starting amplitude (0 or greater, e.g. 30m)"),
        ("vmax", "Vmax", "900m", "volt", 5, "Steady-state peak amplitude (greater than 0, e.g. 900m)"),
        ("slope", "Slope", "2.5", "float", 4, "Startup steepness (between 0.5 and 8; higher ramps faster)"),
        ("dc", "DC", "0", "volt", 5, "DC bias voltage"),
    )),
    ("por", "Power-On / Brown-Out", "POR/Brown-Out", "", (
        ("vdd", "VDD", "1.8", "volt", 5, "Nominal supply voltage"),
        ("tramp", "Tramp", "10u", "time", 5, "Power-on ramp time (0 or greater)"),
        ("thold", "Thold", "20u", "time", 5, "Steady VDD hold time (0 or greater)"),
        ("dipv", "DipV", "0.8", "volt", 5, "Brown-out dip voltage"),
        ("tdip", "Tdip", "5u", "time", 5, "Brown-out dip duration (0 or greater)"),
        ("tedge", "Tedge", "500n", "time", 5, "Brown-out fall/recovery edge time (0 or greater)"),
    )),
    ("ring", "Damped Ringing (LC)", "Damped Ringing", "halfsine", (
        ("freq", "Freq", "200M", "freq", 5, "Ringing frequency (e.g. 200M)"),
        ("vbase", "Vbase", "1.8", "volt", 5, "Baseline voltage"),
        ("vpk", "Vpk", "400m", "volt", 5, "Initial peak bounce (negative for droop; cannot be 0)"),
        ("damp", "Damp", "0.35", "float", 4, "Per-cycle decay rate (between 0.05 and 2; higher damps faster)"),
        ("cycles", "Cycles", "8", "int", 3, "Number of ringing cycles (2 to 20 in vpwl; use vpwlf for more)"),
        ("t0", "T0", "5n", "time", 5, "Delay before ringing starts (0 or greater, e.g. 5n)"),
    )),
    ("stair", "Staircase (Sweep / Hysteresis)", "Staircase", "", (
        ("v0", "V0", "0", "volt", 5, "Start voltage"),
        ("v1", "V1", "1.8", "volt", 5, "End voltage"),
        ("steps", "Steps", "6", "int", 3, "Number of voltage levels (2 to 20 in vpwl, auto-capped at 50 pts)"),
        ("tstep", "Tstep", "10n", "time", 5, "Duration of each step (greater than 0, e.g. 10n)"),
        ("trise", "Trise", "200p", "time", 5, "Edge time between steps (0 or greater, smaller than Tstep)"),
        ("mode", "Mode", "Up-Down", "choice", ("Up", "Up-Down"), "Sweep direction (Up or Up-Down)"),
    )),
    ("bits", "Bitstream (Digital Pattern)", "Bitstream", "", (
        ("bits", "Bits", "01011010", "bits", 12, "Sequence of 0s and 1s (spaces or underscores allowed)"),
        ("vlo", "Vlo", "0", "volt", 5, "Logic-0 voltage"),
        ("vhi", "Vhi", "1.8", "volt", 5, "Logic-1 voltage"),
        ("tbit", "Tbit", "10n", "time", 5, "Duration of one bit (greater than 0, e.g. 10n)"),
        ("tedge", "Tedge", "200p", "time", 5, "Rise/fall edge time (0 or greater, smaller than Tbit)"),
    )),
    ("chirp", "Freq Chirp (Sine Sweep)", "Freq Chirp", "halfsine", (
        ("f0", "F0", "20M", "freq", 5, "Start frequency (greater than 0, e.g. 20M)"),
        ("f1", "F1", "120M", "freq", 5, "End frequency (greater than 0, e.g. 120M)"),
        ("amp", "Amp", "500m", "volt", 5, "Peak swing amplitude (greater than 0, e.g. 500m)"),
        ("dc", "DC", "0", "volt", 5, "DC bias voltage"),
        ("cycles", "Cycles", "12", "int", 3, "Number of swept cycles (3 to 22 in vpwl; use vpwlf for more)"),
    )),
    ("dither", "Dither (TPDF / LFSR)", "Dither", "", (
        ("dc", "DC", "0", "volt", 5, "Baseline DC voltage"),
        ("amp", "Amp", "50m", "volt", 5, "Peak \u00b1dither amplitude (greater than 0, e.g. 50m)"),
        ("tstep", "Tstep", "10n", "time", 5, "Clock step duration (greater than 0, e.g. 10n)"),
        ("n", "N", "18", "int", 3, "Number of clock steps (4 to 24 for TPDF/Uniform, up to 40 for LFSR)"),
        ("seed", "Seed", "1", "int", 4, "Repeatable random seed (whole number from 0 to 999999)"),
        ("dtype", "Type", "TPDF", "choice", ("TPDF", "Uniform", "LFSR"), "Dither pattern: TPDF, Uniform, or LFSR"),
    )),
)
PRESET_BY_KEY = {p[0]: {"key": p[0], "label": p[1], "short": p[2], "edgetype": p[3], "fields": p[4]} for p in PRESET_DEFS}
PRESET_HELP = {
    "xo": (
        "XO Startup (Growing Sine)",
        "Edge mode: halfsine (smooth \u00bd-cosine oscillation)\n"
        "Models crystal oscillator start-up from an initial noise seed to steady-state swing.\n"
        "\u2022 Freq: oscillation frequency  \u00b7  Cycles: oscillation count\n"
        "\u2022 V0 / Vmax: initial seed & steady-state peak amplitude\n"
        "\u2022 Slope: S-curve envelope steepness  \u00b7  DC: bias voltage",
    ),
    "por": (
        "Power-On / Brown-Out (POR)",
        "Edge mode: linear (default)\n"
        "Models rail ramp-up (0 \u2192 VDD), steady hold, transient brown-out voltage dip, and rail recovery.\n"
        "\u2022 VDD / Tramp / Thold: nominal rail, ramp & hold times\n"
        "\u2022 DipV / Tdip / Tedge: brown-out dip level, width & edge time",
    ),
    "ring": (
        "Damped Ringing (LC Bounce)",
        "Edge mode: halfsine (smooth sinusoidal decay)\n"
        "Models underdamped LC supply overshoot/droop triggered at T0.\n"
        "\u2022 Freq / Cycles: ringing frequency & cycle count\n"
        "\u2022 Vbase / Vpk: baseline & initial peak bounce (negative = droop)\n"
        "\u2022 Damp / T0: per-cycle exponential decay & trigger delay",
    ),
    "stair": (
        "Staircase (Sweep / Hysteresis)",
        "Edge mode: linear (default)\n"
        "Generates uniform voltage plateaus for transfer-curve or comparator hysteresis checks.\n"
        "\u2022 V0 / V1 / Steps: start/end levels & step count (up to 50 points in vpwl; 5000 in vpwlf)\n"
        "\u2022 Tstep / Trise: step duration & edge time (smaller than Tstep)\n"
        "\u2022 Mode: Up-only or symmetric Up-Down sweep",
    ),
    "bits": (
        "Bitstream (Digital Pattern)",
        "Edge mode: linear (default)\n"
        "Converts a binary 0/1 sequence into logic transitions (merges consecutive equal bits).\n"
        "\u2022 Bits: sequence of 0s and 1s (spaces/_ ignored)  \u00b7  Vlo / Vhi: logic levels\n"
        "\u2022 Tbit / Tedge: bit duration & edge time (smaller than Tbit)",
    ),
    "chirp": (
        "Freq Chirp (Log Sine Sweep)",
        "Edge mode: halfsine (smooth swept sine)\n"
        "Logarithmic frequency sweep for fast transient bandwidth and PLL lock-range probes.\n"
        "\u2022 F0 / F1: start & end frequencies  \u00b7  Cycles: swept cycles\n"
        "\u2022 Amp / DC: peak swing & DC bias voltage",
    ),
    "dither": (
        "Dither (TPDF / Uniform / LFSR)",
        "Edge mode: linear (default)\n"
        "Generates deterministic zero-mean dither around DC for ADC/DAC linearity tests.\n"
        "\u2022 DC / Amp: baseline & peak \u00b1dither amplitude\n"
        "\u2022 Tstep / N: clock period & step count  \u00b7  Seed: repeatable RNG/LFSR seed\n"
        "\u2022 Type: TPDF (triangular), Uniform, or 16-bit LFSR",
    ),
}


def preset_defaults(key):
    return {f[0]: f[2] for f in PRESET_BY_KEY[key]["fields"]}


def _pick_unit_idx(vals):
    nums = [abs(x) for x in vals if x is not None and abs(x) > 1e-24]
    return 1 if not nums else next((i for i, th in enumerate((1e-9, 1e-6, 1e-3, 1.0)) if max(nums) < th), 4)


def _fmt_strict_t(val, prev_t, pref=None):
    """Format timestamp val so its parsed value is strictly > prev_t (Spectre CMI-2203 safe)."""
    for pr in (5, 6, 7, 8, 10, 12):
        ts = fmt_eng(val, pref=pref, prec=pr)
        tn = parse_eng(ts, "t")
        if tn is not None and (prev_t is None or tn > prev_t + ulp_eps(tn, prev_t)):
            return ts, tn
    ts = _fmt_sci(val, 12)
    tn = parse_eng(ts, "t") or val
    if prev_t is not None and tn <= prev_t + ulp_eps(tn, prev_t):
        bumped = prev_t + max(1e-15, abs(prev_t) * 1e-6)
        ts = _fmt_sci(bumped, 12)
        tn = parse_eng(ts, "t") or bumped
    return ts, tn


def _fmt_pairs(raw, max_p=50, strict_mono=False):
    cap = VPWLF_CAP if (max_p is None or int(max_p) <= 0) else max(2, min(VPWLF_CAP, int(max_p)))
    raw = [(max(0.0, float(t)), float(v)) for t, v in raw[:cap]]
    if not raw:
        return []
    span = (raw[-1][0] - raw[0][0]) if len(raw) >= 2 else (abs(raw[0][0]) or 1e-9)
    if strict_mono and len(raw) >= 2:
        adj = [raw[0]]
        for t, v in raw[1:]:
            pt = adj[-1][0]
            if t <= pt + ulp_eps(t, pt):
                t = pt + max(1e-15, span * 1e-4, abs(pt) * 1e-6)
            adj.append((t, v))
        raw = adj
    pref = UNITS[_pick_unit_idx([t for t, _ in raw])][1]
    prec = 5
    for p_try in (5, 6, 7, 8, 10, 12):
        prec = p_try
        strs = [fmt_eng(t, pref=pref, prec=p_try) for t, _ in raw]
        ok = True
        for i in range(len(raw) - 1):
            t0, t1 = raw[i][0], raw[i + 1][0]
            p0, p1 = parse_eng(strs[i], "t"), parse_eng(strs[i + 1], "t")
            eps = ulp_eps(t0, t1)
            need_strict = strict_mono or (t1 > t0 + eps)
            if p0 is None or p1 is None or p1 < p0 - eps or (need_strict and p1 <= p0 + eps):
                ok = False
                break
        if ok:
            break
    pts, prev_t = [], None
    for t, v in raw:
        tgt = t if prev_t is None else max(prev_t, t)
        ts = fmt_eng(tgt, pref=pref, prec=prec)
        tn = parse_eng(ts, "t")
        if strict_mono and prev_t is not None and (tn is None or tn <= prev_t + ulp_eps(prev_t, tgt)):
            step = max(1e-15, span * 1e-4, abs(prev_t) * 1e-6)
            ts, tn = _fmt_strict_t(max(tgt, prev_t + step), prev_t, pref)
        elif tn is None or (prev_t is not None and tn < prev_t - ulp_eps(prev_t, tgt)):
            ts = fmt_eng(prev_t if prev_t is not None else 0.0, pref=pref, prec=prec)
            tn = parse_eng(ts, "t")
            if tn is None:
                tn = prev_t if prev_t is not None else 0.0
        vs = fmt_eng(v, prec=4)
        pts.append(mk_pt(ts, vs, tn, parse_eng(vs, "v")))
        prev_t = tn if prev_t is None else max(prev_t, tn)
    return pts


def _fmt_bound(v):
    return f"{v:g}"


def _p_freq(d, k, lb, ex="24M"):
    raw = str(d.get(k, "")).strip()
    if not raw:
        raise PresetError(f"{lb} is required \u2014 enter a frequency like {ex}", (k,))
    v = parse_eng(raw, "f")
    if v is None:
        m = _NUM.match(raw)
        if m and m.group(3):
            raise PresetError(f"Unit '{m.group(3)}' isn't valid for {lb} \u2014 enter a frequency like {ex}", (k,))
        raise PresetError(f"Invalid {lb} '{raw}' \u2014 enter a frequency like {ex} or 32.768k", (k,))
    if v <= 0:
        raise PresetError(f"{lb} must be greater than 0 (e.g. {ex})", (k,))
    if not (1e-6 <= v <= 1e15):
        raise PresetError(f"{lb} is out of range \u2014 enter a frequency like {ex}", (k,))
    return v


def _p_time(d, k, lb, pos=False, ex="10n"):
    raw = str(d.get(k, "")).strip()
    if not raw:
        raise PresetError(f"{lb} is required \u2014 enter a time like {ex}", (k,))
    v = parse_eng(raw, "t")
    if v is None:
        m = _NUM.match(raw)
        if m and m.group(3):
            raise PresetError(f"Unit '{m.group(3)}' isn't valid for {lb} \u2014 enter a time like {ex}", (k,))
        raise PresetError(f"Invalid {lb} '{raw}' \u2014 enter a time like {ex} or 5u", (k,))
    if pos and v <= 0:
        raise PresetError(f"{lb} must be greater than 0 (e.g. {ex})", (k,))
    if not pos and v < 0:
        raise PresetError(f"{lb} cannot be negative (enter 0 or a time like {ex})", (k,))
    if v > 1e6:
        raise PresetError(f"{lb} is too large \u2014 enter a shorter time like {ex}", (k,))
    return v


def _p_volt(d, k, lb, nonneg=False, pos=False, ex="1.8"):
    raw = str(d.get(k, "")).strip()
    if not raw:
        raise PresetError(f"{lb} is required \u2014 enter a voltage like {ex}", (k,))
    v = parse_eng(raw, "v")
    if v is None:
        m = _NUM.match(raw)
        if m and m.group(3):
            raise PresetError(f"Unit '{m.group(3)}' isn't valid for {lb} \u2014 enter a voltage like {ex}", (k,))
        raise PresetError(f"Invalid {lb} '{raw}' \u2014 enter a voltage like {ex} or 500m", (k,))
    if pos and v <= 0:
        raise PresetError(f"{lb} must be greater than 0 (e.g. {ex})", (k,))
    if nonneg and v < 0:
        raise PresetError(f"{lb} cannot be negative (enter 0 or a voltage like {ex})", (k,))
    if abs(v) > 1e6:
        raise PresetError(f"{lb} is out of range \u2014 enter a voltage like {ex}", (k,))
    return v


def _p_int(d, k, lb, lo, hi, vpwl_hi_msg=None):
    s = str(d.get(k, "")).strip()
    if not s:
        raise PresetError(f"{lb} is required (enter a whole number from {lo} to {hi})", (k,))
    if not re.match(r"^[+-]?\d+$", s):
        raise PresetError(f"{lb} must be a whole number from {lo} to {hi}", (k,))
    n = int(s)
    if n > hi and vpwl_hi_msg:
        raise PresetError(vpwl_hi_msg, (k,))
    if n < lo:
        if lo == 0:
            raise PresetError(f"{lb} cannot be negative (enter 0 to {hi})", (k,))
        raise PresetError(f"{lb} must be at least {lo} (enter {lo} to {hi})", (k,))
    if n > hi:
        raise PresetError(f"{lb} can be at most {hi} (enter {lo} to {hi})", (k,))
    return n


def _p_flt(d, k, lb, lo, hi, ex=None):
    try:
        v = float(str(d.get(k, "")).strip())
    except ValueError:
        v = float("nan")
    if not math.isfinite(v) or not (lo <= v <= hi):
        hint = f" (try {ex})" if ex else ""
        raise PresetError(f"{lb} must be between {_fmt_bound(lo)} and {_fmt_bound(hi)}{hint}", (k,))
    return v


def gen_preset(key, params=None, max_p=50, strict_mono=None):
    if key not in PRESET_BY_KEY:
        raise PresetError(f"Unknown preset '{key}'")
    spec = PRESET_BY_KEY[key]
    d = {**preset_defaults(key), **(params or {})}
    eff_max = VPWLF_CAP if (max_p is None or int(max_p) <= 0) else max(2, min(VPWLF_CAP, int(max_p)))
    unlimited = eff_max > 50
    if strict_mono is None:
        strict_mono = unlimited
    lim_hint = "50-pt vpwl limit; use vpwlf for more"
    note, raw = "", []

    if key == "xo":
        freq = _p_freq(d, "freq", "Freq", "24M")
        hi = 500 if unlimited else 24
        cyc = _p_int(d, "cycles", "Cycles", 3, hi, None if unlimited else "Max 24 cycles for vpwl (50-pt limit) \u2014 enter 3 to 24, or use vpwlf")
        v0 = _p_volt(d, "v0", "V0", nonneg=True, ex="30m")
        vmax = _p_volt(d, "vmax", "Vmax", pos=True, ex="900m")
        slope = _p_flt(d, "slope", "Slope", 0.5, 8.0, "2.5")
        dc = _p_volt(d, "dc", "DC", ex="0")
        cap = max(1, (eff_max - 1) // 2)
        if cyc > cap:
            cyc, note = cap, f"capped to {cap} cycles ({eff_max}-pt limit)"
        nh, th = 2 * cyc, 0.5 / freq
        sig = lambda x: 1.0 / (1.0 + math.exp(-max(-60.0, min(60.0, x))))
        s0, s1 = sig(-0.85 * slope), sig(1.15 * slope)
        raw = [(0.0, dc)]
        for k in range(nh):
            u = k / max(1, nh - 1)
            env = (sig(slope * (2.0 * u - 0.85)) - s0) / max(1e-12, s1 - s0)
            amp = v0 + (vmax - v0) * env
            raw.append(((k + 1) * th, dc + (amp if k % 2 == 0 else -amp)))
    elif key == "por":
        vdd = _p_volt(d, "vdd", "VDD", ex="1.8")
        tramp = _p_time(d, "tramp", "Tramp", ex="10u")
        thold = _p_time(d, "thold", "Thold", ex="20u")
        dipv = _p_volt(d, "dipv", "DipV", ex="0.8")
        tdip = _p_time(d, "tdip", "Tdip", ex="5u")
        tedge = _p_time(d, "tedge", "Tedge", ex="500n")
        if tramp + thold + tdip + tedge <= 0:
            raise PresetError("Set at least one duration (Tramp, Thold, or Tdip) greater than 0", ("tramp", "thold", "tdip"))
        t1 = tramp
        t2 = t1 + thold
        t3 = t2 + tedge
        t4 = t3 + tdip
        t5 = t4 + tedge
        t6 = t5 + thold
        seq = [(0.0, 0.0), (t1, vdd), (t2, vdd), (t3, dipv), (t4, dipv), (t5, vdd), (t6, vdd)]
        for pt in seq:
            if not raw or abs(pt[0] - raw[-1][0]) > 1e-24 or abs(pt[1] - raw[-1][1]) > 1e-18:
                raw.append(pt)
        if len(raw) < 2:
            raw.append((max(t6, 1e-9), vdd))
    elif key == "ring":
        freq = _p_freq(d, "freq", "Freq", "200M")
        vbase = _p_volt(d, "vbase", "Vbase", ex="1.8")
        vpk = _p_volt(d, "vpk", "Vpk", ex="400m")
        if abs(vpk) < 1e-18:
            raise PresetError("Vpk cannot be 0 \u2014 enter a peak bounce like 400m or -400m", ("vpk",))
        damp = _p_flt(d, "damp", "Damp", 0.05, 2.0, "0.35")
        hi = 500 if unlimited else 20
        cyc = _p_int(d, "cycles", "Cycles", 2, hi, None if unlimited else "Max 20 cycles for vpwl (50-pt limit) \u2014 enter 2 to 20, or use vpwlf")
        t0 = _p_time(d, "t0", "T0", ex="5n")
        cap = max(1, (eff_max - (3 if t0 > 0 else 2)) // 2)
        if cyc > cap:
            cyc, note = cap, f"capped to {cap} cycles ({eff_max}-pt limit)"
        per = 1.0 / freq
        raw = [(0.0, vbase)] + ([(t0, vbase)] if t0 > 0 else [])
        for m in range(2 * cyc):
            raw.append((t0 + (0.25 + 0.5 * m) * per, vbase + vpk * math.exp(-damp * (m * 0.5)) * (1.0 if m % 2 == 0 else -1.0)))
        raw.append((t0 + cyc * per, vbase))
    elif key == "stair":
        v0 = _p_volt(d, "v0", "V0", ex="0")
        v1 = _p_volt(d, "v1", "V1", ex="1.8")
        hi = 500 if unlimited else 20
        steps = _p_int(d, "steps", "Steps", 2, hi, None if unlimited else "Max 20 steps for vpwl (50-pt limit) \u2014 enter 2 to 20, or use vpwlf")
        tstep = _p_time(d, "tstep", "Tstep", pos=True, ex="10n")
        trise = _p_time(d, "trise", "Trise", ex="200p")
        if trise >= tstep:
            raise PresetError("Edge time (Trise) must be smaller than Step period (Tstep)", ("trise", "tstep"))
        mode = str(d.get("mode", "Up-Down")).strip()
        if mode not in ("Up", "Up-Down"):
            raise PresetError("Mode must be 'Up' or 'Up-Down'", ("mode",))
        cap = max(2, (eff_max + 2) // 4 if mode == "Up-Down" else eff_max // 2)
        if steps > cap:
            steps = cap
            note = f"capped to {cap} steps ({eff_max}-pt limit)" if unlimited else f"capped to {cap} steps ({lim_hint})"
        lvls = [v0 + (v1 - v0) * k / (steps - 1) for k in range(steps)]
        seq = (lvls + lvls[-2::-1]) if mode == "Up-Down" else lvls
        for j, lv in enumerate(seq):
            raw.append((0.0 if j == 0 else j * tstep + trise, lv))
            raw.append(((j + 1) * tstep, lv))
    elif key == "bits":
        clean = re.sub(r"[\s_]+", "", str(d.get("bits", "")).strip())
        if not clean or any(c not in ("0", "1") for c in clean):
            raise PresetError("Bits can only use 0 and 1 (e.g. 01011010)", ("bits",))
        if unlimited and len(clean) > 2000:
            raise PresetError("Max 2000 bits in vpwlf \u2014 shorten the bit sequence", ("bits",))
        vlo = _p_volt(d, "vlo", "Vlo", ex="0")
        vhi = _p_volt(d, "vhi", "Vhi", ex="1.8")
        tbit = _p_time(d, "tbit", "Tbit", pos=True, ex="10n")
        tedge = _p_time(d, "tedge", "Tedge", ex="200p")
        if tedge >= tbit:
            raise PresetError("Edge time (Tedge) must be smaller than Bit period (Tbit)", ("tedge", "tbit"))
        runs = []
        for ch in clean:
            if runs and runs[-1][0] == ch:
                runs[-1][1] += 1
            else:
                runs.append([ch, 1])
        max_r = max(1, eff_max // 2)
        if len(runs) > max_r:
            runs = runs[:max_r]
            note = f"trimmed to {sum(c for _, c in runs)}/{len(clean)} bits ({eff_max}-pt limit)" if unlimited else f"trimmed to {sum(c for _, c in runs)}/{len(clean)} bits ({lim_hint})"
        bpos = 0
        for idx_r, (ch, cnt) in enumerate(runs):
            lv = vhi if ch == "1" else vlo
            raw.append((0.0 if idx_r == 0 else bpos * tbit + tedge, lv))
            bpos += cnt
            raw.append((bpos * tbit, lv))
    elif key == "chirp":
        f0 = _p_freq(d, "f0", "F0", "20M")
        f1 = _p_freq(d, "f1", "F1", "120M")
        amp = _p_volt(d, "amp", "Amp", pos=True, ex="500m")
        dc = _p_volt(d, "dc", "DC", ex="0")
        hi = 500 if unlimited else 22
        cyc = _p_int(d, "cycles", "Cycles", 3, hi, None if unlimited else "Max 22 cycles for vpwl (50-pt limit) \u2014 enter 3 to 22, or use vpwlf")
        cap = max(1, (eff_max - 1) // 2)
        if cyc > cap:
            cyc, note = cap, f"capped to {cap} cycles ({eff_max}-pt limit)"
        nh, tcur, rat = 2 * cyc, 0.0, f1 / f0
        raw = [(0.0, dc)]
        for k in range(nh):
            u = k / max(1, nh - 1)
            tcur += 0.5 / (f0 * (rat ** u))
            raw.append((tcur, dc + (amp if k % 2 == 0 else -amp)))
    elif key == "dither":
        dc = _p_volt(d, "dc", "DC", ex="0")
        amp = _p_volt(d, "amp", "Amp", pos=True, ex="50m")
        tstep = _p_time(d, "tstep", "Tstep", pos=True, ex="10n")
        hi = 1000 if unlimited else 40
        n_st = _p_int(d, "n", "N", 4, hi, None if unlimited else "Max 40 steps for vpwl (50-pt limit) \u2014 enter 4 to 40, or use vpwlf")
        seed = _p_int(d, "seed", "Seed", 0, 999999)
        dtype = str(d.get("dtype", "TPDF")).strip()
        if dtype not in ("TPDF", "Uniform", "LFSR"):
            raise PresetError("Type must be TPDF, Uniform, or LFSR", ("dtype",))
        tedge = 0.05 * tstep
        if dtype == "LFSR":
            reg = ((seed * 2654435761) & 0xFFFF) or 0xACE1
            runs = []
            for _ in range(n_st):
                bit = reg & 1
                fb = (reg ^ (reg >> 2) ^ (reg >> 3) ^ (reg >> 5)) & 1
                reg = (reg >> 1) | (fb << 15)
                if runs and runs[-1][0] == bit:
                    runs[-1][1] += 1
                else:
                    runs.append([bit, 1])
            max_r = max(1, eff_max // 2)
            if len(runs) > max_r:
                runs = runs[:max_r]
                note = f"trimmed to {sum(c for _, c in runs)}/{n_st} steps ({eff_max}-pt limit)" if unlimited else f"trimmed to {sum(c for _, c in runs)}/{n_st} steps ({lim_hint})"
            pos = 0
            for idx_r, (bit, cnt) in enumerate(runs):
                lv = dc + (amp if bit else -amp)
                raw.append((0.0 if idx_r == 0 else pos * tstep + tedge, lv))
                pos += cnt
                raw.append((pos * tstep, lv))
        else:
            cap = min(1000, max(4, eff_max // 2)) if unlimited else min(24, max(4, eff_max // 2))
            eff_n = n_st
            if eff_n > cap:
                eff_n = cap
                note = f"capped to {cap} steps ({2 * cap}/{eff_max} pts)" if unlimited else f"capped to {cap} steps (50-pt limit; use vpwlf)"
            rng = random.Random(seed)
            xs = [rng.random() - rng.random() for _ in range(eff_n)] if dtype == "TPDF" else [rng.uniform(-1.0, 1.0) for _ in range(eff_n)]
            mu = sum(xs) / len(xs)
            xs = [x - mu for x in xs]
            mx = max(abs(x) for x in xs)
            if mx > 1.0:
                xs = [x / mx for x in xs]
            for j, x in enumerate(xs):
                lv = dc + x * amp
                raw.append((0.0 if j == 0 else j * tstep + tedge, lv))
                raw.append(((j + 1) * tstep, lv))

    return _fmt_pairs(raw, eff_max, strict_mono=strict_mono), spec["edgetype"], note


_CSS_TPL = """
window,.background,.drw{{background:{win_bg};color:{fg};font:8.5pt "Liberation Sans","DejaVu Sans",sans-serif;}}
.red{{background:{red};min-height:2px;}}
.hdr,.bot,menu,expander>title{{background:{bar_bg};color:{fg};}}
.hdr{{border-bottom:1px solid {bdr_dk};padding:3px 8px;}}.bot{{border-top:1px solid {bdr_dk};padding:4px 8px;}}
.tb{{background:{tb_bg};border-bottom:1px solid {bdr_dk};padding:3px 8px;}}
.fbar{{background:{tb_bg};border-bottom:1px solid {bdr_dk};padding:3px 8px;}}
.fbar entry{{padding:1px 5px;min-height:19px;}}
.fbar button{{padding:1px 6px;min-height:19px;}}
.fwarn-bar{{background:{b_warn_bg};border-bottom:1px solid {b_warn_bdr};padding:3px 8px;}}
.fwarn-txt{{color:{b_warn_fg};font-weight:bold;font-size:8.1pt;}}
button.fwarnb{{background:{b_warn_bg};color:{b_warn_fg};border-color:{b_warn_bdr};padding:1px 7px;min-height:18px;font-weight:bold;}}
button.fwarnb:hover{{background:{act_bg};border-color:{accent};color:{act_fg};}}
.pbar{{background:{pbar_bg};border-bottom:1px solid {pbar_bdr};border-left:3px solid {accent};padding:3px 7px;}}
.ptag{{background:{ptag_bg};color:{ptag_fg};border:1px solid {ptag_bdr};border-radius:3px;padding:1px 6px;font-weight:bold;font-size:8pt;}}
.plbl{{color:{plbl_fg};font-size:8pt;}}
.pbar entry{{background:{pinp_bg};border-color:{pinp_bdr};padding:1px 3px;min-height:18px;}}
.pbar entry:focus{{border-color:{accent};background:{inp_foc_bg};}}
.pbar entry.perr{{background:{perr_bg};border-color:{perr_bdr};}}
.pbar combobox button.combo{{background:{pinp_bg};border-color:{pinp_bdr};color:{fg};padding:0 4px;min-height:18px;}}
button.pclose{{padding:0 5px;min-height:18px;min-width:20px;font-weight:bold;}}
button.pgear{{padding:1px 5px;min-width:22px;background:{ptag_bg};color:{ptag_fg};border-color:{ptag_bdr};}}
button.pgear:hover{{background:{act_bg};border-color:{accent};color:{act_fg};}}
.err-bar{{background:{err_bar_bg};border-bottom:1px solid {err_bar_bdr};padding:3px 8px;}}
.err-txt{{color:{err_txt_fg};font-weight:bold;font-size:8.3pt;}}
.brand{{color:{brand_fg};font-size:9.5pt;}}.mono,entry,treeview.view{{font-family:"DejaVu Sans Mono",monospace;}}
.inst{{color:{inst_fg};}}.badge,entry,scrolledwindow.tsw,treeview.view{{background:{inp_bg};color:{fg};}}
.badge{{border:1px solid {bdr_sub};border-radius:3px;padding:1px 6px;}}
.b-warn{{background:{b_warn_bg};color:{b_warn_fg};border-color:{b_warn_bdr};}}.b-lim{{background:{b_lim_bg};color:{b_lim_fg};border-color:{b_lim_bdr};}}
.cbox{{background:{cbox_bg};border:1px solid {bdr_dk};}}.drw{{border-left:1px solid {bdr_dk};padding:5px 6px;}}
.brand,.badge,.sec,.mid,button.ub:checked,button.okb,expander>title,treeview.view header button{{font-weight:bold;}}
.mid{{color:{mid_fg};margin-right:3px;}}.mdim{{color:{mdim_fg};margin-right:3px;}}.modl{{color:{modl_fg};}}
button{{background:{btn_bg};color:{btn_fg};border:1px solid {bdr};border-radius:3px;padding:2px 6px;min-height:19px;box-shadow:none;text-shadow:none;}}
button:hover{{background:{btn_hov_bg};border-color:{bdr_hov};color:{btn_hov_fg};}}
button:active,button:checked{{background:{act_bg};border-color:{accent};color:{act_fg};}}
button:disabled{{background:{btn_dis_bg};color:{btn_dis_fg};border-color:{btn_dis_bdr};}}
button.ub{{padding:1px 5px;min-width:22px;border-radius:2px;}}button.rb{{background:{tb_bg};color:{rb_fg};border-color:{rb_bdr};}}
button.rb:hover{{background:{btn_hov_bg};border-color:{bdr_hov};color:{btn_hov_fg};}}
button.ab{{min-width:56px;padding:2px 8px;}}button.okb{{background:{ok_bg};color:#fff;border-color:{ok_bdr};min-width:58px;padding:2px 8px;}}
button.okb:hover{{background:{ok_hov_bg};border-color:{ok_hov_bdr};color:#fff;}}button.okb:disabled{{background:{ok_dis_bg};color:{ok_dis_fg};border-color:{ok_dis_bdr};}}
button.fixb{{background:{fix_bg};color:{fix_fg};border-color:{fix_bdr};padding:1px 7px;min-height:18px;font-weight:bold;}}
button.fixb:hover{{background:{fix_hov_bg};border-color:{fix_hov_bdr};color:{fix_fg};}}
entry,combobox button.combo{{border:1px solid {bdr};border-radius:2px;min-height:19px;min-width:0;}}
entry{{padding:1px 4px;caret-color:{accent};}}entry:focus{{border-color:{accent};background:{inp_foc_bg};}}
entry selection{{background:{sel_bg};color:{sel_fg};}}
entry:disabled{{background:{inp_dis_bg};color:{inp_dis_fg};border-color:{inp_dis_bdr};}}entry.sym{{color:{sym_fg};font-style:italic;}}
entry.merr{{background:{perr_bg};border-color:{perr_bdr};}}
combobox button.combo{{background:{bar_bg};color:{fg};padding:0 4px;}}menu{{border:1px solid {bdr};}}menuitem{{padding:3px 10px;color:{fg};}}
menuitem:hover,treeview.view:selected,treeview.view:selected:focus{{background:{sel_bg};color:{sel_fg};}}
scrolledwindow.tsw{{border:1px solid {bdr_dk};}}treeview.view{{border-color:{tv_grid};}}
treeview.view header button{{background:{tv_hdr_bg};color:{tv_hdr_fg};border:0;border-right:1px solid {tv_hdr_bdr};border-bottom:1px solid {bdr_dk};border-radius:0;padding:2px 5px;}}
expander>title{{border:1px solid {bdr_sub};border-radius:2px;padding:2px 5px;}}.mbox{{background:{mbox_bg};border:1px solid {mbox_bdr};border-top:0;padding:4px;}}
.modl{{font-size:8pt;}}
.qmark{{background:{qm_bg};color:{qm_fg};border:1px solid {qm_bdr};border-radius:9px;min-width:15px;min-height:15px;padding:0;font-size:7.4pt;font-weight:bold;}}
.qmark.qmark-hov{{background:{qm_hov_bg};color:{qm_hov_fg};border-color:{qm_hov_bdr};}}
window.hpop{{background:{hp_bg};color:{hp_fg};border:0;border-radius:0;}}
.hpop-box{{background:{hp_bg};border:1px solid {accent};border-left:3px solid {accent};padding:7px 9px;}}
.hpop-t{{color:{hp_t_fg};font-weight:bold;font-size:8.5pt;}}
.hpop-sep{{background:{hp_sep};min-height:1px;margin:3px 0;}}
.hpop-b{{color:{hp_fg};font-size:8pt;}}
.st-info{{color:{st_info};}}.st-ok{{color:{st_ok};}}.st-warn{{color:{st_warn};}}.st-err{{color:{st_err};}}
scrollbar{{background:{sb_bg};}}scrollbar slider{{background:{sb_sl};border-radius:3px;min-width:6px;min-height:6px;}}
separator.vs{{background:{vs_bg};min-width:1px;margin:2px 0;}}
tooltip,tooltip.background{{background:{tt_bg};color:{tt_fg};border:1px solid {accent};}}
"""


def _build_css(pal):
    return _CSS_TPL.format(**pal)


class DwellHelp:
    """500ms dwell-hover rich helpdoc popup (non-focus-stealing, X11 + Xwayland safe)."""

    def __init__(self, parent, delay_ms=500):
        self.parent = parent
        self.delay_ms = max(50, int(delay_ms))
        self._timer = None
        self._target = None
        self._shown_for = None
        self._specs = {}
        self._win = Gtk.Window(type=Gtk.WindowType.POPUP)
        self._win.set_type_hint(Gdk.WindowTypeHint.TOOLTIP)
        self._win.set_accept_focus(False)
        self._win.set_focus_on_map(False)
        self._win.set_decorated(False)
        self._win.set_resizable(False)
        self._win.set_skip_taskbar_hint(True)
        self._win.set_skip_pager_hint(True)
        self._win.set_transient_for(parent)
        self._win.get_style_context().add_class("hpop")
        self._win.connect("realize", _no_sync)
        bx = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        bx.get_style_context().add_class("hpop-box")
        self._tlbl = Gtk.Label(xalign=0.0, wrap=True, max_width_chars=42)
        self._tlbl.set_line_wrap_mode(Pango.WrapMode.WORD_CHAR)
        self._tlbl.get_style_context().add_class("hpop-t")
        sep = Gtk.DrawingArea(height_request=1)
        sep.get_style_context().add_class("hpop-sep")
        self._blbl = Gtk.Label(xalign=0.0, wrap=True, max_width_chars=45)
        self._blbl.set_line_wrap_mode(Pango.WrapMode.WORD_CHAR)
        self._blbl.get_style_context().add_class("hpop-b")
        bx.pack_start(self._tlbl, False, False, 0)
        bx.pack_start(sep, False, False, 0)
        bx.pack_start(self._blbl, False, False, 0)
        self._win.add(bx)
        self._sep = sep
        for sig in ("key-press-event", "button-press-event", "focus-out-event", "configure-event", "unmap-event"):
            parent.connect(sig, lambda *_a: (self.hide(), False)[1])
        parent.connect("hide", lambda *_a: self.hide())

    def attach(self, widget, title, body="", hover_lbl=None):
        """Attach 500ms dwell helpdoc to widget. title/body may be strings or a 0-arg callable returning (title, body)."""
        if widget in self._specs:
            self._specs[widget] = (title, body, hover_lbl)
            return widget
        self._specs[widget] = (title, body, hover_lbl)
        widget.set_tooltip_text(None)
        em = Gdk.EventMask
        widget.add_events(em.ENTER_NOTIFY_MASK | em.LEAVE_NOTIFY_MASK | em.BUTTON_PRESS_MASK | em.SCROLL_MASK)
        widget.connect("enter-notify-event", self._on_enter)
        widget.connect("leave-notify-event", self._on_leave)
        widget.connect("button-press-event", self._on_cancel)
        widget.connect("scroll-event", self._on_cancel)
        widget.connect("unmap", lambda w: self._on_unmap(w))
        widget.connect("destroy", lambda w: self._on_destroy(w))
        return widget

    def _set_hov_style(self, widget, on):
        spec = self._specs.get(widget)
        if not spec or spec[2] is None:
            return
        lbl = spec[2]
        sc = lbl.get_style_context()
        sc.add_class("qmark-hov") if on else sc.remove_class("qmark-hov")
        gw = widget.get_window()
        if gw:
            try:
                gw.set_cursor(Gdk.Cursor.new_from_name(gw.get_display(), "help") if on else None)
            except Exception:
                pass

    def _cancel_timer(self):
        if self._timer is not None:
            try:
                GLib.source_remove(self._timer)
            except Exception:
                pass
            self._timer = None

    def hide(self):
        self._cancel_timer()
        if self._target is not None:
            self._set_hov_style(self._target, False)
        self._target = None
        self._shown_for = None
        if self._win and self._win.get_visible():
            self._win.hide()

    def _on_enter(self, widget, ev):
        if ev.detail == Gdk.NotifyType.INFERIOR or ev.mode == Gdk.CrossingMode.GRAB:
            return False
        if self._target is not None and self._target is not widget:
            self._set_hov_style(self._target, False)
            if self._win.get_visible():
                self._win.hide()
                self._shown_for = None
        self._cancel_timer()
        self._target = widget
        self._set_hov_style(widget, True)
        self._timer = GLib.timeout_add(self.delay_ms, self._show_for, widget)
        return False

    def _on_leave(self, widget, ev):
        if ev.detail == Gdk.NotifyType.INFERIOR:
            return False
        self._set_hov_style(widget, False)
        if self._target is widget or self._shown_for is widget:
            self.hide()
        return False

    def _on_cancel(self, widget, _ev):
        if self._target is widget or self._shown_for is widget:
            self.hide()
        return False

    def _on_unmap(self, widget):
        self._set_hov_style(widget, False)
        if self._target is widget or self._shown_for is widget:
            self.hide()

    def _on_destroy(self, widget):
        if self._target is widget or self._shown_for is widget:
            self.hide()
        self._specs.pop(widget, None)

    def _resolve_text(self, widget):
        spec = self._specs.get(widget)
        if not spec:
            return None, None
        t, b, _ = spec
        if callable(t):
            res = t()
            return (res[0], res[1]) if isinstance(res, tuple) else (str(res), "")
        return str(t or ""), str(b or "")

    def _widget_screen_rect(self, widget):
        gw = widget.get_window()
        if gw is None:
            return None
        try:
            org = gw.get_origin()
            ox, oy = int(org[-2]), int(org[-1])
        except Exception:
            return None
        al = widget.get_allocation()
        if widget.get_has_window():
            return ox, oy, max(1, al.width), max(1, al.height)
        return ox + al.x, oy + al.y, max(1, al.width), max(1, al.height)

    def _show_for(self, widget):
        self._timer = None
        if self._target is not widget or not widget.get_mapped() or not self.parent.get_visible():
            return False
        title, body = self._resolve_text(widget)
        if not title and not body:
            return False
        rect = self._widget_screen_rect(widget)
        if rect is None:
            return False
        wx, wy, ww, wh = rect
        self._tlbl.set_text(title)
        self._blbl.set_text(body)
        self._win.get_child().show_all()
        self._tlbl.set_visible(bool(title))
        self._sep.set_visible(bool(title and body))
        self._blbl.set_visible(bool(body))
        self._win.resize(1, 1)
        _, nat = self._win.get_preferred_size()
        pw = max(120, min(320, nat.width))
        ph = max(28, nat.height)
        px, py = wx, wy + wh + 6
        pgw = self.parent.get_window()
        if pgw is not None:
            try:
                porg = pgw.get_origin()
                px0, py0, pw0, ph0 = int(porg[-2]), int(porg[-1]), pgw.get_width(), pgw.get_height()
                if px + pw > px0 + pw0 - 6:
                    px = min(wx + ww - pw, px0 + pw0 - pw - 6)
                if px < px0 + 6:
                    px = px0 + 6
                if py + ph > py0 + ph0 - 6 and wy - ph - 6 >= py0 + 6:
                    py = wy - ph - 6
            except Exception:
                pass
        wa = self.parent._monitor_workarea(wx + ww // 2, wy + wh // 2)
        if wa:
            mx, my, mw, mh = wa
            if py + ph > my + mh - 6:
                py = wy - ph - 6
            px = max(mx + 6, min(px, mx + max(6, mw - pw - 6)))
            py = max(my + 6, min(py, my + max(6, mh - ph - 6)))
        self._win.move(int(px), int(py))
        self._win.show()
        self._shown_for = widget
        return False

    def destroy(self):
        self.hide()
        self._specs.clear()
        if self._win is not None:
            self._win.destroy()
            self._win = None


def wave_rms(pts, hs=False):
    """Exact piecewise RMS over [pts[0][0], pts[-1][0]] for linear or halfsine PWL segments."""
    if len(pts) < 2:
        return None
    t_span = pts[-1][0] - pts[0][0]
    if t_span <= 1e-24:
        return None
    acc = 0.0
    for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
        dt = t1 - t0
        if dt <= 0.0:
            continue
        if hs and abs(v1 - v0) > 1e-18:
            acc += dt * (3.0 * v0 * v0 + 2.0 * v0 * v1 + 3.0 * v1 * v1) / 8.0
        else:
            acc += dt * (v0 * v0 + v0 * v1 + v1 * v1) / 3.0
    return math.sqrt(max(0.0, acc / t_span))


def eval_pwl(pts, t_q, hs=False):
    """Evaluate PWL waveform (linear or halfsine) at time t_q with flat endpoint holds."""
    if not pts:
        return 0.0
    if t_q <= pts[0][0]:
        return pts[0][1]
    if t_q >= pts[-1][0]:
        return pts[-1][1]
    for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
        if t_q <= t1:
            dt = t1 - t0
            if dt <= 1e-24:
                return v1
            u = max(0.0, min(1.0, (t_q - t0) / dt))
            if hs and abs(v1 - v0) > 1e-18:
                return v0 + (v1 - v0) * 0.5 * (1.0 - math.cos(math.pi * u))
            return v0 + (v1 - v0) * u
    return pts[-1][1]


def compute_effective(base_pts, mods):
    """Compute Spectre transformed PWL points (td, vo, scale, stretch, rms) or None if identity."""
    if not base_pts:
        return None
    hs = str(mods.get("edgetype", "") or "").strip().lower() == "halfsine"
    td = parse_eng(mods.get("td", ""), "t")
    vo = parse_eng(mods.get("vo", ""), "v")
    sc = parse_eng(mods.get("scale", ""), "g")
    st = parse_eng(mods.get("stretch", ""), "g")
    rms_v = parse_eng(mods.get("rms", ""), "v")
    if st is not None and st <= 0.0:
        st = None
    if rms_v is not None and rms_v <= 0.0:
        rms_v = None
    if all(x is None for x in (td, vo, sc, st, rms_v)):
        return None
    td = td or 0.0
    vo = vo or 0.0
    sc = 1.0 if sc is None else sc
    st = 1.0 if st is None else st
    rms_gain = 1.0
    if rms_v is not None:
        cur_rms = wave_rms(base_pts, hs)
        if cur_rms is not None and cur_rms > 1e-18:
            rms_gain = rms_v / cur_rms
    if (abs(td) <= 1e-24 and abs(vo) <= 1e-18 and abs(sc - 1.0) <= 1e-12
            and abs(st - 1.0) <= 1e-12 and abs(rms_gain - 1.0) <= 1e-12):
        return None
    return [(td + t * st, vo + (v * rms_gain) * sc) for t, v in base_pts]


def compute_period_spec(src_pts, mods):
    """Return (per_eff, tw_eff, short_flag) for Spectre pwlperiod * stretch and twidth * stretch."""
    if not src_pts:
        return None, 0.0, False
    per = parse_eng(mods.get("pwlperiod", ""), "t")
    if per is None or per <= 1e-24:
        return None, 0.0, False
    st = parse_eng(mods.get("stretch", ""), "g")
    st_eff = st if (st is not None and st > 0.0) else 1.0
    per_eff = per * st_eff
    span = src_pts[-1][0] - src_pts[0][0]
    if per_eff < span - ulp_eps(per_eff, span):
        return per_eff, 0.0, True
    tw = parse_eng(mods.get("twidth", ""), "t")
    if tw is not None and tw >= 0.0:
        tw_eff = min(per_eff, tw * st_eff)
    else:
        tw_eff = per_eff / 1000.0
    return per_eff, tw_eff, False


def period_repeat_segs(src_pts, per_eff, tw_eff, hs, k):
    """Return (hold_seg_or_None, wrap_linear_seg, body_pts) for k-th repeat (k >= 1)."""
    t0, v0 = src_pts[0]
    tm, vm = src_pts[-1]
    sh_prev = (k - 1) * per_eff
    sh_cur = k * per_eff
    t_rel_wrap = t0 + per_eff - tw_eff
    v_wrap = eval_pwl(src_pts, t_rel_wrap, hs)
    hold_seg = None
    if t_rel_wrap > tm + ulp_eps(t_rel_wrap, tm):
        hold_seg = [(tm + sh_prev, vm), (t_rel_wrap + sh_prev, vm)]
    wrap_seg = [(t_rel_wrap + sh_prev, v_wrap), (t0 + sh_cur, v0)]
    if t_rel_wrap >= tm - ulp_eps(t_rel_wrap, tm):
        body = [(t + sh_cur, v) for t, v in src_pts]
    else:
        body = [(t + sh_cur, v) for t, v in src_pts if t < t_rel_wrap - ulp_eps(t, t_rel_wrap)]
        body.append((t_rel_wrap + sh_cur, v_wrap))
    return hold_seg, wrap_seg, body


def validate_mods(mods):
    """Return (bad_keys_set, error_list, sym_keys_list) for all 14 Spectre modifiers."""
    bad, errs, syms = set(), [], []
    pf = str(mods.get("pwlfilter", "") or "").strip()
    if pf not in ("", "none", "nrc"):
        bad.add("pwlfilter")
        errs.append(f"Filter (pwlfilter) '{pf}' is invalid \u2014 choose default, none, or nrc")
    et = str(mods.get("edgetype", "") or "").strip()
    if et not in ("", "linear", "halfsine"):
        bad.add("edgetype")
        errs.append(f"Edge Shape (edgetype) '{et}' is invalid \u2014 choose default, linear, or halfsine")
    ab = str(mods.get("abstime", "") or "").strip()
    if ab not in ("", "1", "0"):
        bad.add("abstime")
        errs.append(f"Time Mode (abstime) '{ab}' is invalid \u2014 choose default, 1 (Abs), or 0 (Rel)")

    parsed = {}
    for k in MODS:
        _, kind, choices, _, _ = MOD_SPECS[k]
        if choices is not None:
            continue
        if k in ("rolloff", "pwlbandwidth") and pf != "nrc":
            continue
        raw = str(mods.get(k, "") or "").strip()
        if not raw:
            continue
        if not valid_cdf_val(raw, kind):
            bad.add(k)
            mname, mex = MOD_NAMES[k]
            errs.append(_explain_val_err(raw, kind, mname, mex))
            continue
        if kind != "raw":
            num = parse_eng(raw, kind)
            if num is None:
                syms.append(k)
            else:
                parsed[k] = num

    if "stretch" in parsed and parsed["stretch"] <= 0.0:
        bad.add("stretch")
        errs.append("Time Scale (stretch) must be > 0 (e.g. 1 or 2)")
    if "pwlperiod" in parsed and parsed["pwlperiod"] <= 0.0:
        bad.add("pwlperiod")
        errs.append("Period (pwlperiod) must be > 0 (e.g. 100n)")
    if "twidth" in parsed and parsed["twidth"] < 0.0:
        bad.add("twidth")
        errs.append("Transition Width (twidth) cannot be negative (enter 0 or e.g. 5n)")
    if "twidth" in parsed and "pwlperiod" in parsed and parsed["pwlperiod"] > 0.0:
        tw_v, per_v = parsed["twidth"], parsed["pwlperiod"]
        if tw_v >= per_v - ulp_eps(tw_v, per_v):
            bad.add("twidth")
            errs.append("Transition Width (twidth) must be smaller than Period (pwlperiod)")
    if "rms" in parsed and parsed["rms"] < 0.0:
        bad.add("rms")
        errs.append("Target RMS (rms) cannot be negative (enter 0 or e.g. 0.5)")
    if "rolloff" in parsed and not (0.0 <= parsed["rolloff"] <= 1.0):
        bad.add("rolloff")
        errs.append("Rolloff must be between 0 and 1 (e.g. 0.2)")
    if "pwlbandwidth" in parsed and parsed["pwlbandwidth"] <= 0.0:
        bad.add("pwlbandwidth")
        errs.append("Bandwidth (pwlbandwidth) must be > 0 (e.g. 100M)")
    return bad, errs, syms


class WaveformCanvas(Gtk.DrawingArea):
    ML, MR, MT, MB = 56, 18, 24, 36

    def __init__(self, app):
        super().__init__(can_focus=True, hexpand=True, vexpand=True)
        self.app = app
        self.set_size_request(360, 260)
        e = Gdk.EventMask
        self.add_events(e.BUTTON_PRESS_MASK | e.BUTTON_RELEASE_MASK | e.POINTER_MOTION_MASK | e.SCROLL_MASK | e.SMOOTH_SCROLL_MASK | e.KEY_PRESS_MASK | e.KEY_RELEASE_MASK | e.LEAVE_NOTIFY_MASK)
        self.xmin, self.xmax, self.ymin, self.ymax = 0.0, 100e-9, -0.2, 2.0
        self.hov = self.hmid = self.mpx = self.drag = self._rins = self.axis_hov = self._last_sm_t = None
        self.space = False
        for s, f in (("draw", self._draw), ("button-press-event", self._press), ("button-release-event", self._release),
                     ("motion-notify-event", self._motion), ("scroll-event", self._scroll), ("leave-notify-event", self._leave),
                     ("key-press-event", self._key), ("key-release-event", self._key)):
            self.connect(s, f)

    def _zone(self, px, py):
        a = self.get_allocation()
        x0, y0, pw, ph = self._rect()
        x1, y1 = x0 + pw, y0 + ph
        if not (0 <= px <= a.width and 0 <= py <= a.height):
            return None
        if x0 < px < x1 and y0 < py < y1:
            return "plot"
        if py >= y1 and px >= x0 - 8:
            if px <= x0 and py <= y1 + 8 and (px - x0) + (py - y1) < 0:
                return "y"
            return "x"
        if (px <= x0 and py <= y1 + 8) or (py <= y0 and px <= x0 + 22):
            return "y"
        return "plot" if self._in(px, py, 24) else None

    def _rect(self):
        a = self.get_allocation()
        return float(self.ML), float(self.MT), max(40.0, a.width - self.ML - self.MR), max(40.0, a.height - self.MT - self.MB)

    def tv2px(self, t, v):
        x0, y0, pw, ph = self._rect()
        return x0 + (t - self.xmin) / max(self.xmax - self.xmin, 1e-24) * pw, y0 + (1 - (v - self.ymin) / max(self.ymax - self.ymin, 1e-24)) * ph

    def px2tv(self, px, py):
        x0, y0, pw, ph = self._rect()
        return self.xmin + (px - x0) / pw * (self.xmax - self.xmin), self.ymin + (1 - (py - y0) / ph) * (self.ymax - self.ymin)

    def _in(self, px, py, pad=8.0):
        x0, y0, pw, ph = self._rect()
        return x0 - pad <= px <= x0 + pw + pad and y0 - pad <= py <= y0 + ph + pad

    def _steps(self):
        _, _, pw, ph = self._rect()
        xm, ym = nice_step(self.xmax - self.xmin, max(4, min(9, int(pw / 88)))), nice_step(self.ymax - self.ymin, max(4, min(7, int(ph / 56))))
        return xm, xm / 5, ym, ym / 5

    def _coords(self):
        pts, n = self.app.points, len(self.app.points)
        if not n:
            return []
        vn = [p["vNum"] for p in pts if p["vNum"] is not None]
        vm = 0.5 * (min(vn) + max(vn)) if vn else 0.5 * (self.ymin + self.ymax)

        def itp_v(i):
            p = next((j for j in range(i - 1, -1, -1) if pts[j]["vNum"] is not None), None)
            q = next((j for j in range(i + 1, n) if pts[j]["vNum"] is not None), None)
            if p is not None and q is not None:
                return pts[p]["vNum"] + (i - p) / (q - p) * (pts[q]["vNum"] - pts[p]["vNum"])
            return pts[p]["vNum"] if p is not None else (pts[q]["vNum"] if q is not None else vm)

        if self.app.is_rel_time():
            pos_dt = [p["tNum"] for i, p in enumerate(pts) if i > 0 and p["tNum"] is not None and p["tNum"] > 1e-24]
            def_dt = (sum(pos_dt) / len(pos_dt)) if pos_dt else max(self.app.uscale() * 2.0, 1e-9)
            out, acc = [], 0.0
            for i, p in enumerate(pts):
                dt = p["tNum"]
                if i == 0:
                    acc = float(dt) if dt is not None else 0.0
                else:
                    acc += float(dt) if dt is not None else def_dt
                v_val = float(p["vNum"] if p["vNum"] is not None else itp_v(i))
                out.append((acc, v_val, dt is None, p["vNum"] is None))
            return out

        tn = [p["tNum"] for p in pts if p["tNum"] is not None]
        t0, t1 = (min(tn), max(tn)) if tn else (self.xmin + 0.1 * (self.xmax - self.xmin), self.xmax - 0.1 * (self.xmax - self.xmin))
        t1 = t1 if t1 > t0 else t0 + max(self.app.uscale() * 10, 1e-9)

        def itp_t(i):
            p = next((j for j in range(i - 1, -1, -1) if pts[j]["tNum"] is not None), None)
            q = next((j for j in range(i + 1, n) if pts[j]["tNum"] is not None), None)
            if p is not None and q is not None:
                return pts[p]["tNum"] + (i - p) / (q - p) * (pts[q]["tNum"] - pts[p]["tNum"])
            if p is not None:
                return pts[p]["tNum"] + (i - p) * (t1 - t0) * 0.15
            if q is not None:
                return max(0.0, pts[q]["tNum"] - (q - i) * (t1 - t0) * 0.15)
            return t0 + i / max(1, n - 1) * (t1 - t0)

        return [(float(p["tNum"] if p["tNum"] is not None else itp_t(i)),
                 float(p["vNum"] if p["vNum"] is not None else itp_v(i)),
                 p["tNum"] is None, p["vNum"] is None) for i, p in enumerate(pts)]

    def _eff(self, base_pts=None):
        if base_pts is None:
            base_pts = [(t, v) for t, v, _, _ in self._coords()]
        return compute_effective(base_pts, self.app.mods)

    def auto_fit(self, blank_ok=True):
        sc = self.app.uscale()
        if self.app.blank and blank_ok:
            self.xmin, self.xmax, self.ymin, self.ymax = -0.5 * sc, 10.5 * sc, -0.25, 2.05
            return self.queue_draw()
        cs = self._coords()
        has_tn = any(p["tNum"] is not None for p in self.app.points)
        has_vn = any(p["vNum"] is not None for p in self.app.points)
        ts = [c[0] for c in cs] if has_tn else []
        vs = [c[1] for c in cs] if has_vn else []
        btv = [(t, v) for t, v, _, _ in cs]
        eff = self._eff(btv)
        if eff:
            ts += [t for t, _ in eff]
            vs += [v for _, v in eff]
        src = eff if eff else btv
        per_eff, _, per_short = compute_period_spec(src, self.app.mods)
        if per_eff and not per_short and src:
            ts.append(src[0][0] + per_eff * 1.45)
        for vals, a0, a1, d0, d1, mp, fr, eps, c0 in ((ts, "xmin", "xmax", -0.5 * sc, 10.5 * sc, sc * 5, 0.08, 1e-24, True),
                                                      (vs, "ymin", "ymax", -0.25, 2.05, 0.5, 0.16, 1e-18, False)):
            if not vals:
                lo, hi = d0, d1
            else:
                v0, v1 = min(vals), max(vals)
                sp = v1 - v0
                pad = max(abs(v1) * (0.25 if c0 else 0.35), mp) if sp <= eps else sp * fr
                lo, hi = (min(0.0, v0 - pad) if c0 and sp <= eps else v0 - pad), v1 + pad
            setattr(self, a0, lo)
            setattr(self, a1, hi)
        self.queue_draw()

    def ensure_visible(self):
        cs = self._coords()
        ts = [c[0] for c in cs if not c[2]]
        vs = [c[1] for c in cs if not c[3]]
        if (ts and (min(ts) < self.xmin or max(ts) > self.xmax)) or (vs and (min(vs) < self.ymin or max(vs) > self.ymax)):
            self.auto_fit(False)
        else:
            self.queue_draw()

    def _hit(self, px, py):
        x0, y0, pw, ph = self._rect()
        sx = pw / max(self.xmax - self.xmin, 1e-24)
        sy = ph / max(self.ymax - self.ymin, 1e-24)
        xmin, ymin, y_bot = self.xmin, self.ymin, y0 + ph
        best, bd = None, 110.25
        for i, (t, v, _, _) in enumerate(self._coords()):
            x = x0 + (t - xmin) * sx
            y = y_bot - (v - ymin) * sy
            d = (px - x) ** 2 + (py - y) ** 2
            if d <= bd and (best is None or d < bd - 1 or i == self.app.sel):
                best, bd = i, d
        return best

    def _hit_mid(self, px, py):
        if self.app.blank:
            return None
        x0, y0, pw, ph = self._rect()
        sx = pw / max(self.xmax - self.xmin, 1e-24)
        sy = ph / max(self.ymax - self.ymin, 1e-24)
        xmin, ymin, y_bot = self.xmin, self.ymin, y0 + ph
        cs, bd, btv = self._coords(), 121.0, None
        for (t0, v0, _, _), (t1, v1, _, _) in zip(cs, cs[1:]):
            px0, py0 = x0 + (t0 - xmin) * sx, y_bot - (v0 - ymin) * sy
            px1, py1 = x0 + (t1 - xmin) * sx, y_bot - (v1 - ymin) * sy
            sl = (px1 - px0) ** 2 + (py1 - py0) ** 2
            if sl >= 576:
                u = ((px - px0) * (px1 - px0) + (py - py0) * (py1 - py0)) / sl
                if 0.15 <= u <= 0.85:
                    d = (px - px0 - u * (px1 - px0)) ** 2 + (py - py0 - u * (py1 - py0)) ** 2
                    if d < bd:
                        bd, btv = d, (t0 + u * (t1 - t0), v0 + u * (v1 - v0))
        return btv

    def _snap(self, t, v, alt=False):
        if not self.app.snap or alt:
            return t, v
        _, xm, _, ym = self._steps()
        ts, vs = round(t / xm) * xm if xm > 0 else t, round(v / ym) * ym if ym > 0 else v
        return (0.0 if abs(ts) < xm * 0.45 else ts), (0.0 if abs(vs) < ym * 0.45 else vs)

    def _cur(self, nm):
        w = self.get_window()
        if w:
            try:
                w.set_cursor(Gdk.Cursor.new_from_name(w.get_display(), nm) if nm else None)
            except Exception:
                w.set_cursor(None)

    def _press(self, _w, ev):
        self.grab_focus()
        px, py, alt = ev.x, ev.y, bool(ev.state & Gdk.ModifierType.MOD1_MASK)
        self.mpx = (px, py)
        if ev.button == 2 or (ev.button == 1 and self.space):
            self.drag = {"m": "pan", "px": (px, py), "vw": (self.xmin, self.xmax, self.ymin, self.ymax)}
            self._cur("grabbing")
        elif ev.button == 3:
            h = self._hit(px, py)
            if h is not None:
                self.app.del_pt(h)
                self.hov = self._hit(px, py)
        elif ev.button == 1 and ev.type == Gdk.EventType._2BUTTON_PRESS:
            if self._rins and (px - self._rins[0]) ** 2 + (py - self._rins[1]) ** 2 <= 256 and len(self.app.undo_s) == self._rins[2]:
                self.app.step_hist(True, True)
                self._rins = self.drag = None
            elif self._hit(px, py) is not None:
                return False
            self.auto_fit()
            self.app.status("Viewport fitted")
        elif ev.button == 1 and ev.type == Gdk.EventType.BUTTON_PRESS and self._in(px, py, 12):
            h = self._hit(px, py)
            if h is not None and not self.app.blank:
                self._rins = None
                self.app.sel_pt(h)
                t0, v0, ts, vs = self._coords()[h]
                if ts and vs:
                    self.app.status(f"Point #{h + 1} uses a variable \u2014 edit its t or V box above", "warn")
                else:
                    self.drag = {"m": "pt", "i": h, "px": (px, py), "tv": (t0, v0), "mv": False, "sn": self.app.capture(),
                                 "orig_pts": [dict(p) for p in self.app.points], "orig_cum": [c[0] for c in self._coords()],
                                 "lk": "", "alt": alt, "lim": None}
                self._cur("grabbing" if self.drag else "pointer")
            elif self._in(px, py, 4):
                tn, vn = self._snap(*(self._hit_mid(px, py) or self.px2tv(px, py)), alt)
                clamped = tn < 0.0
                tn = max(0.0, tn)
                idx = self.app.ins_pt(tn, vn)
                if idx is not None:
                    if clamped:
                        self.app.status(f"Added Point #{idx + 1} at t = 0 (type negative time in the box if needed)")
                    self._rins = (px, py, len(self.app.undo_s))
                    self.drag = {"m": "pt", "i": idx, "px": (px, py), "tv": (tn, vn), "mv": False, "sn": None,
                                 "orig_pts": [dict(p) for p in self.app.points], "orig_cum": [c[0] for c in self._coords()],
                                 "lk": "", "alt": alt, "lim": None}
                    self._cur("grabbing")
            else:
                return False
        else:
            return False
        self.queue_draw()
        return True

    def _motion(self, _w, ev):
        px, py = ev.x, ev.y
        self.mpx, d = (px, py), self.drag
        sh = bool(ev.state & Gdk.ModifierType.SHIFT_MASK)
        alt = bool(ev.state & Gdk.ModifierType.MOD1_MASK)
        ctrl = bool(ev.state & Gdk.ModifierType.CONTROL_MASK)
        if d and d["m"] == "pan":
            _, _, pw, ph = self._rect()
            ox0, ox1, oy0, oy1 = d["vw"]
            dt, dv = -(px - d["px"][0]) / pw * (ox1 - ox0), (py - d["px"][1]) / ph * (oy1 - oy0)
            self.xmin, self.xmax, self.ymin, self.ymax = ox0 + dt, ox1 + dt, oy0 + dv, oy1 + dv
        elif d and d["m"] == "pt" and 0 <= d["i"] < len(self.app.points):
            i, pt = d["i"], self.app.points[d["i"]]
            tn, vn = self._snap(*self.px2tv(px, py), alt)
            dx, dy = abs(px - d["px"][0]), abs(py - d["px"][1])
            d["alt"], d["lk"], d["lim"] = alt, "", None
            if dx > 2 or dy > 2:
                d["mv"], self._rins = True, None
                if sh:
                    if dx >= dy:
                        vn, d["lk"] = d["tv"][1], "H-Lock"
                    else:
                        tn, d["lk"] = d["tv"][0], "V-Lock"
            if d["mv"]:
                if d["sn"] is not None:
                    self.app.push_undo(d["sn"])
                    d["sn"] = None
                t_upd = None
                if pt["tNum"] is not None:
                    if self.app.is_rel_time():
                        orig_cum = d.get("orig_cum") or [c[0] for c in self._coords()]
                        prev_cum = orig_cum[i - 1] if i > 0 and i - 1 < len(orig_cum) else 0.0
                        if tn < prev_cum:
                            tn = prev_cum
                            d["lim"] = (prev_cum, f"Reached Point #{i} (step = 0)" if i > 0 else "Reached t = 0")
                        t_upd = max(0.0, tn - prev_cum)
                    else:
                        orig = d["orig_pts"]
                        pi = next((j for j in range(i - 1, -1, -1) if orig[j]["tNum"] is not None), None)
                        ni = next((j for j in range(i + 1, len(orig)) if orig[j]["tNum"] is not None), None)
                        lo_t = max(0.0, orig[pi]["tNum"]) if pi is not None else 0.0
                        hi_t = orig[ni]["tNum"] if ni is not None else None
                        # Always clamp >= lo_t (never fold left or negative on canvas drag)
                        if tn < lo_t:
                            tn = lo_t
                            d["lim"] = (lo_t, f"Stopped at Point #{pi + 1}" if (pi is not None and orig[pi]["tNum"] >= 0) else "Stopped at t = 0")
                        ripple = 0.0
                        if hi_t is not None and hi_t >= lo_t - ulp_eps(hi_t, lo_t) and tn > hi_t:
                            if ctrl:
                                ripple = tn - hi_t
                                d["lk"] = (d["lk"] + "+Push").lstrip("+")
                            else:
                                tn = hi_t
                                d["lim"] = (hi_t, f"Stopped at Point #{ni + 1} \u2014 hold Ctrl to push later points")
                        # Apply ripple to subsequent numeric points only when rippling (or unwinding a ripple)
                        if ripple > 0.0 or d.get("rippled"):
                            sc = self.app.uscale()
                            for j in range(i + 1, len(self.app.points)):
                                if j < len(orig) and orig[j]["tNum"] is not None:
                                    ntj = orig[j]["tNum"] + ripple
                                    self.app.points[j]["tNum"] = ntj
                                    self.app.points[j]["t"] = fmt_eng(ntj, pref=sc) if ripple > 0.0 else orig[j]["t"]
                            d["rippled"] = ripple > 0.0
                        t_upd = tn
                self.app.drag_pt(i, t_upd, None if pt["vNum"] is None else vn)
                self.hov = i
        elif self.space:
            self.hov = self.hmid = self.axis_hov = None
            self._cur("grab")
        else:
            h = self._hit(px, py) if (not self.app.blank and self._in(px, py, 10)) else None
            if h is not None:
                self.hov, self.hmid, self.axis_hov = h, None, None
                self._cur("pointer")
            else:
                z = self._zone(px, py)
                if z in ("x", "y"):
                    self.hov = self.hmid = None
                    self.axis_hov = z
                    self._cur("ew-resize" if z == "x" else "ns-resize")
                elif self._in(px, py, 10):
                    self.hov = self.axis_hov = None
                    self.hmid = self._hit_mid(px, py)
                    self._cur("crosshair")
                else:
                    self.hov = self.hmid = self.axis_hov = None
                    self._cur(None)
        self.queue_draw()
        return True

    def _release(self, _w, _ev):
        if not self.drag:
            return False
        if self.drag["m"] == "pt" and self.drag["mv"]:
            self.app.sync_views()
            self.ensure_visible()
        self.drag = None
        self._cur("grab" if self.space else "crosshair")
        self.queue_draw()
        return True

    def _scroll(self, _w, ev):
        zone = self._zone(ev.x, ev.y)
        if not zone:
            return False
        d = 0.0
        if ev.direction == Gdk.ScrollDirection.SMOOTH:
            ok, dx, dy = ev.get_scroll_deltas()
            if ok:
                d = dy if abs(dy) > 1e-6 else (dx if abs(dx) > 1e-6 else 0.0)
            if d:
                self._last_sm_t = ev.time
        else:
            if self._last_sm_t is not None and ev.time and ev.time == self._last_sm_t:
                return True
            d = -1.0 if ev.direction in (Gdk.ScrollDirection.UP, Gdk.ScrollDirection.LEFT) else (
                1.0 if ev.direction in (Gdk.ScrollDirection.DOWN, Gdk.ScrollDirection.RIGHT) else 0.0)
        if not d:
            return False
        fac = 1.18 ** max(-3.0, min(3.0, float(d)))
        ct, sh = bool(ev.state & Gdk.ModifierType.CONTROL_MASK), bool(ev.state & Gdk.ModifierType.SHIFT_MASK)
        if zone == "x":
            do_x, do_y = True, False
        elif zone == "y":
            do_x, do_y = False, True
        else:
            do_x, do_y = not (sh and not ct), not (ct and not sh)
        x0, y0, pw, ph = self._rect()
        tc, vc = self.px2tv(max(x0, min(x0 + pw, ev.x)), max(y0, min(y0 + ph, ev.y)))
        for do, a0, a1, c, mn, mx in ((do_x, "xmin", "xmax", tc, 1e-16, 1e9), (do_y, "ymin", "ymax", vc, 1e-9, 1e6)):
            if do:
                lo, hi = getattr(self, a0), getattr(self, a1)
                sp = max(hi - lo, 1e-24)
                ns = max(mn, min(mx, sp * fac))
                f = (c - lo) / sp
                setattr(self, a0, c - f * ns)
                setattr(self, a1, c + (1.0 - f) * ns)
        xmj, _, ymj, _ = self._steps()
        if not self.app.val_errs:
            if do_x and not do_y:
                self.app.status(f"X scale: {fmt_eng(xmj, 's')}/div  (span {fmt_eng(self.xmax - self.xmin, 's')})")
            elif do_y and not do_x:
                self.app.status(f"Y scale: {fmt_eng(ymj, 'V')}/div  (span {fmt_eng(self.ymax - self.ymin, 'V')})")
            else:
                self.app.status(f"Scale: X {fmt_eng(xmj, 's')}/div \u00b7 Y {fmt_eng(ymj, 'V')}/div")
        self.queue_draw()
        return True

    def _leave(self, _w, _ev):
        if not self.drag:
            self.mpx = self.hov = self.hmid = self.axis_hov = None
            self._cur(None)
            self.queue_draw()
        return False

    def _key(self, _w, ev):
        kv = ev.keyval
        if ev.type == Gdk.EventType.KEY_RELEASE:
            if kv == Gdk.KEY_space:
                self.space = False
                if not self.drag:
                    self._cur("crosshair")
                return True
            return False
        sh, ct = bool(ev.state & Gdk.ModifierType.SHIFT_MASK), bool(ev.state & Gdk.ModifierType.CONTROL_MASK)
        if kv == Gdk.KEY_space:
            self.space = True
            if not self.drag:
                self._cur("grab")
            return True
        if kv in (Gdk.KEY_f, Gdk.KEY_F) and not ct:
            self.auto_fit()
            self.app.status("Viewport fitted")
            return True
        if kv in (Gdk.KEY_Delete, Gdk.KEY_BackSpace) and not ct and self.app.sel is not None:
            self.app.del_pt(self.app.sel)
            return True
        nd = {Gdk.KEY_Left: (-1, 0), Gdk.KEY_Right: (1, 0), Gdk.KEY_Up: (0, 1), Gdk.KEY_Down: (0, -1)}.get(kv)
        if nd and self.app.sel is not None and not self.app.blank:
            xmj, xmn, ymj, ymn = self._steps()
            self.app.nudge_pt(nd[0] * (xmj if sh else xmn), nd[1] * (ymj if sh else ymn))
            return True
        return False

    def _lay(self, cr, txt, font, ctr=False):
        lay = PangoCairo.create_layout(cr)
        lay.set_font_description(Pango.FontDescription.from_string(font))
        if ctr:
            lay.set_alignment(Pango.Alignment.CENTER)
        lay.set_text(txt, -1)
        return (lay, *lay.get_pixel_size())

    def _txt(self, cr, txt, x, y, font, col, ax=0.0, ay=0.0):
        lay, tw, th = self._lay(cr, txt, font)
        cr.save()
        cr.new_path()
        cr.set_source_rgba(*col)
        cr.move_to(round(x - tw * ax), round(y - th * ay))
        PangoCairo.show_layout(cr, lay)
        cr.new_path()
        cr.restore()
        return tw, th

    def _pill(self, cr, txt, x, y, font, bg, bdr, fg=None, px=4.0, py=2.0, r=2.5, ctr=False):
        if fg is None:
            fg = self.app.pal["c_pil_fg"]
        lay, tw, th = self._lay(cr, txt, font, ctr)
        w, h = tw + px * 2, th + py * 2
        rr = min(r, w * 0.5, h * 0.5)
        cr.save()
        cr.new_path()
        cr.new_sub_path()
        for cx, cy, a0, a1 in ((x + w - rr, y + rr, -1.5708, 0), (x + w - rr, y + h - rr, 0, 1.5708), (x + rr, y + h - rr, 1.5708, 3.1416), (x + rr, y + rr, 3.1416, 4.7124)):
            cr.arc(cx, cy, rr, a0, a1)
        cr.close_path()
        cr.set_source_rgba(*bg)
        cr.fill_preserve()
        cr.set_line_width(1.0)
        cr.set_source_rgba(*bdr)
        cr.stroke()
        cr.new_path()
        cr.set_source_rgba(*fg)
        cr.move_to(round(x + px), round(y + py))
        PangoCairo.show_layout(cr, lay)
        cr.new_path()
        cr.restore()

    def _dot(self, cr, x, y, r, fill, st=None, lw=1.6):
        cr.new_sub_path()
        cr.arc(x, y, r, 0, math.tau)
        cr.set_source_rgba(*fill)
        if st:
            cr.fill_preserve()
            cr.set_line_width(lw)
            cr.set_source_rgba(*st)
            cr.stroke()
        else:
            cr.fill()

    def _lines(self, cr, segs, rgba, lw=1.0, dash=None):
        if not segs:
            return
        cr.save()
        cr.new_path()
        if dash:
            cr.set_dash(dash, 0)
        cr.set_line_width(lw)
        cr.set_source_rgba(*rgba)
        for x1, y1, x2, y2 in segs:
            cr.move_to(x1, y1)
            cr.line_to(x2, y2)
        cr.stroke()
        cr.restore()

    _HS_LUT = {n: tuple((s / n, 0.5 * (1.0 - math.cos(math.pi * s / n))) for s in range(1, n + 1)) for n in (2, 3, 4, 6, 12, 24)}

    def _trace(self, cr, pts, hs=False):
        x0, y0, pw, ph = self._rect()
        sx = pw / max(self.xmax - self.xmin, 1e-24)
        sy = ph / max(self.ymax - self.ymin, 1e-24)
        xmin, ymin = self.xmin, self.ymin
        y_bot, x_lo, x_hi = y0 + ph, x0 - 4.0, x0 + pw + 4.0
        px0 = x0 + (pts[0][0] - xmin) * sx
        py0 = y_bot - (pts[0][1] - ymin) * sy
        cr.move_to(px0, py0)
        n = len(pts)
        base_n = 24 if n <= 40 else (12 if n <= 150 else (6 if n <= 500 else 4))
        base_lut = self._HS_LUT[base_n]
        luts = self._HS_LUT
        for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
            xa = x0 + (t0 - xmin) * sx
            xb = x0 + (t1 - xmin) * sx
            ya = y_bot - (v0 - ymin) * sy
            yb = y_bot - (v1 - ymin) * sy
            if hs and (t1 - t0) > 1e-24 and abs(v1 - v0) > 1e-18 and xb >= x_lo and xa <= x_hi:
                dx_px = abs(xb - xa)
                if dx_px < 1.8:
                    cr.line_to(xb, yb)
                else:
                    if dx_px < 3.5 and base_n > 2:
                        lut = luts[2]
                    elif dx_px < 6.5 and base_n > 4:
                        lut = luts[4]
                    elif dx_px < 12.0 and base_n > 6:
                        lut = luts[6]
                    else:
                        lut = base_lut
                    dx, dy = xb - xa, yb - ya
                    for u, w in lut:
                        cr.line_to(xa + u * dx, ya + w * dy)
            else:
                cr.line_to(xb, yb)

    def _pwl(self, cr, pts, rgba, lw, hs, dash=None):
        cr.save()
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_join(cairo.LINE_JOIN_BEVEL if len(pts) > 80 else cairo.LINE_JOIN_ROUND)
        if dash:
            cr.set_dash(dash, 0)
        self._trace(cr, pts, hs)
        cr.set_line_width(lw)
        cr.set_source_rgba(*rgba)
        cr.stroke()
        cr.restore()

    def _draw_verts(self, cr, cs, x0, y0, pw, ph):
        p = self.app.pal
        bg, fg, cg, cy, cc, cr_c = p["c_bg"], p["c_fg"], p["c_cg"], p["c_cy"], p["c_cc"], p["c_cr"]
        badges, occ, bad_rows = [], [], self.app.bad_rows
        n_cs = len(cs)
        dense, ultra_dense = n_cs >= 20, n_cs > 80
        sx = pw / max(self.xmax - self.xmin, 1e-24)
        sy = ph / max(self.ymax - self.ymin, 1e-24)
        xmin, ymin, y_bot = self.xmin, self.ymin, y0 + ph
        top = [j for j in (self.hov, self.app.sel) if j is not None and 0 <= j < n_cs]
        top_set = set(top)
        if ultra_dense:
            # Omit unselected non-special circular vertex markers at >80 pts for crisp 60fps curves
            special = [i for i in range(n_cs) if i not in top_set and (i in bad_rows or cs[i][2] or cs[i][3])]
            order = special + list(dict.fromkeys(top))
        else:
            order = [i for i in range(n_cs) if i not in top_set] + list(dict.fromkeys(top))
        for i in order:
            t, v, ts, vs = cs[i]
            px, py = x0 + (t - xmin) * sx, y_bot - (v - ymin) * sy
            sel, hov, sym, bad = i == self.app.sel, i == self.hov, ts or vs, i in bad_rows
            occ.append((px - 10, py - 10, px + 10, py + 10))
            cr.save()
            cr.new_path()
            if bad:
                self._dot(cr, px, py, 9.5, (*cr_c, 0.22), (*cr_c, 0.9), 1.4)
            if sym:
                r = 7.2 if sel else (6.5 if hov else 5.8)
                for k, (dx, dy) in enumerate(((0, -r), (r, 0), (0, r), (-r, 0))):
                    (cr.move_to if k == 0 else cr.line_to)(px + dx, py + dy)
                cr.close_path()
                cr.set_source_rgba(*(cy if sel else cc), 0.95)
                cr.fill_preserve()
                cr.set_line_width(1.5)
                cr.set_source_rgba(*p["c_v_stroke"])
                cr.stroke()
                pt = self.app.points[i]
                ep = ([f"t={pt['t']}"] if ts else []) + ([f"V={pt['v']}"] if vs else [])
                badges.append((i, px, py, r, f"#{i + 1}: {', '.join(ep)}"))
            else:
                if sel:
                    self._dot(cr, px, py, 9.0 if dense else 10.0, (*cy, 0.22))
                    self._dot(cr, px, py, 5.0 if dense else 5.8, (*cy, 1), (*bg, 1), 1.6 if dense else 1.7)
                elif hov:
                    self._dot(cr, px, py, 8.0 if dense else 8.8, (*cc, 0.25))
                    self._dot(cr, px, py, 4.6 if dense else 5.2, (*cc, 1), p["c_v_stroke"], 1.3 if dense else 1.4)
                else:
                    self._dot(cr, px, py, 3.1 if dense else 4.4, (*bg, 1), (*(cr_c if bad else cg), 1), 1.5 if dense else 1.9)
                    self._dot(cr, px, py, 1.3 if dense else 1.9, p["c_dot_bad"] if bad else p["c_dot_in"])
                if n_cs <= 18 or sel or hov or bad:
                    below = (py <= y0 + 22) or (dense and v < -1e-18 and py < y0 + ph - 20)
                    self._txt(cr, str(i + 1), px, py + 12.0 if below else py - 11.5, FM + "7.5", (*cr_c, 1) if bad else (p["c_cy_txt"] if sel else (*fg, 0.78)), 0.5, 0.5)
            cr.restore()

        for oi, (i, px, py, r, badge) in enumerate(badges):
            _, bw, bh = self._lay(cr, badge, FM + "7.6")
            pbw, pbh, d0 = bw + 8, bh + 4, (-1 if oi % 2 == 0 else 1)
            cands = [(max(x0 + 4, min(x0 + pw - pbw - 4, px - pbw * 0.5 + dx)),
                      max(y0 + 4, min(y0 + ph - pbh - 4, (py - r - 9 - pbh - tier * (pbh + 7)) if sgn < 0 else (py + r + 9 + tier * (pbh + 7)))))
                     for tier in range(4) for sgn in (d0, -d0) for dx in (0.0, pbw * 0.45 + 10, -(pbw * 0.45 + 10))]
            rx, ry = next(((cx, cy_) for cx, cy_ in cands if not any(not (cx + pbw + 3.5 <= o[0] or o[2] + 3.5 <= cx or cy_ + pbh + 3.5 <= o[1] or o[3] + 3.5 <= cy_) for o in occ)), cands[0])
            occ.append((rx, ry, rx + pbw, ry + pbh))
            ax = max(rx + 4, min(rx + pbw - 4, px))
            sy, ay = (py - r - 1, ry + pbh) if ry + pbh <= py - r else ((py + r + 1, ry) if ry >= py + r else (py, ry + pbh * 0.5))
            self._lines(cr, [(round(px) + 0.5, round(sy) + 0.5, round(ax) + 0.5, round(ay) + 0.5)], (*cc, 0.78))
            self._pill(cr, badge, rx, ry, FM + "7.6", p["c_pil_bg"], (*(cy if i == self.app.sel else cc), 0.92), p["c_pil_fg"])

    def _draw(self, _w, cr):
        p = self.app.pal
        fg, cg, cy, cc, co, cr_c = p["c_fg"], p["c_cg"], p["c_cy"], p["c_cc"], p["c_co"], p["c_cr"]
        a = self.get_allocation()
        x0, y0, pw, ph = self._rect()
        for col, r in ((p["c_out"], (0, 0, a.width, a.height)), (p["c_bg"], (x0, y0, pw, ph))):
            cr.set_source_rgb(*col)
            cr.rectangle(*r)
            cr.fill()
        if self.axis_hov == "x":
            cr.set_source_rgba(*p["c_ax_hov"])
            cr.rectangle(x0, y0 + ph, pw, max(0, a.height - (y0 + ph)))
            cr.fill()
        elif self.axis_hov == "y":
            cr.set_source_rgba(*p["c_ax_hov"])
            cr.rectangle(0, y0, x0, ph)
            cr.fill()

        xmj, xmn, ymj, ymn = self._steps()
        tks = lambda lo, hi, st, cap: [math.floor(lo / st) * st + k * st for k in range(min(cap, int((hi - math.floor(lo / st) * st) / st) + 2))]
        cr.save()
        cr.rectangle(x0, y0, pw, ph)
        cr.clip()

        self._lines(cr, [(round(self.tv2px(t, 0)[0]) + 0.5, y0, round(self.tv2px(t, 0)[0]) + 0.5, y0 + ph) for t in tks(self.xmin, self.xmax, xmn, 360)]
                    + [(x0, round(self.tv2px(0, v)[1]) + 0.5, x0 + pw, round(self.tv2px(0, v)[1]) + 0.5) for v in tks(self.ymin, self.ymax, ymn, 360)], p["c_grd_min"])
        mxs = [(t, x) for t in tks(self.xmin, self.xmax, xmj, 100) for x in (self.tv2px(t, 0)[0],) if x0 - 1 <= x <= x0 + pw + 1]
        mys = [(v, y) for v in tks(self.ymin, self.ymax, ymj, 100) for y in (self.tv2px(0, v)[1],) if y0 - 1 <= y <= y0 + ph + 1]
        self._lines(cr, [(round(x) + 0.5, y0, round(x) + 0.5, y0 + ph) for _, x in mxs] + [(x0, round(y) + 0.5, x0 + pw, round(y) + 0.5) for _, y in mys], p["c_grd_maj"])
        zx, zy = self.tv2px(0, 0)
        self._lines(cr, ([(round(zx) + 0.5, y0, round(zx) + 0.5, y0 + ph)] if self.xmin <= 0 <= self.xmax else []) + ([(x0, round(zy) + 0.5, x0 + pw, round(zy) + 0.5)] if self.ymin <= 0 <= self.ymax else []), p["c_grd_zero"], 1.2)

        cs, blank = self._coords(), self.app.blank
        hs = self.app.mods.get("edgetype", "").strip().lower() == "halfsine"
        btv = [(t, v) for t, v, _, _ in cs]
        eff = None if blank else self._eff(btv)
        per_src = eff if eff else btv
        per_eff, tw_eff, per_short = (None, 0.0, False) if (blank or not per_src) else compute_period_spec(per_src, self.app.mods)
        has_per = bool(per_eff and not per_short and not blank and per_src)

        def holds(pts, dash, lw, col, right_ok=True):
            fx, fy = self.tv2px(*pts[0])
            lx, ly = self.tv2px(*pts[-1])
            self._lines(cr, ([(x0, fy, fx, fy)] if fx > x0 else []) + ([(lx, ly, x0 + pw, ly)] if (right_ok and lx < x0 + pw) else []), col, lw, dash)

        if has_per and per_src:
            t0 = per_src[0][0]
            ks = max(1, int(math.floor((self.xmin - t0) / per_eff)))
            for k in range(ks, max(ks, min(ks + 18, int(math.ceil((self.xmax - t0) / per_eff)) + 1))):
                hold_seg, wrap_seg, body_pts = period_repeat_segs(per_src, per_eff, tw_eff, hs, k)
                if hold_seg:
                    self._pwl(cr, hold_seg, (*cc, 0.52), 1.4, False, [4, 4])
                # Spectre wrap-around over twidth is ALWAYS linear (never halfsine)
                self._pwl(cr, wrap_seg, (*cc, 0.85), 1.6, False, [3, 2.5])
                if len(body_pts) >= 2:
                    self._pwl(cr, body_pts, (*cc, 0.62), 1.5, hs, [5, 4])
                if k == 1 and tw_eff > 1e-24 and abs(wrap_seg[0][1] - wrap_seg[1][1]) > 1e-18:
                    wx0, wy0 = self.tv2px(*wrap_seg[0])
                    if x0 <= wx0 <= x0 + pw:
                        self._dot(cr, wx0, wy0, 2.5, (*cc, 0.92))
                bx = self.tv2px(t0 + k * per_eff, 0)[0]
                if x0 <= bx <= x0 + pw:
                    self._lines(cr, [(round(bx) + 0.5, y0, round(bx) + 0.5, y0 + ph)], (*cc, 0.42), 1, [2, 4])
                    self._txt(cr, "T" if k == 1 else f"{k}T", bx + 4, y0 + 10, FM + "7.5", (*cc, 0.88), 0, 0.5)

        if cs and not blank:
            if len(btv) >= 2:
                zyc = max(y0, min(y0 + ph, zy))
                cr.save()
                self._trace(cr, btv, hs)
                cr.line_to(self.tv2px(*btv[-1])[0], zyc)
                cr.line_to(self.tv2px(*btv[0])[0], zyc)
                cr.close_path()
                pat = cairo.LinearGradient(0, y0, 0, y0 + ph)
                vs_b = [v for _, v in btv]
                if min(vs_b) < -1e-18 and max(vs_b) > 1e-18 and y0 < zyc < y0 + ph:
                    pat.add_color_stop_rgba(0, *cg, p["c_fill_a"][0])
                    pat.add_color_stop_rgba((zyc - y0) / ph, *cg, p["c_fill_a"][1])
                    pat.add_color_stop_rgba(1, *cg, p["c_fill_a"][0])
                else:
                    pat.add_color_stop_rgba(0, *cg, p["c_fill_a"][0])
                    pat.add_color_stop_rgba(1, *cg, p["c_fill_a"][1])
                cr.set_source(pat)
                cr.fill()
                cr.restore()
            holds(btv, [4, 4], 1.4, (*cg, 0.50), right_ok=(not has_per or bool(eff)))
            if len(btv) >= 2:
                bad_s = {(k, k + 1) for a_i, b_i in self.app.bad_segs for k in range(a_i, b_i)}
                if not bad_s:
                    cr.save()
                    cr.set_line_cap(cairo.LINE_CAP_ROUND)
                    cr.set_line_join(cairo.LINE_JOIN_BEVEL if len(btv) > 80 else cairo.LINE_JOIN_ROUND)
                    self._trace(cr, btv, hs)
                    if len(btv) <= 80:
                        cr.set_line_width(5.2)
                        cr.set_source_rgba(*cg, p["c_glow_a"])
                        cr.stroke_preserve()
                        cr.set_line_width(2.2)
                    else:
                        cr.set_line_width(1.6 if len(btv) > 200 else 1.9)
                    cr.set_source_rgba(*cg, 1.0)
                    cr.stroke()
                    cr.restore()
                else:
                    for seg_i in range(len(btv) - 1):
                        pair = [btv[seg_i], btv[seg_i + 1]]
                        if (seg_i, seg_i + 1) in bad_s:
                            self._pwl(cr, pair, (*cr_c, 0.24), 5.4, False)
                            self._pwl(cr, pair, (*cr_c, 1.0), 2.6, False, [6, 4])
                        else:
                            if len(btv) <= 80:
                                self._pwl(cr, pair, (*cg, p["c_glow_a"]), 5.2, hs)
                            self._pwl(cr, pair, (*cg, 1.0), 2.2 if len(btv) <= 80 else 1.8, hs)

        if eff:
            holds(eff, [3, 4], 1.2, (*co, 0.42), right_ok=(not has_per))
            self._pwl(cr, eff, (*co, 0.94), 2.0, hs, [7, 4])
            if len(eff) <= 80:
                for te, ve in eff:
                    self._dot(cr, *self.tv2px(te, ve), 2.6, (*co, 0.94))

        if self.hmid and not self.drag:
            mx, my = self.tv2px(*self.hmid)
            self._dot(cr, mx, my, 7.5, p["c_pil_bg"], (*cc, 1), 1.3)
            self._lines(cr, [(mx - 3.8, my, mx + 3.8, my), (mx, my - 3.8, mx, my + 3.8)], p["c_plus_fg"], 1.5)

        if cs and not blank:
            self._draw_verts(cr, cs, x0, y0, pw, ph)

        d = self.drag
        dpt = d["i"] if (d and d["m"] == "pt" and d["i"] < len(cs)) else None
        if dpt is not None and d.get("lim"):
            lx = round(self.tv2px(d["lim"][0], 0)[0]) + 0.5
            self._lines(cr, [(lx, y0, lx, y0 + ph)], (*cr_c, 0.85), 1.4, [4, 3])

        in_plot = bool(self.mpx and self.axis_hov is None and self._in(*self.mpx, 0))
        if in_plot:
            mpx, mpy = self.tv2px(cs[dpt][0], cs[dpt][1]) if dpt is not None else self.mpx
            self._lines(cr, [(round(mpx) + 0.5, y0, round(mpx) + 0.5, y0 + ph), (x0, round(mpy) + 0.5, x0 + pw, round(mpy) + 0.5)], p["c_xhair"], 1, [3, 3])

        if blank:
            if self.app.is_vpwlf():
                if self.app.file_as_var:
                    msg = "File Name Is a Design Variable (file_as_var = ON)\nChoose a Preset to preview, or click Browse... to pick a .pwl file"
                elif self.app.vcsv_detected:
                    msg = "ViVA .vcsv File Detected (Read-Only Here)\nEdit its signal name in Raw CDF..., or click Browse... for a .pwl file"
                else:
                    msg = "New .pwl File (not saved yet)\nClick to place points, choose a Preset, or click Browse... for an existing file"
            else:
                msg = "Empty Waveform (no points yet)\nClick anywhere to place points, or choose a Preset above"
            _, mw, mh = self._lay(cr, msg, FS + "8.5", True)
            self._pill(cr, msg, x0 + (pw - mw - 28) * 0.5, y0 + (ph - mh - 18) * 0.5, FS + "8.5", p["c_pil_bg"], (*cc, 0.85), p["c_pil_fg"], 14, 9, 5, True)

        if dpt is not None:
            pt, (ct, cv, _, _) = self.app.points[dpt], cs[dpt]
            dt, dv = ct - d["tv"][0], cv - d["tv"][1]
            fl = ([d["lk"]] if d["lk"] else []) + (["Free"] if d["alt"] else [])
            fl_s = "\u00b7".join(fl)
            lim = f"\n{d['lim'][1]}" if d.get("lim") else ""
            if self.app.is_rel_time():
                dts = pt["t"] if pt["tNum"] is None else fmt_eng(pt["tNum"], "s")
                t_hud = f"{fmt_eng(ct, 's')} (step={dts})"
            else:
                t_hud = pt["t"] if pt["tNum"] is None else fmt_eng(ct, "s")
            hud = f"Pt #{dpt + 1}  t={t_hud}  V={pt['v'] if pt['vNum'] is None else fmt_eng(cv, 'V')}" + (f" [{fl_s}]" if fl_s else "") + f"\n\u0394t={fmt_eng(dt, 's')}  \u0394V={fmt_eng(dv, 'V')}{lim}"
            self._pill(cr, hud, x0 + 8, y0 + 8, FM + "8", p["c_hud_lim_bg"] if lim else p["c_hud_bg"], (*(cr_c if lim else cy), 0.90), p["c_hud_lim_fg"] if lim else p["c_hud_fg"], 8, 5, 3.5)

        # Subtle top-right inside-plot notice pills (Relative Time, Period < length, variable modifiers, Cosine Filter)
        if not blank:
            notices = []
            if self.app.is_rel_time():
                notices.append(("Relative Time", p["c_pil_bg"], (*cc, 0.92), p["c_pil_fg"]))
            if per_short:
                notices.append(("Period < length", p["c_hud_bg"], (*co, 0.92), p["c_hud_fg"]))
            if self.app.sym_mods:
                sm = ",".join(self.app.sym_mods[:3]) + ("\u2026" if len(self.app.sym_mods) > 3 else "")
                notices.append((f"Variables: {sm}", p["c_pil_bg"], (*cc, 0.92), p["c_pil_fg"]))
            if self.app.mods.get("pwlfilter", "").strip() == "nrc":
                notices.append(("Cosine Filter", p["c_pil_bg"], (*cc, 0.92), p["c_pil_fg"]))
            rx_cur = x0 + pw - 6
            for ntxt, nbg, nbdr, nfg in reversed(notices):
                _, nw, _ = self._lay(cr, ntxt, FM + "7.4")
                pw_n = nw + 10
                if rx_cur - pw_n < x0 + 8:
                    break
                rx_cur -= pw_n
                self._pill(cr, ntxt, rx_cur, y0 + 6, FM + "7.4", nbg, nbdr, nfg, 5.0, 2.0, 3.0)
                rx_cur -= 5
        cr.restore()

        cr.set_line_width(1.2)
        cr.set_source_rgba(*p["c_frame"])
        cr.rectangle(round(x0) + 0.5, round(y0) + 0.5, round(pw), round(ph))
        cr.stroke()
        if self.axis_hov == "x":
            self._lines(cr, [(round(x0) + 0.5, round(y0 + ph) + 0.5, round(x0 + pw) + 0.5, round(y0 + ph) + 0.5)], p["c_ax_line"], 2.0)
        elif self.axis_hov == "y":
            self._lines(cr, [(round(x0) + 0.5, round(y0) + 0.5, round(x0) + 0.5, round(y0 + ph) + 0.5)], p["c_ax_line"], 2.0)
        self._lines(cr, [(round(x) + 0.5, y0 + ph, round(x) + 0.5, y0 + ph + 4.5) for _, x in mxs] + [(x0 - 4.5, round(y) + 0.5, x0, round(y) + 0.5) for _, y in mys], (*fg, 0.78))

        lxr, lyb = -1e9, -1e9
        for tv, px in mxs:
            lb = fmt_eng(tv, "s", step=xmj)
            ew = len(lb) * 6.5 + 10
            if px - ew * 0.5 > lxr and px < x0 + pw - 22:
                self._txt(cr, lb, px, y0 + ph + 13, FM + "7.8", (*fg, 0.94), 0.5, 0.5)
                lxr = px + ew * 0.5
        for vv, py in sorted(mys, key=lambda pair: pair[1]):
            if py - 7.5 > lyb:
                self._txt(cr, fmt_eng(vv, "V", step=ymj), x0 - 7, py, FM + "7.8", (*fg, 0.94), 1, 0.5)
                lyb = py + 7.5

        vw, _ = self._txt(cr, "V", x0 + 2, y0 - 12, FS + "Bold 9", p["c_ax_txt"] if self.axis_hov == "y" else (*fg, 0.96), 0, 0.5)
        self._txt(cr, "t", x0 + pw - 2, y0 + ph + 24, FS + "Bold 9", p["c_ax_txt"] if self.axis_hov == "x" else (*fg, 0.96), 1, 0.5)

        leg_x = x0 + pw
        per_lb = f"Period ({fmt_eng(per_eff, 's')})" if has_per else ""
        leg = [] if blank else [(cg, "PWL (halfsine)" if hs else "PWL", False)] + ([(co, "Effective (Spectre)", True)] if eff else []) + ([(cc, per_lb, True)] if has_per else [])
        if len(leg) > 1 or hs:
            meas = [(c, lb, ds, self._lay(cr, lb, FS + "7.8")[1]) for c, lb, ds in leg]
            tot = sum(16 + tw for _, _, _, tw in meas) + 12 * (len(meas) - 1)
            if tot > max(80.0, pw - vw - 20):
                meas = [(c, lb.replace(" (Spectre)", ""), ds, self._lay(cr, lb.replace(" (Spectre)", ""), FS + "7.8")[1]) for c, lb, ds in leg]
                tot = sum(16 + tw for _, _, _, tw in meas) + 12 * (len(meas) - 1)
            cx, ly = max(x0 + vw + 14, x0 + pw - tot), y0 - 12
            leg_x = cx
            for c, lb, ds, tw in meas:
                self._lines(cr, [(cx, ly, cx + 12, ly)], (*c, 1), 2, [4, 2.5] if ds else None)
                self._txt(cr, lb, cx + 16, ly, FS + "7.8", (*fg, 0.95), 0, 0.5)
                cx += 28 + tw

        if self.axis_hov == "x":
            xh = f"\u2194 Ctrl+Wheel: X scale ({fmt_eng(xmj, 's')}/div)" if pw >= 310 else f"\u2194 X: {fmt_eng(xmj, 's')}/div"
            self._txt(cr, xh, x0 + (pw - 18) * 0.5, y0 + ph + 26.5, FM + "7.4", p["c_ax_txt"], 0.5, 0.5)
        elif self.axis_hov == "y":
            avail = leg_x - (x0 + vw + 16)
            for yh in (f"\u2195 Ctrl+Wheel: Y scale ({fmt_eng(ymj, 'V')}/div)", f"\u2195 Y: {fmt_eng(ymj, 'V')}/div", "\u2195 Y"):
                if self._lay(cr, yh, FM + "7.4")[1] <= avail:
                    self._txt(cr, yh, x0 + vw + 10, y0 - 12, FM + "7.4", p["c_ax_txt"], 0, 0.5)
                    break

        if in_plot:
            mpx, mpy = self.mpx
            tc, vc = (cs[dpt][0], cs[dpt][1]) if dpt is not None else self._snap(*self.px2tv(mpx, mpy))
            if dpt is not None:
                mpx, mpy = self.tv2px(tc, vc)
            xt, yt = fmt_eng(tc, "s"), fmt_eng(vc, "V")
            _, xw, _ = self._lay(cr, xt, FM + "7.6")
            _, yw, yh = self._lay(cr, yt, FM + "7.6")
            self._pill(cr, xt, max(x0, min(x0 + pw - xw - 8, mpx - xw * 0.5 - 4)), y0 + ph + 3, FM + "7.6", p["c_axpil_bg"], (*cc, 0.95), p["c_axpil_fg"])
            self._pill(cr, yt, max(2.0, x0 - yw - 10), max(y0, min(y0 + ph - yh - 4, mpy - yh * 0.5 - 2)), FM + "7.6", p["c_axpil_bg"], (*cc, 0.95), p["c_axpil_fg"])
        return False


class VPWLEditorWindow(Gtk.Window):
    DEF_W, DEF_H, DRW_W = 760, 520, 290
    HINT = "Click: add \u00b7 Drag (Ctrl pushes pts) \u00b7 Axis Wheel: zoom \u00b7 R-click: del"

    def __init__(self, demo=False, scenario="standard", expanded=False, theme="dark", preset=None, kind="vpwl", file_path=None):
        super().__init__(title="VPWL Visual Editor")
        self.demo = demo
        self.kind = "vpwlf" if str(kind or "vpwl").strip().lower() == "vpwlf" else "vpwl"
        self.max_p, self.points = (VPWLF_CAP if self.kind == "vpwlf" else 50), []
        self.file_name, self.file_as_var, self.cwd, self.default_file = "", False, "", ""
        self.vcsv_detected, self.file_parse_err = False, ""
        self.orig_file_path, self.orig_file_existed, self.orig_file_bytes = "", False, None
        self._file_snapshots, self._written_paths = {}, []
        self._store_dirty, self._inst_meta = False, {"lib": "OTA", "cell": "testuse", "name": "V0"}
        self.mods, self.blank, self.sel, self._init_s = {k: "" for k in MODS}, False, None, None
        self.undo_s, self.redo_s, self.snap, self.uidx, self.drw_open, self._busy = [], [], True, 1, False, False
        self.active_preset, self.preset_vals, self.pbar_open, self._pbar_key, self._p_widgets = None, {}, False, None, {}
        self.bad_segs, self.bad_rows, self.bad_t_rows, self.bad_v_rows, self.val_errs, self.has_neg = [], set(), set(), set(), [], False
        self.bad_mods, self.sym_mods, self._status_lvl = set(), [], "info"
        self._closed, self._buf, self._dec, self._fd, self._watch = False, "", codecs.getincrementaldecoder("utf-8")("replace"), None, None
        self._shown, self._pending_pos, self._pos_checks, self._show_timer = False, None, 0, None
        self.theme, self.pal, self._css_prov, self._css_added = None, THEMES["dark"], Gtk.CssProvider(), False
        self.apply_theme(theme)
        self.help = DwellHelp(self, 500)

        self.set_default_size(self.DEF_W, self.DEF_H)
        self.set_size_request(640, 420)
        self.set_gravity(Gdk.Gravity.NORTH_WEST)
        self.set_position(Gtk.WindowPosition.CENTER)
        self._build_ui()
        self.connect("realize", _no_sync)
        self.connect("map-event", self._on_map)
        self.connect("delete-event", lambda _w, _e: (None if self.demo else self._emit_closed(), self._shutdown(), False)[2])
        self.connect("key-press-event", self._on_win_key)

        emp = {k: "" for k in MODS}
        inst = {"lib": "OTA", "cell": "testuse", "name": "V1" if (self.kind == "vpwlf" or scenario == "xo60") else "V0"}
        demos = {
            "blank": ([mk_pt("", "0"), mk_pt("", "0")], emp, "Demo: blank default vpwl", None),
            "overlays": ([mk_pt(*p) for p in (("0", "0"), ("10n", "0"), ("14n", "1.8"), ("40n", "1.8"), ("48n", "vdd"), ("t_rise", "vdd"), ("72n", "0"), ("90n", "0"))],
                         {**emp, "td": "8n", "vo": "0.15", "scale": "0.85", "pwlperiod": "90n", "twidth": "5n", "edgetype": "halfsine"}, "Demo: halfsine, periodic, effective & symbolic", 4),
            "broken": ([mk_pt(*p) for p in (("-28n", "-240m"), ("8n", "-210m"), ("100n", "-100m"), ("76n", "40m"))],
                       emp, "Demo: out-of-order time error detection", 2),
            "reltime": ([mk_pt(*p) for p in (("0", "0"), ("10n", "0"), ("2n", "1.8"), ("20n", "1.8"), ("3n", "0.9"), ("15n", "0.9"), ("2n", "1.4"))],
                        {**emp, "abstime": "0", "pwlperiod": "60n", "twidth": "6n"}, "Demo: abstime=0 (Relative \u0394t) + pwlperiod/twidth linear wrap", 2),
            "nrc": ([mk_pt(*p) for p in (("0", "0"), ("5n", "0.8"), ("10n", "1.2"), ("15n", "-0.4"), ("20n", "-0.9"), ("25n", "0.6"), ("30n", "0"))],
                    {**emp, "rms": "0.8", "fundname": "rf_lo", "pwlfilter": "nrc", "rolloff": "0.25", "pwlbandwidth": "100M"}, "Demo: NRC cosine filter + RMS rescaling + fundname", 2),
            "standard": ([mk_pt(*p) for p in (("0", "0"), ("12n", "0"), ("15n", "1.8"), ("42n", "1.8"), ("46n", "0.9"), ("70n", "0.9"), ("74n", "0"), ("100n", "0"))],
                         emp, self.HINT, 2),
        }
        if demo:
            dkind = "vpwlf" if (self.kind == "vpwlf" or scenario == "xo60") else "vpwl"
            dmax = 0 if dkind == "vpwlf" else 50
            df_def = file_path or os.path.join(os.getcwd(), "testuse_V1.pwl")
            if scenario == "xo60":
                self._load_state(inst, [mk_pt("0", "0"), mk_pt("10n", "0")], emp, dmax, self.HINT,
                                 kind=dkind, file_name=df_def, cwd=os.getcwd(), default_file=df_def)
                self._apply_preset("xo", {**preset_defaults("xo"), "cycles": "60"}, open_bar=True, push_hist=False)
                self._init_s = self.capture()
            elif (preset or ("xo" if scenario == "xo" else None)) in PRESET_BY_KEY:
                pkey = preset or "xo"
                self._load_state(inst, [mk_pt("0", "0"), mk_pt("10n", "0")], emp, dmax, self.HINT,
                                 kind=dkind, file_name=df_def if dkind == "vpwlf" else "", cwd=os.getcwd(), default_file=df_def)
                self._apply_preset(pkey, preset_defaults(pkey), open_bar=True, push_hist=False)
                self._init_s = self.capture()
            elif dkind == "vpwlf" and file_path and os.path.isfile(resolve_pwl_path(file_path, os.getcwd())):
                self._load_state(inst, [], emp, 0, None, kind="vpwlf", file_name=file_path, cwd=os.getcwd(), default_file=df_def)
            else:
                pts, md, msg, si = demos.get(scenario, demos["standard"])
                self._load_state(inst, pts, md, dmax, msg,
                                 kind=dkind, file_name=df_def if dkind == "vpwlf" else "", cwd=os.getcwd(), default_file=df_def)
                if si is not None:
                    self.sel_pt(si)
        else:
            self._load_state(inst, [mk_pt("", "0"), mk_pt("", "0")], emp, 50, "Connected to Virtuoso...")
        if demo:
            self._ensure_shown()
            if expanded:
                self.drw_btn.set_active(True)
        else:
            if expanded:
                self.drw_btn.set_active(True)
            self._setup_ipc()
            self._emit('("ready")')
            self._show_timer = GLib.timeout_add(600, self._ensure_shown)

    def _get_outer_pos(self):
        gw = self.get_window()
        if gw is not None:
            try:
                fe = gw.get_frame_extents()
                if fe is not None and fe.width > 0 and fe.height > 0:
                    return int(fe.x), int(fe.y)
            except Exception:
                pass
        try:
            x, y = self.get_position()
            return int(x), int(y)
        except Exception:
            return None

    def _monitor_workarea(self, x, y):
        disp = self.get_display() or Gdk.Display.get_default()
        if disp is not None and hasattr(disp, "get_monitor_at_point"):
            try:
                mon = disp.get_monitor_at_point(x, y)
                if mon is None:
                    mon = disp.get_primary_monitor() or (disp.get_monitor(0) if disp.get_n_monitors() > 0 else None)
                if mon is not None:
                    wa = mon.get_workarea()
                    if wa.width > 0 and wa.height > 0:
                        return wa.x, wa.y, wa.width, wa.height
            except Exception:
                pass
        scr = self.get_screen() or Gdk.Screen.get_default()
        if scr is not None:
            try:
                idx = scr.get_monitor_at_point(x, y) if hasattr(scr, "get_monitor_at_point") else 0
                if hasattr(scr, "get_monitor_workarea"):
                    wa = scr.get_monitor_workarea(idx)
                    if wa.width > 0 and wa.height > 0:
                        return wa.x, wa.y, wa.width, wa.height
                return 0, 0, scr.get_width(), scr.get_height()
            except Exception:
                pass
        return None

    def _clamp_outer_pos(self, x, y):
        x, y = int(round(x)), int(round(y))
        wa = self._monitor_workarea(x, y)
        if not wa:
            return x, y
        wx, wy, ww, wh = wa
        w, h = self.DEF_W + (self.DRW_W if self.drw_open else 0), self.DEF_H
        gw = self.get_window()
        if gw is not None:
            try:
                fe = gw.get_frame_extents()
                if fe.width > 0 and fe.height > 0:
                    w, h = fe.width, fe.height
            except Exception:
                w, h = self.get_size()
        elif self.get_realized():
            w, h = self.get_size()
        max_x = wx + max(0, ww - min(w, ww))
        max_y = wy + max(0, wh - min(h, wh))
        return max(wx, min(x, max_x)), max(wy, min(y, max_y))

    def _parse_pos(self, val):
        if isinstance(val, (list, tuple)) and len(val) >= 2:
            try:
                x, y = float(val[0]), float(val[1])
                if math.isfinite(x) and math.isfinite(y):
                    return int(round(x)), int(round(y))
            except (TypeError, ValueError):
                pass
        return None

    def _apply_outer_pos(self, pos):
        p = self._parse_pos(pos)
        if p is None:
            return
        self.set_gravity(Gdk.Gravity.NORTH_WEST)
        self.set_position(Gtk.WindowPosition.NONE)
        tx, ty = self._clamp_outer_pos(p[0], p[1])
        self._pending_pos, self._pos_checks = (tx, ty), 0
        self.move(tx, ty)
        if self.get_mapped():
            GLib.idle_add(self._verify_pending_pos, False)
            GLib.timeout_add(50, self._verify_pending_pos, True)

    def _on_map(self, _w, _ev):
        if self._pending_pos is not None:
            GLib.idle_add(self._verify_pending_pos, False)
            GLib.timeout_add(50, self._verify_pending_pos, True)
        return False

    def _verify_pending_pos(self, final=False):
        if self._pending_pos is None or not self.get_mapped():
            return False
        tx, ty = self._clamp_outer_pos(*self._pending_pos)
        cur = self._get_outer_pos()
        if cur is not None:
            ex, ey = tx - cur[0], ty - cur[1]
            if (abs(ex) > 1 or abs(ey) > 1) and self._pos_checks < 2:
                self._pos_checks += 1
                px, py = self.get_position()
                self.move(int(px + ex), int(py + ey))
        if final:
            self._pending_pos = None
        return False

    def _ensure_shown(self):
        if self._show_timer is not None:
            try:
                GLib.source_remove(self._show_timer)
            except Exception:
                pass
            self._show_timer = None
        if not self._shown:
            self._shown = True
            self.show_all()
        return False

    def apply_theme(self, theme_name):
        name = norm_theme(theme_name)
        if name == self.theme and self._css_added:
            return
        self.theme, self.pal = name, THEMES[name]
        st = Gtk.Settings.get_default()
        if st:
            st.set_property("gtk-application-prefer-dark-theme", bool(self.pal["gtk_dark"]))
        self._css_prov.load_from_data(_build_css(self.pal).encode("utf-8"))
        scr = Gdk.Screen.get_default()
        if scr and not self._css_added:
            Gtk.StyleContext.add_provider_for_screen(scr, self._css_prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
            self._css_added = True
        if hasattr(self, "_idx_rend"):
            self._idx_rend.set_property("foreground", self.pal["tv_idx"])
            self.sync_views()
            self.canvas.queue_draw()
            if scr:
                Gtk.StyleContext.reset_widgets(scr)

    def _cls(self, w, add=(), rem=()):
        sc = w.get_style_context()
        for c in (rem if isinstance(rem, tuple) else (rem,)):
            sc.remove_class(c)
        for c in (add if isinstance(add, tuple) else (add,)):
            if c:
                sc.add_class(c)
        return w

    def is_rel_time(self):
        return self.mods.get("abstime", "").strip() == "0"

    def is_vpwlf(self):
        return self.kind == "vpwlf"

    def _qmark(self, title, body=""):
        eb = Gtk.EventBox(visible_window=False, above_child=True)
        eb.set_valign(Gtk.Align.CENTER)
        eb.set_halign(Gtk.Align.CENTER)
        lb = self._cls(Gtk.Label(label="?"), "qmark")
        lb.set_size_request(15, 15)
        lb.set_xalign(0.5)
        lb.set_yalign(0.5)
        eb.add(lb)
        self.help.attach(eb, title, body, hover_lbl=lb)
        return eb

    def _build_ui(self):
        H, V = Gtk.Orientation.HORIZONTAL, Gtk.Orientation.VERTICAL
        pk = lambda p, c, exp=False, pad=0, end=False: ((p.pack_end if end else p.pack_start)(c, exp, exp, pad), c)[1]
        box = lambda sp=4, cls=None, v=False: self._cls(Gtk.Box(orientation=V if v else H, spacing=sp), cls)
        vs = lambda: self._cls(Gtk.Separator(orientation=V), "vs")
        lbl = lambda t, cls=None, **kw: self._cls(Gtk.Label(label=t, **kw), cls)

        def btn(t, cb=None, cls=None, tip=None, tog=False, on=False):
            w = self._cls((Gtk.ToggleButton if tog else Gtk.Button)(label=t), cls)
            if tip:
                if callable(tip):
                    self.help.attach(w, tip)
                elif isinstance(tip, tuple):
                    self.help.attach(w, tip[0], tip[1])
                else:
                    self.help.attach(w, t, tip)
            if tog and on:
                w.set_active(True)
            if cb:
                w.connect("toggled" if tog else "clicked", cb)
            return w

        root = box(0, v=True)
        self.add(root)
        pk(root, self._cls(Gtk.DrawingArea(height_request=2), "red"))

        hdr = pk(root, box(7, "hdr"))
        self.brand_lbl = pk(hdr, lbl("VPWL", "brand"))
        pk(hdr, vs(), False, 1)
        self.inst_lbl = pk(hdr, lbl("V0 (OTA/testuse)", ("inst", "mono"), xalign=0.0, ellipsize=Pango.EllipsizeMode.END), True)
        self.hdr_help = pk(hdr, self._qmark(
            "Canvas & Keyboard Shortcuts",
            "\u2022 Click plot or segment '+' : Add point\n"
            "\u2022 Drag point : Move (Shift = H/V lock, Alt = free snap)\n"
            "\u2022 Ctrl + Drag right : Push later points forward together\n"
            "\u2022 Right-click point or Del : Delete point\n"
            "\u2022 Arrow keys : Nudge selected (Shift = coarse)\n"
            "\u2022 Wheel / Axis Wheel : Zoom (X or Y on axis strip)\n"
            "\u2022 Middle-drag or Space+Drag : Pan  \u00b7  F / Dbl-click : Fit\n"
            "\u2022 Ctrl+Z / Ctrl+Y : Undo / Redo  \u00b7  Ctrl+S : Apply",
        ), False, 0, True)
        self.raw_b = pk(hdr, btn(
            "Raw CDF...", lambda _b: self._commit("switch_raw_cdf"), "rb",
            ("Switch to Virtuoso Edit Object Properties",
             "Applies your waveform edits and opens Virtuoso's native properties form.\n"
             "AC, noise, and temperature settings (acm, acp, noisefile, tc1/tc2/tnom) stay untouched and can be edited there."),
        ), False, 0, True)
        self.drw_btn = pk(hdr, btn(
            "Points \u25b8", self._toggle_drw, None,
            ("Points & Spectre Modifiers Drawer",
             "Show or hide the right-hand table of (t, V) pairs and all 14 Spectre PWL modifiers."),
            True,
        ), False, 0, True)
        self.badge = pk(hdr, lbl("0/50 pts", ("badge", "mono")), False, 0, True)

        tb = pk(root, box(4, "tb"))
        ub = pk(tb, box(1))
        self.ubtns = [pk(ub, btn(
            u, lambda w, idx=i: self._on_unit(w, idx), "ub",
            (f"Time Unit ({u})", f"Default engineering time prefix ({u}) for new points, grid snapping, and blank viewport scale."),
            True, i == self.uidx,
        )) for i, (u, _) in enumerate(UNITS)]
        pb = Gtk.MenuButton(label="Preset \u25be")
        self.help.attach(
            pb, "Parametric Waveform Presets",
            "Generate ready-to-tune analog, RF & digital PWL stimuli (XO Startup, POR/Brown-Out, Damped Ringing, Staircase, Bitstream, Freq Chirp, Dither) with live parameter controls.",
        )
        pm = Gtk.Menu()
        for pdef in PRESET_DEFS:
            mi = Gtk.MenuItem(label=pdef[1])
            mi.connect("activate", lambda _m, k=pdef[0]: self._preset(k))
            pm.append(mi)
        pm.append(Gtk.SeparatorMenuItem())
        mi_r = Gtk.MenuItem(label="Clear / Reset")
        mi_r.connect("activate", lambda _m: self._preset("__reset__"))
        pm.append(mi_r)
        pm.append(Gtk.SeparatorMenuItem())
        mi_imp = Gtk.MenuItem(label="Import .pwl...")
        mi_imp.connect("activate", lambda _m: self._import_pwl_dialog())
        pm.append(mi_imp)
        mi_exp = Gtk.MenuItem(label="Export .pwl...")
        mi_exp.connect("activate", lambda _m: self._export_pwl_dialog())
        pm.append(mi_exp)
        pm.show_all()
        pb.set_popup(pm)
        pk(tb, pb, False, 2)
        self.pgear_b = pk(tb, btn(
            "\u2699", self._reopen_pbar, "pgear",
            lambda: (f"Show {PRESET_BY_KEY[self.active_preset]['short']} Parameters" if self.active_preset in PRESET_BY_KEY else "Preset Parameters",
                     "Reopen the contextual parameter bar for the active preset."),
        ))
        self.pgear_b.show_all()
        self.pgear_b.hide()
        self.pgear_b.set_no_show_all(True)
        pk(tb, vs(), False, 2)
        pk(tb, btn(
            "Snap", lambda w: (setattr(self, "snap", w.get_active()), self.status(f"Snap {'ON' if self.snap else 'OFF'}")), None,
            ("Grid Snap (Alt = Free)", "Snap canvas clicks and drags to minor grid ticks. Hold Alt while dragging to bypass snap temporarily."),
            True, True,
        ))
        pk(tb, btn(
            "Fit", lambda _b: (self.canvas.auto_fit(), self.status("Viewport fitted")), None,
            ("Auto-Fit Viewport (F)", "Rescale X/Y axes to frame all points, Effective Spectre preview, and first periodic repeat. Double-click empty plot also fits."),
        ))
        self.undo_b = pk(tb, btn("Undo", lambda _b: self.step_hist(True), None, ("Undo (Ctrl+Z)", "Revert the last waveform edit (up to 100 steps).")))
        self.redo_b = pk(tb, btn("Redo", lambda _b: self.step_hist(False), None, ("Redo (Ctrl+Y)", "Reapply the last undone edit.")))
        self.undo_b.set_sensitive(False)
        self.redo_b.set_sensitive(False)

        micro = pk(tb, box(4), False, 0, True)
        pk(tb, vs(), False, 3, True)
        self.mlbl = pk(micro, lbl("Pt #\u2014", ("mdim", "mono"), xalign=1.0, width_chars=5))
        self.mt_lbl = pk(micro, lbl("t:", "mono"))
        self.mt = pk(micro, Gtk.Entry(width_chars=7, max_width_chars=10))
        self.mt.connect("activate", self._commit_micro)
        self.mt.connect("focus-out-event", lambda _e, _ev: self._commit_micro(None) or False)
        self.help.attach(
            self.mt,
            lambda: (
                f"Point #{self.sel + 1} Time Step (\u0394t)" if (self.is_rel_time() and self.sel is not None) else (
                    f"Point #{self.sel + 1} Time (t)" if self.sel is not None else "Selected Point Time"
                ),
                "Relative Time mode (abstime = 0): step duration after the previous point (e.g. 10n, 2u, or a variable). Press Enter to apply."
                if self.is_rel_time() else
                "Absolute time from t = 0: enter a value like 10n, 0.5u, or a variable like t_rise. Moving past the next point shifts later points forward.",
            ),
        )
        pk(micro, lbl("V:", "mono"))
        self.mv = pk(micro, Gtk.Entry(width_chars=7, max_width_chars=10))
        self.mv.connect("activate", self._commit_micro)
        self.mv.connect("focus-out-event", lambda _e, _ev: self._commit_micro(None) or False)
        self.help.attach(
            self.mv,
            lambda: (f"Point #{self.sel + 1} Voltage (V)" if self.sel is not None else "Selected Point Voltage",
                     "Enter a voltage (e.g. 1.8, -500m, 0) or Spectre variable/expression (vdd, pPar(\"vhi\", 1.8)). Press Enter to apply."),
        )

        # Contextual PWL File bar (visible ONLY in vpwlf mode; hidden in vpwl mode)
        self.fbar = pk(root, box(5, "fbar"))
        pk(self.fbar, lbl("PWL File:", ("modl", "mono")))
        self.file_entry = pk(self.fbar, Gtk.Entry(hexpand=True, placeholder_text="/path/to/waveform.pwl"), True)
        self.file_entry.connect("changed", self._on_file_entry_changed)
        self.file_entry.connect("activate", self._on_file_entry_activate)
        self.help.attach(
            self.file_entry, "PWL File Path (fileName)",
            "Path stored in the vpwlf instance 'fileName' property.\n"
            "\u2022 Relative paths use the Virtuoso working folder; ~ and $VAR expand automatically.\n"
            "\u2022 File is saved safely on Apply / OK / Raw CDF... and restored on Revert / Cancel.",
        )
        self.file_browse_b = pk(self.fbar, btn(
            "Browse...", self._browse_pwl_file, None,
            ("Browse PWL File", "Select an existing .pwl file to load, or specify a new .pwl path to create on Apply/OK."),
        ))
        self.file_reload_b = pk(self.fbar, btn(
            "Reload", self._reload_pwl_file, None,
            ("Reload from Disk", "Re-read (time, voltage) points from the current PWL File path (undoable with Ctrl+Z)."),
        ))
        self.file_help = pk(self.fbar, self._qmark(
            "Spectre .pwl File Rules (analogLib/vpwlf)",
            "\u2022 One point per line: 'time voltage' separated by spaces, tabs, or a comma.\n"
            "\u2022 Comments: lines starting with ; * // # are ignored; only '#' is allowed after values.\n"
            "\u2022 Units: use SI prefixes like p, n, u, m, k, M (no unit letters like ns or mV \u2014 saved automatically).\n"
            "\u2022 Increasing times: each point must have a strictly later time than the one before it (no duplicates; in Relative Time mode each step must be > 0).\n"
            "\u2022 Paths: relative paths use the Virtuoso working folder; ~ and $VAR expand automatically.\n"
            "\u2022 Design variable mode (file_as_var): turns off automatic file saving when fileName is a variable.",
        ))
        self.fbar.show_all()
        self.fbar.hide()
        self.fbar.set_no_show_all(True)

        # Contextual amber notice bar (file_as_var=ON or ViVA .vcsv read-only guard)
        self.fwarn_bar = pk(root, box(6, "fwarn-bar"))
        fwarn_eb = Gtk.EventBox(visible_window=False, above_child=True)
        self.fwarn_lbl = lbl("", "fwarn-txt", xalign=0.0, ellipsize=Pango.EllipsizeMode.END)
        fwarn_eb.add(self.fwarn_lbl)
        self.help.attach(
            fwarn_eb,
            lambda: ("File Notice", self.fwarn_lbl.get_text())
            if (self.fwarn_lbl.get_text() and self.fwarn_lbl.get_layout().is_ellipsized()) else ("", ""),
        )
        pk(self.fwarn_bar, fwarn_eb, True)
        self.fwarn_btn = pk(self.fwarn_bar, btn(
            "Use File Path", self._disable_file_as_var, "fwarnb",
            ("Switch to File Path Mode", "Clear file_as_var so this instance uses a real .pwl file path on disk."),
        ), False, 0, True)
        self.fwarn_bar.show_all()
        self.fwarn_btn.set_no_show_all(True)
        self.fwarn_bar.hide()
        self.fwarn_bar.set_no_show_all(True)

        # Contextual parametric preset modifier bar (hidden by default on startup)
        self.pbar = pk(root, box(5, "pbar"))
        self.pbar.hide()
        self.pbar.set_no_show_all(True)

        # Inline validation error banner (hidden unless blocking error exists)
        self.err_bar = pk(root, box(6, "err-bar"))
        err_eb = Gtk.EventBox(visible_window=False, above_child=True)
        self.err_lbl = lbl("", "err-txt", xalign=0.0, ellipsize=Pango.EllipsizeMode.END)
        err_eb.add(self.err_lbl)
        self.help.attach(
            err_eb,
            lambda: (
                ("Validation Errors" if len(self.val_errs) > 1 else "Validation Error",
                 "\n".join(f"\u2022 {e}" for e in self.val_errs))
                if (len(self.val_errs) > 1 or (self.val_errs and self.err_lbl.get_layout().is_ellipsized()))
                else ("", "")
            ),
        )
        pk(self.err_bar, err_eb, True)
        self.sort_fix_b = pk(self.err_bar, btn("Sort t", self._sort_pts, "fixb", ("Sort Points by Time", "Reorder points from earliest time to latest.")), False, 0, True)
        self.shift_fix_b = pk(self.err_bar, btn("Auto-Shift", self._auto_shift_all, "fixb", ("Auto-Shift Out-of-Order Times", "Automatically shift later timestamps forward so times stay increasing.")), False, 0, True)
        self.err_bar.show_all()
        self.sort_fix_b.set_no_show_all(True)
        self.shift_fix_b.set_no_show_all(True)
        self.err_bar.hide()
        self.err_bar.set_no_show_all(True)

        body = pk(root, box(0), True)
        cw = pk(body, box(0, v=True), True)
        cw.set_margin_start(6)
        cw.set_margin_end(6)
        cw.set_margin_top(5)
        cw.set_margin_bottom(5)
        self.canvas = pk(pk(cw, box(0, "cbox", True), True), WaveformCanvas(self), True)

        self.drawer = pk(body, box(5, "drw", True))
        self.drawer.set_size_request(self.DRW_W, -1)
        self.drawer.set_hexpand(False)
        db = pk(self.drawer, box(3))
        pk(db, lbl("Points", "sec", xalign=0.0))
        pk(db, self._qmark(lambda: (
            "PWL File Points Table (Up to 5000 Points)" if self.is_vpwlf() else "PWL Points Table (Max 50 Points)",
            ("\u2022 Numbers & SI prefixes: e.g. 10n, 1.5u, -500m, 2k, 24M (saved in Spectre-safe format)\n"
             "\u2022 Increasing times: each point must have a strictly later time than the one before it (no duplicates)\n"
             "\u2022 Variables & expressions: vdd, t_rise, t1 + 2n\n"
             "\u2022 Time mode: Absolute (default) uses time from 0; Relative (abstime = 0) uses step durations > 0.")
            if self.is_vpwlf() else
            ("\u2022 Numbers & SI prefixes: e.g. 10n, 1.5u, -500m, 2k, 24M\n"
             "\u2022 Variables & expressions: vdd, t_rise, max(t1, t2), pPar(\"vdd\", 1.8)\n"
             "\u2022 Automatic shift: raising a time past the next point pushes later points forward\n"
             "\u2022 Time mode: Absolute (default) uses time from 0; Relative (abstime = 0) uses step durations."),
        )))
        pk(db, Gtk.Box(), True)
        for t_b, cb_b, tip_b in (
            ("+Add", self._add_pt, lambda: ("Add Point", f"Append a new (t, V) pair at the end of the waveform (cap {self.max_p} pairs).")),
            ("Del", lambda _b: self.del_pt(self.sel if self.sel is not None else len(self.points) - 1), ("Delete Point (Del)", "Remove the selected point (minimum 1 pair required).")),
            ("Sort", self._sort_pts, ("Sort Points", "Sort numeric points chronologically in Absolute time mode.")),
        ):
            pk(db, btn(t_b, cb_b, None, tip_b))

        self.store = Gtk.ListStore(str, str, str, str, str, Pango.Style, Pango.Style, str)
        self.tree = Gtk.TreeView(model=self.store, enable_search=False)
        self.tree.set_grid_lines(Gtk.TreeViewGridLines.BOTH)
        self._idx_rend = Gtk.CellRendererText(xalign=0.9, foreground=self.pal["tv_idx"])
        ci = Gtk.TreeViewColumn("#", self._idx_rend, text=0, cell_background=7)
        ci.set_fixed_width(28)
        ci.set_sizing(Gtk.TreeViewColumnSizing.FIXED)
        self.tree.append_column(ci)
        for ttl, ct, cf_i, cs_i, fld in (("Time", 1, 3, 5, "t"), ("Voltage", 2, 4, 6, "v")):
            r = Gtk.CellRendererText(editable=True)
            r.connect("edited", lambda _r, p, tx, f=fld: self._edit_pt(int(p), **({f: tx})))
            c = Gtk.TreeViewColumn(ttl, r, text=ct, foreground=cf_i, style=cs_i, cell_background=7)
            c.set_expand(True)
            c.set_min_width(92)
            self.tree.append_column(c)
            if fld == "t":
                self._t_col = c
        self.tree.get_selection().set_mode(Gtk.SelectionMode.SINGLE)
        self.tree.get_selection().connect("changed", self._on_tsel)
        sw = self._cls(Gtk.ScrolledWindow(), "tsw")
        sw.add(self.tree)
        pk(self.drawer, sw, True)

        self.mod_exp = pk(self.drawer, Gtk.Expander())
        eh = box(4)
        self.mod_exp_lbl = pk(eh, lbl("Spectre Modifiers"))
        pk(eh, self._qmark(
            "Spectre PWL Modifiers (14 Params)",
            "Spectre waveform transforms applied at simulation time.\n"
            "\u2022 Orange dashed overlay previews td, vo, scale, stretch & rms.\n"
            "\u2022 Cyan dashed overlay previews pwlperiod & linear twidth wrap.\n"
            "\u2022 AC, noise, and temperature settings (acm, acp, noisefile, tc1/tc2/tnom) stay untouched \u2014 edit them in Raw CDF...",
        ))
        eh.show_all()
        self.mod_exp.set_label_widget(eh)

        mb = box(0, "mbox", True)
        msw = Gtk.ScrolledWindow()
        msw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        msw.set_propagate_natural_height(True)
        msw.set_max_content_height(198)
        mvb = box(4, v=True)
        msw.add(mvb)
        sg_l = Gtk.SizeGroup(mode=Gtk.SizeGroupMode.HORIZONTAL)
        sg_r = Gtk.SizeGroup(mode=Gtk.SizeGroupMode.HORIZONTAL)
        self.mod_w = {}
        self.mod_q = {}

        def add_mod_pair(grid, row_i, k_left, k_right):
            for col_idx, k in enumerate((k_left, k_right)):
                lt, _kd, choices, h_t, h_b = MOD_SPECS[k]
                lh = box(2)
                lh.set_halign(Gtk.Align.END)
                pk(lh, lbl(lt, ("modl", "mono"), xalign=1.0))
                qm = pk(lh, self._qmark(h_t, h_b))
                self.mod_q[k] = qm
                (sg_l if col_idx == 0 else sg_r).add_widget(lh)
                grid.attach(lh, col_idx * 2, row_i, 1, 1)
                if choices is not None:
                    w = Gtk.ComboBoxText(hexpand=True)
                    for cid, cl in choices:
                        w.append(cid, cl)
                    for cell in w.get_cells():
                        if isinstance(cell, Gtk.CellRendererText):
                            cell.set_property("ellipsize", Pango.EllipsizeMode.END)
                    w.set_active_id("")
                    w.connect("changed", lambda c, key=k: self._on_mod(key, c.get_active_id() or ""))
                else:
                    w = Gtk.Entry(width_chars=4, max_width_chars=10, placeholder_text="\u2014", hexpand=True)
                    w.connect("changed", lambda e, key=k: self._on_mod(key, e.get_text().strip()))
                self.help.attach(w, h_t, h_b)
                grid.attach(w, col_idx * 2 + 1, row_i, 1, 1)
                self.mod_w[k] = w

        gr = Gtk.Grid(row_spacing=4, column_spacing=3)
        for r_i, (kl, kr) in enumerate((
            ("td", "vo"), ("scale", "stretch"), ("pwlperiod", "twidth"),
            ("edgetype", "vdc"), ("abstime", "rms"), ("fundname", "pwlfilter"),
        )):
            add_mod_pair(gr, r_i, kl, kr)
        pk(mvb, gr)

        self._nrc_row = Gtk.Grid(row_spacing=4, column_spacing=3)
        add_mod_pair(self._nrc_row, 0, "rolloff", "pwlbandwidth")
        pk(mvb, self._nrc_row)

        pk(mb, msw, True)
        self.mod_exp.add(mb)
        self.drawer.show_all()
        self._nrc_row.hide()
        self._nrc_row.set_no_show_all(True)
        self.drawer.hide()
        self.drawer.set_no_show_all(True)

        bot = pk(root, box(8, "bot"))
        st_eb = Gtk.EventBox(visible_window=False, above_child=True)
        self.st_lbl = lbl(self.HINT, "st-info", xalign=0.0, ellipsize=Pango.EllipsizeMode.END)
        st_eb.add(self.st_lbl)
        self._st_eb = st_eb
        self.help.attach(
            st_eb,
            lambda: (
                {"err": "Error Details", "warn": "Warning", "ok": "Status", "info": "Status"}.get(self._status_lvl, "Status"),
                self.st_lbl.get_text(),
            ) if (self.st_lbl.get_text() and self.st_lbl.get_layout().is_ellipsized()) else ("", ""),
        )
        pk(bot, st_eb, True)
        br = pk(bot, box(5), False, 0, True)
        pk(br, btn("Revert", lambda _b: self._act("revert"), "ab", lambda: (
            "Revert Instance",
            "Restore original CDF parameters and roll back any .pwl file changes written during this session."
            if self.is_vpwlf() else
            "Restore all points and modifiers to their original state when opened.",
        )))
        pk(br, btn("Cancel", lambda _b: self._act("cancel"), "ab", lambda: (
            "Cancel (Esc)",
            "Discard edits (rolling back any .pwl file written after Apply) and close."
            if self.is_vpwlf() else
            "Discard uncommitted edits and close the visual editor.",
        )))
        self.apply_b = pk(br, btn("Apply", lambda _b: self._commit("apply"), "ab", lambda: (
            "Apply (Ctrl+S)",
            "Write the .pwl file atomically and update the Virtuoso vpwlf instance without closing."
            if self.is_vpwlf() else
            "Write current waveform and modifiers to the Virtuoso instance without closing.",
        )))
        self.ok_b = pk(br, btn("OK", lambda _b: self._commit("ok"), "okb", lambda: (
            "Apply & Close",
            "Write the .pwl file atomically, update the Virtuoso vpwlf instance, and close."
            if self.is_vpwlf() else
            "Write current waveform and modifiers to the Virtuoso instance and close.",
        )))

    def _toggle_drw(self, b):
        want = b.get_active()
        if want == self.drw_open:
            return
        w, h = self.get_size()
        self.drw_open = want
        b.set_label("Points \u25be" if want else "Points \u25b8")
        if want and self._store_dirty:
            self._rebuild_store()
        self.drawer.show() if want else self.drawer.hide()
        if self.get_realized():
            self.resize(w + self.DRW_W if want else max(640, w - self.DRW_W), h)
        else:
            self.set_default_size(self.DEF_W + (self.DRW_W if want else 0), self.DEF_H)

    def uscale(self):
        return UNITS[self.uidx][1]

    def capture(self):
        return ([dict(p) for p in self.points], dict(self.mods), self.blank, self.sel,
                self.active_preset, dict(self.preset_vals), self.pbar_open)

    def push_undo(self, snap=None):
        self.undo_s.append(snap if snap is not None else self.capture())
        if len(self.undo_s) > 100:
            self.undo_s.pop(0)
        self.redo_s.clear()
        self.undo_b.set_sensitive(True)
        self.redo_b.set_sensitive(False)

    def _restore(self, s):
        self.points, self.mods, self.blank, self.sel = [dict(p) for p in s[0]], dict(s[1]), bool(s[2]), s[3]
        self.active_preset = s[4] if len(s) > 4 else None
        self.preset_vals = dict(s[5]) if len(s) > 5 else {}
        self.pbar_open = bool(s[6]) if len(s) > 6 else False
        if not self.blank:
            self.file_parse_err = ""
        if self.sel is not None and self.sel >= len(self.points):
            self.sel = len(self.points) - 1 if self.points else None
        self._sync_pbar(rebuild=(self._pbar_key != (self.active_preset, self.kind)))
        self.sync_views()
        self._sync_mods()
        if self.blank:
            self.canvas.queue_draw()
        else:
            self.canvas.ensure_visible()

    def step_hist(self, is_undo, silent=False):
        src, dst = (self.undo_s, self.redo_s) if is_undo else (self.redo_s, self.undo_s)
        if not src:
            return
        dst.append(self.capture())
        self._restore(src.pop())
        self.undo_b.set_sensitive(bool(self.undo_s))
        self.redo_b.set_sensitive(bool(self.redo_s))
        if not silent:
            self.status("Undid" if is_undo else "Redid")

    def status(self, msg, lvl="info"):
        self._status_lvl = lvl
        self.st_lbl.set_text(msg)
        self._cls(self.st_lbl, f"st-{lvl}", ("st-info", "st-ok", "st-warn", "st-err"))

    def _revalidate(self):
        segs, t_rows, v_rows, errs, has_neg = [], set(), set(), [], False
        has_inv, has_dup, has_rel_bad = False, False, False
        rel = self.is_rel_time()
        vpwlf = self.is_vpwlf()
        if vpwlf:
            if not self.file_name.strip():
                errs.append("Enter a PWL file path, or click Browse... to choose one")
            elif self.file_parse_err and self.blank and not self.file_as_var and not self.vcsv_detected:
                errs.append(self.file_parse_err)
        if not self.blank:
            prev_i, prev_t = None, None
            for i, p in enumerate(self.points):
                ts, vs, tn = p["t"], p["v"], p["tNum"]
                if not valid_cdf_val(ts, "t"):
                    t_rows.add(i)
                    errs.append(f"Point #{i + 1}: {_explain_val_err(ts, 't', 'time step' if rel else 'time')}")
                if not valid_cdf_val(vs, "v"):
                    v_rows.add(i)
                    errs.append(f"Point #{i + 1}: {_explain_val_err(vs, 'v', 'voltage')}")
                if tn is not None:
                    if rel:
                        if vpwlf:
                            if i >= 1:
                                if tn < -ulp_eps(tn):
                                    t_rows.add(i)
                                    segs.append((i - 1, i))
                                    has_rel_bad = True
                                    errs.append(f"Point #{i + 1} time step ({ts}) must be > 0 in Relative Time mode")
                                elif abs(tn) <= ulp_eps(tn):
                                    t_rows.add(i)
                                    segs.append((i - 1, i))
                                    has_rel_bad = True
                                    errs.append(f"Point #{i + 1} time step cannot be 0 \u2014 .pwl files need steps > 0")
                        elif tn < -ulp_eps(tn):
                            t_rows.add(i)
                            if i > 0:
                                segs.append((i - 1, i))
                            errs.append(f"Point #{i + 1} time step ({ts}) cannot be negative in Relative Time mode")
                    else:
                        if tn < -ulp_eps(tn):
                            has_neg = True
                        if prev_t is not None:
                            eps = ulp_eps(tn, prev_t)
                            if tn < prev_t - eps:
                                segs.append((prev_i, i))
                                t_rows.update((prev_i, i))
                                has_inv = True
                                errs.append(f"Point #{i + 1} time ({ts}) is earlier than #{prev_i + 1} ({self.points[prev_i]['t']}) \u2014 times must increase")
                            elif vpwlf and abs(tn - prev_t) <= eps:
                                segs.append((prev_i, i))
                                t_rows.update((prev_i, i))
                                has_dup = True
                                errs.append(f"Point #{i + 1} has the same time as #{prev_i + 1} ({ts}) \u2014 .pwl files need strictly increasing times")
                        prev_i, prev_t = i, tn

        bad_m, m_errs, sym_m = validate_mods(self.mods)
        errs.extend(m_errs)
        self.bad_segs, self.bad_t_rows, self.bad_v_rows = segs, t_rows, v_rows
        self.bad_rows, self.bad_mods, self.sym_mods = t_rows | v_rows, bad_m, sym_m
        self.val_errs, self.has_neg = errs, has_neg

        sym_set = set(sym_m)
        for k, w in self.mod_w.items():
            if isinstance(w, Gtk.Entry):
                self._cls(w, "merr" if k in bad_m else (), () if k in bad_m else "merr")
                self._cls(w, "sym" if (k in sym_set and k not in bad_m) else (), () if (k in sym_set and k not in bad_m) else "sym")

        if errs:
            extra = f" (+{len(errs) - 1} more)" if len(errs) > 1 else ""
            self.err_lbl.set_text(f"\u26a0 {errs[0]}{extra}")
            self.sort_fix_b.set_visible(bool(has_inv) and not rel)
            self.shift_fix_b.set_visible(bool(has_inv or has_dup or has_rel_bad))
            self.err_bar.show()
        else:
            self.err_bar.hide()
        vcsv_lock = vpwlf and self.vcsv_detected and not self.file_as_var
        self.apply_b.set_sensitive((not errs) and (not vcsv_lock))
        self.ok_b.set_sensitive((not errs) and (not vcsv_lock))
        self.raw_b.set_sensitive(not errs)

    def _sync_micro(self):
        rel = self.is_rel_time()
        self.mt_lbl.set_text("\u0394t:" if rel else "t:")
        ok = not self.blank and self.sel is not None and 0 <= self.sel < len(self.points)
        self.mt.set_sensitive(ok)
        self.mv.set_sensitive(ok)
        self._cls(self.mlbl, "mid" if ok else "mdim", ("mid", "mdim"))
        if not ok:
            self.mlbl.set_text("Pt #\u2014")
            for en in (self.mt, self.mv):
                en.set_text("")
                self._cls(en, (), "sym")
            return
        pt = self.points[self.sel]
        self.mlbl.set_text(f"Pt #{self.sel + 1}")
        for en, val, sym in ((self.mt, pt["t"], pt["tNum"] is None and bool(pt["t"].strip())),
                             (self.mv, pt["v"], pt["vNum"] is None and bool(pt["v"].strip()))):
            if en.get_text() != val:
                en.set_text(val)
            self._cls(en, "sym" if sym else (), () if sym else "sym")

    def _rebuild_store(self):
        prev_busy = self._busy
        self._busy = True
        try:
            self._t_col.set_title("\u0394t (Rel)" if self.is_rel_time() else "Time")
            bulk = len(self.points) > 100
            if bulk:
                self.tree.set_model(None)
            self.store.clear()
            p = self.pal
            for i, pt in enumerate(self.points):
                ts, vs, is_bad = pt["t"], pt["v"], i in self.bad_rows
                t_s, v_s = (pt["tNum"] is None and bool(ts.strip())), (pt["vNum"] is None and bool(vs.strip()))
                tc = p["tv_err"] if i in self.bad_t_rows else (p["tv_sym"] if t_s else (p["tv_dim"] if not ts.strip() else p["tv_fg"]))
                vc = p["tv_err"] if i in self.bad_v_rows else (p["tv_sym"] if v_s else p["tv_fg"])
                self.store.append([str(i + 1), ts, vs, tc, vc, Pango.Style.ITALIC if t_s else Pango.Style.NORMAL, Pango.Style.ITALIC if v_s else Pango.Style.NORMAL, p["tv_err_bg"] if is_bad else p["tv_bg"]])
            if bulk:
                self.tree.set_model(self.store)
            if self.sel is not None and 0 <= self.sel < len(self.points):
                self.tree.get_selection().select_path(Gtk.TreePath.new_from_indices([self.sel]))
            self._store_dirty = False
        finally:
            self._busy = prev_busy

    def _sync_file_ui(self):
        vpwlf = self.is_vpwlf()
        self.brand_lbl.set_text("VPWLF" if vpwlf else "VPWL")
        if not vpwlf:
            self.fbar.hide()
            self.fwarn_bar.hide()
            return
        self.fbar.show()
        prev_busy = self._busy
        self._busy = True
        try:
            if self.file_entry.get_text() != self.file_name:
                self.file_entry.set_text(self.file_name)
        finally:
            self._busy = prev_busy
        self.file_reload_b.set_sensitive((not self.file_as_var) and bool(self.file_name.strip()))
        if self.file_as_var:
            self.fwarn_lbl.set_text("\u26a0 File Name is a design variable (file_as_var is ON) \u2014 click Use File Path to edit a .pwl file")
            self.fwarn_btn.show()
            self.fwarn_bar.show()
        elif self.vcsv_detected:
            self.fwarn_lbl.set_text("\u26a0 ViVA .vcsv file is read-only here \u2014 click Browse... for a .pwl file, or open Raw CDF...")
            self.fwarn_btn.hide()
            self.fwarn_bar.show()
        else:
            self.fwarn_bar.hide()

    def _snapshot_path(self, abs_path):
        if not abs_path:
            return
        key = os.path.abspath(abs_path)
        if key in self._file_snapshots:
            return
        if os.path.isfile(key):
            try:
                with open(key, "rb") as f:
                    self._file_snapshots[key] = (True, f.read())
            except OSError:
                self._file_snapshots[key] = (False, None)
        else:
            self._file_snapshots[key] = (False, None)

    def _write_session_pwl(self, abs_path, pts):
        key = os.path.abspath(abs_path)
        self._snapshot_path(key)
        cnt = write_pwl_file(key, pts)
        if key not in self._written_paths:
            self._written_paths.append(key)
        return cnt

    def _rollback_pwl_files(self):
        if not self._written_paths:
            return 0
        restored = 0
        for key in reversed(list(self._written_paths)):
            existed, data = self._file_snapshots.get(key, (False, None))
            try:
                if existed and data is not None:
                    _atomic_write_bytes(key, data)
                elif not existed and os.path.isfile(key):
                    os.unlink(key)
                restored += 1
            except OSError:
                pass
        self._written_paths.clear()
        return restored

    def _on_file_entry_changed(self, en):
        if self._busy:
            return
        new_fn = en.get_text().strip()
        if new_fn != self.file_name:
            self.file_name = new_fn
            self.vcsv_detected = False
            self.file_parse_err = ""
            self._sync_file_ui()
            self._revalidate()

    def _on_file_entry_activate(self, _en):
        if not self.is_vpwlf():
            return
        if self.file_as_var:
            self.status(f"Using design variable '{self.file_name}' (file_as_var is ON)")
            return
        resolved = resolve_pwl_path(self.file_name, self.cwd)
        bn = os.path.basename(self.file_name) or self.file_name
        if resolved and os.path.isfile(resolved):
            self.status(f"File set to {bn} \u2014 click Reload to load it")
        else:
            self.status(f"New file target: {bn} (created on Apply or OK)")

    def _disable_file_as_var(self, _b):
        if not self.file_as_var:
            return
        self.file_as_var = False
        if not self.file_name.strip() or (self.file_name.strip() == "pwlFile" and not os.path.isfile(resolve_pwl_path(self.file_name, self.cwd))):
            if self.default_file:
                self.file_name = self.default_file
        self._sync_file_ui()
        self._revalidate()
        self.canvas.queue_draw()
        self.status("File path mode enabled \u2014 edits will save to the .pwl file on Apply/OK")

    def _make_pwl_dialog(self, title, action, ok_label):
        dlg = Gtk.FileChooserDialog(title=title, transient_for=self, action=action)
        dlg.add_buttons(Gtk.STOCK_CANCEL, Gtk.ResponseType.CANCEL, ok_label, Gtk.ResponseType.OK)
        flt_pwl = Gtk.FileFilter()
        flt_pwl.set_name("Spectre PWL files (*.pwl, *.txt, *.csv, *.dat)")
        for pat in ("*.pwl", "*.PWL", "*.txt", "*.csv", "*.dat"):
            flt_pwl.add_pattern(pat)
        dlg.add_filter(flt_pwl)
        flt_all = Gtk.FileFilter()
        flt_all.set_name("All files (*)")
        flt_all.add_pattern("*")
        dlg.add_filter(flt_all)
        start_dir = ""
        if self.file_name.strip() and not self.file_as_var:
            rp = resolve_pwl_path(self.file_name, self.cwd)
            if rp:
                cand = os.path.dirname(rp)
                if os.path.isdir(cand):
                    start_dir = cand
        if not start_dir and self.cwd and os.path.isdir(self.cwd):
            start_dir = self.cwd
        if not start_dir:
            start_dir = os.getcwd()
        try:
            dlg.set_current_folder(start_dir)
        except Exception:
            pass
        return dlg

    def _load_pts_from_file(self, path, push_hist=True, update_file_name=None):
        resolved = resolve_pwl_path(path, self.cwd)
        try:
            pts, meta = read_pwl_file(resolved, self.max_p)
        except PwlFileError as exc:
            if exc.kind == "vcsv":
                self.vcsv_detected = True
                self.file_parse_err = ""
                if update_file_name is not None:
                    self.file_name = update_file_name
                self._sync_file_ui()
                self._revalidate()
                self.canvas.queue_draw()
                self.status(str(exc), "warn")
                return False
            self.status(str(exc), "err")
            return False
        if push_hist:
            self.push_undo()
        self.vcsv_detected = False
        self.file_parse_err = ""
        if update_file_name is not None:
            self.file_name = update_file_name
        if not pts:
            self.points, self.blank, self.sel = [mk_pt("", "0"), mk_pt("", "0")], True, None
            self.active_preset, self.preset_vals, self.pbar_open = None, {}, False
            self._sync_pbar(rebuild=True)
            self.sync_views()
            self.canvas.auto_fit(True)
            self.status(f"Loaded empty .pwl file ({os.path.basename(resolved)})", "warn")
            return True
        self.points, self.blank, self.sel = pts, False, 0
        self.active_preset, self.preset_vals, self.pbar_open = None, {}, False
        self._sync_pbar(rebuild=True)
        self._set_unit(_pick_unit_idx([p["tNum"] for p in pts]), False)
        self.sync_views()
        self.canvas.auto_fit(False)
        if meta.get("truncated"):
            cap_note = "50-pt vpwl limit; use vpwlf for more" if not self.is_vpwlf() else f"{self.max_p}-pt limit"
            self.status(f"Loaded first {len(pts)} of {meta['total_pairs']} pts from {os.path.basename(resolved)} ({cap_note})", "warn")
        else:
            hdr_note = " (skipped header)" if meta.get("skipped_header") else ""
            self.status(f"Loaded {len(pts)} pts from {os.path.basename(resolved)}{hdr_note}", "ok")
        return True

    def _browse_pwl_file(self, _b):
        dlg = self._make_pwl_dialog("Select or Create Spectre .pwl File", Gtk.FileChooserAction.SAVE, "Select")
        dlg.set_do_overwrite_confirmation(False)
        if self.file_name.strip() and not self.file_as_var:
            rp = resolve_pwl_path(self.file_name, self.cwd)
            if rp and os.path.isfile(rp):
                dlg.set_filename(rp)
            elif rp:
                dlg.set_current_name(os.path.basename(rp))
        resp = dlg.run()
        chosen = dlg.get_filename() if resp == Gtk.ResponseType.OK else None
        dlg.destroy()
        if not chosen:
            return
        self.file_as_var = False
        self.vcsv_detected = False
        self.file_parse_err = ""
        if os.path.isfile(chosen):
            self._load_pts_from_file(chosen, push_hist=True, update_file_name=chosen)
        else:
            self.file_name = chosen
            self._sync_file_ui()
            self._revalidate()
            self.canvas.queue_draw()
            self.status(f"New file target: {os.path.basename(chosen)} (created on Apply or OK)")

    def _reload_pwl_file(self, _b):
        if self.file_as_var:
            return self.status("File Name is a design variable \u2014 click Use File Path or Browse... first", "warn")
        if not self.file_name.strip():
            return self.status("Enter a PWL file path first", "warn")
        self._load_pts_from_file(self.file_name, push_hist=True)

    def _import_pwl_dialog(self):
        dlg = self._make_pwl_dialog("Import Spectre .pwl File", Gtk.FileChooserAction.OPEN, "Import")
        resp = dlg.run()
        chosen = dlg.get_filename() if resp == Gtk.ResponseType.OK else None
        dlg.destroy()
        if chosen:
            self.import_pwl_file(chosen)

    def import_pwl_file(self, path):
        """Import points from a .pwl file into current waveform (respects vpwl 50-pt cap & vpwlf 5000-pt cap)."""
        resolved = resolve_pwl_path(path, self.cwd)
        try:
            pts, meta = read_pwl_file(resolved, self.max_p)
        except PwlFileError as exc:
            self.status(str(exc), "warn" if exc.kind == "vcsv" else "err")
            return False
        if not pts:
            self.status(f"No waveform points found in {os.path.basename(resolved)}", "warn")
            return False
        self.push_undo()
        self.file_parse_err = ""
        self.points, self.blank, self.sel = pts, False, 0
        self.active_preset, self.preset_vals, self.pbar_open = None, {}, False
        self._sync_pbar(rebuild=True)
        self._set_unit(_pick_unit_idx([p["tNum"] for p in pts]), False)
        self.sync_views()
        self.canvas.auto_fit(False)
        if meta.get("truncated"):
            cap_note = "50-pt vpwl limit; use vpwlf for more" if not self.is_vpwlf() else f"{self.max_p}-pt limit"
            self.status(f"Imported first {len(pts)} of {meta['total_pairs']} pts from {os.path.basename(resolved)} ({cap_note})", "warn")
        else:
            self.status(f"Imported {len(pts)} pts from {os.path.basename(resolved)}", "ok")
        return True

    def _prep_export_pts(self):
        """Prepare Spectre 25.1-valid strictly monotonic point list for .pwl export without mutating self.points."""
        pts = [dict(p) for p in self.points[:self.max_p]]
        if not pts:
            return [], 0
        rel = self.is_rel_time()
        sc = self.uscale()
        shifted = 0
        if rel:
            pos_dts = [p["tNum"] for i, p in enumerate(pts) if i > 0 and p["tNum"] is not None and p["tNum"] > 0]
            span = sum(pos_dts) if pos_dts else sc * 10
            for i in range(1, len(pts)):
                tn = pts[i]["tNum"]
                if tn is not None and tn <= ulp_eps(tn):
                    step = max(1e-15, span * 1e-4, sc * 1e-3)
                    ts, tn_f = _fmt_strict_t(step, 0.0, sc)
                    pts[i]["t"], pts[i]["tNum"] = ts, tn_f
                    shifted += 1
        else:
            nums = [p["tNum"] for p in pts if p["tNum"] is not None]
            span = (max(nums) - min(nums)) if len(nums) >= 2 else (abs(nums[0]) if nums else sc)
            prev_t = None
            for i, p in enumerate(pts):
                tn = p["tNum"]
                if tn is None:
                    continue
                if prev_t is not None and tn <= prev_t + ulp_eps(tn, prev_t):
                    step = max(1e-15, span * 1e-4, abs(prev_t) * 1e-6)
                    delta = (prev_t - tn) + step
                    cur_prev = prev_t
                    for j in range(i, len(pts)):
                        if pts[j]["tNum"] is not None:
                            ntj = pts[j]["tNum"] + delta
                            ts, tn_f = _fmt_strict_t(ntj, cur_prev, sc)
                            pts[j]["t"], pts[j]["tNum"] = ts, tn_f
                            cur_prev = tn_f
                    shifted += 1
                    tn = pts[i]["tNum"]
                prev_t = tn
        return pts, shifted

    def _export_pwl_dialog(self):
        if self.blank:
            return self.status("Nothing to export \u2014 add points or choose a Preset first", "warn")
        if not self._commit_micro(None):
            return
        self._revalidate()
        if self.val_errs:
            return self.status(f"Fix errors before exporting: {self.val_errs[0]}", "err")
        dlg = self._make_pwl_dialog("Export Spectre .pwl File", Gtk.FileChooserAction.SAVE, "Export")
        dlg.set_do_overwrite_confirmation(True)
        if self.is_vpwlf() and self.file_name.strip() and not self.file_as_var:
            def_name = os.path.basename(resolve_pwl_path(self.file_name, self.cwd))
        else:
            cl = re.sub(r"[^A-Za-z0-9_.-]+", "_", str(self._inst_meta.get("cell", "wave")))
            nm = re.sub(r"[^A-Za-z0-9_.-]+", "_", str(self._inst_meta.get("name", "V0")))
            def_name = f"{cl}_{nm}.pwl"
        dlg.set_current_name(def_name or "waveform.pwl")
        resp = dlg.run()
        chosen = dlg.get_filename() if resp == Gtk.ResponseType.OK else None
        dlg.destroy()
        if chosen:
            if not os.path.splitext(chosen)[1]:
                chosen += ".pwl"
            self.export_pwl_file(chosen)

    def export_pwl_file(self, path):
        """Write current waveform as a Spectre 25.1-compliant .pwl file."""
        if self.blank:
            self.status("Nothing to export \u2014 add points or choose a Preset first", "warn")
            return False
        exp_pts, shifted = self._prep_export_pts()
        try:
            cnt = write_pwl_file(resolve_pwl_path(path, self.cwd), exp_pts)
        except PwlFileError as exc:
            self.status(str(exc), "err")
            return False
        extra = f" (nudged {shifted} duplicate time(s) for Spectre)" if shifted else ""
        self.status(f"Exported {cnt} pts to {os.path.basename(path)}{extra}", "ok")
        return True

    def sync_views(self):
        self._revalidate()
        self._busy = True
        try:
            if self.drw_open:
                self._rebuild_store()
            else:
                self._store_dirty = True
            n = 0 if self.blank else len(self.points)
            if self.is_vpwlf():
                self.badge.set_text(f"{n} pts (file)")
                self._cls(self.badge, "b-warn" if n >= self.max_p else (), ("b-warn", "b-lim"))
            else:
                self.badge.set_text(f"{n}/{self.max_p} pts")
                warn_thr = 45 if self.max_p == 50 else max(1, int(self.max_p * 0.9))
                self._cls(self.badge, "b-lim" if n > self.max_p else ("b-warn" if n >= warn_thr else ()), ("b-warn", "b-lim"))
            self._sync_micro()
            self._sync_file_ui()
        finally:
            self._busy = False

    def _mod_active_count(self):
        is_nrc = self.mods.get("pwlfilter", "").strip() == "nrc"
        return sum(1 for k in MODS if (is_nrc or k not in ("rolloff", "pwlbandwidth")) and self.mods.get(k, "").strip())

    def _sync_nrc_vis(self):
        if self.mods.get("pwlfilter", "").strip() == "nrc":
            self._nrc_row.show()
        else:
            self._nrc_row.hide()

    def _sync_mods(self):
        self._busy = True
        try:
            for k in MODS:
                w, v = self.mod_w[k], self.mods.get(k, "")
                choices = MOD_SPECS[k][2]
                if isinstance(w, Gtk.Entry) and w.get_text() != v:
                    w.set_text(v)
                elif isinstance(w, Gtk.ComboBoxText) and choices is not None:
                    valid_ids = {cid for cid, _ in choices}
                    w.set_active_id(v if v in valid_ids else "")
            self._sync_nrc_vis()
            act = self._mod_active_count()
            self.mod_exp_lbl.set_text(f"Spectre Modifiers ({act})" if act else "Spectre Modifiers")
            if act:
                self.mod_exp.set_expanded(True)
        finally:
            self._busy = False

    def _norm_loaded_mods(self, mods):
        out = {}
        for k in MODS:
            raw = str((mods or {}).get(k, "") or "").strip()
            choices = MOD_SPECS[k][2]
            if choices is not None:
                valid_ids = {cid for cid, _ in choices}
                out[k] = raw if raw in valid_ids else ""
            else:
                out[k] = raw
        return out

    def _load_state(self, inst, pts, mods, max_p=50, msg=None, kind="vpwl", file_name="", file_as_var=False, cwd="", default_file=""):
        self.kind = "vpwlf" if str(kind or "vpwl").strip().lower() == "vpwlf" else "vpwl"
        self._inst_meta = dict(inst or {})
        vpwlf = self.is_vpwlf()
        if vpwlf:
            self.max_p = VPWLF_CAP if (max_p is None or int(max_p) <= 0) else max(2, min(VPWLF_CAP, int(max_p)))
        else:
            self.max_p = max(1, min(50, int(max_p or 50)))
        self.cwd = str(cwd or "")
        self.default_file = str(default_file or "")
        self.file_as_var = bool(file_as_var) if vpwlf else False
        self.vcsv_detected = False
        self.file_parse_err = ""
        self._file_snapshots = {}
        self._written_paths = []
        self.orig_file_path, self.orig_file_existed, self.orig_file_bytes = "", False, None
        load_msg, load_lvl = msg, "info"

        if vpwlf:
            raw_fn = str(file_name or "").strip()
            if not self.file_as_var and (not raw_fn or (raw_fn == "pwlFile" and not os.path.isfile(resolve_pwl_path(raw_fn, self.cwd)))):
                self.file_name = self.default_file or os.path.join(self.cwd or os.getcwd(), "pwl_wave.pwl")
            else:
                self.file_name = raw_fn
            resolved = resolve_pwl_path(self.file_name, self.cwd) if (self.file_name and not self.file_as_var) else ""
            if resolved:
                self.orig_file_path = os.path.abspath(resolved)
                self._snapshot_path(self.orig_file_path)
                self.orig_file_existed, self.orig_file_bytes = self._file_snapshots.get(self.orig_file_path, (False, None))
            if pts:
                self.points = [mk_pt(p.get("t", ""), p.get("v", "0"), p.get("tNum"), p.get("vNum")) for p in pts[:self.max_p]]
            elif not self.file_as_var and resolved and os.path.isfile(resolved):
                try:
                    fpts, meta = read_pwl_file(resolved, self.max_p)
                    self.points = fpts or [mk_pt("", "0"), mk_pt("", "0")]
                    if not load_msg:
                        if meta.get("truncated"):
                            load_msg, load_lvl = f"Loaded first {len(fpts)} of {meta['total_pairs']} pts from {os.path.basename(resolved)} ({self.max_p}-pt limit)", "warn"
                        elif fpts:
                            load_msg = f"Loaded {len(fpts)} pts from {os.path.basename(resolved)}"
                        else:
                            load_msg, load_lvl = f"File '{os.path.basename(resolved)}' is empty \u2014 click canvas or choose a Preset", "warn"
                except PwlFileError as exc:
                    self.points = [mk_pt("", "0"), mk_pt("", "0")]
                    if exc.kind == "vcsv":
                        self.vcsv_detected = True
                        load_msg, load_lvl = str(exc), "warn"
                    else:
                        self.file_parse_err = str(exc)
                        load_msg, load_lvl = str(exc), "err"
            else:
                self.points = [mk_pt("", "0"), mk_pt("", "0")]
                if not load_msg:
                    if self.file_as_var:
                        load_msg, load_lvl = f"Using design variable '{self.file_name}' \u2014 click Use File Path or Browse...", "warn"
                    else:
                        load_msg = f"New file ({os.path.basename(self.file_name)}) \u2014 click canvas or choose a Preset"
        else:
            self.file_name = ""
            self.points = [mk_pt(p.get("t", ""), p.get("v", "0"), p.get("tNum"), p.get("vNum")) for p in pts[:self.max_p]] or [mk_pt("", "0"), mk_pt("", "0")]

        self.blank, self.mods = is_blank(self.points), self._norm_loaded_mods(mods)
        self.sel = 0 if (self.points and not self.blank) else None
        self.active_preset, self.preset_vals, self.pbar_open = None, {}, False
        self._sync_pbar(rebuild=True)
        if self.is_rel_time():
            acc, uvals = 0.0, []
            for i, p in enumerate(self.points):
                if p["tNum"] is not None:
                    acc = p["tNum"] if i == 0 else (acc + p["tNum"])
                    uvals.append(acc)
            self._set_unit(_pick_unit_idx(uvals), False)
        else:
            self._set_unit(_pick_unit_idx([p["tNum"] for p in self.points]), False)
        self.undo_s.clear()
        self.redo_s.clear()
        self.undo_b.set_sensitive(False)
        self.redo_b.set_sensitive(False)
        self._init_s = self.capture()
        nm, lb, cl = str(inst.get("name", "V0")), str(inst.get("lib", "")), str(inst.get("cell", ""))
        ctx = f"{nm} ({lb}/{cl})" if (lb or cl) else nm
        self.inst_lbl.set_text(ctx)
        self.set_title(f"{'VPWLF' if vpwlf else 'VPWL'} Visual Editor \u2014 {ctx}")
        self._sync_mods()
        self.sync_views()
        self.canvas.auto_fit(True)
        if self.val_errs:
            self.status(self.val_errs[0], "err")
        elif self.has_neg:
            self.status("Note: negative times occur before t = 0 unless delayed by td", "warn")
        else:
            self.status(load_msg or (f"Loaded {nm} (empty waveform)" if self.blank else self.HINT), load_lvl)

    def sel_pt(self, idx):
        self.sel = idx if (idx is not None and 0 <= idx < len(self.points)) else None
        self._busy = True
        try:
            if self.drw_open and not self._store_dirty:
                s = self.tree.get_selection()
                if self.sel is None:
                    s.unselect_all()
                elif self.sel < len(self.store):
                    p = Gtk.TreePath.new_from_indices([self.sel])
                    s.select_path(p)
                    self.tree.scroll_to_cell(p, None, False, 0, 0)
            self._sync_micro()
        finally:
            self._busy = False
        self.canvas.queue_draw()

    def ins_pt(self, tv, vv):
        if not self.blank and len(self.points) >= self.max_p:
            msg = f"Limit of {self.max_p} points reached" if self.is_vpwlf() else "Limit of 50 points reached for vpwl (use vpwlf for more)"
            return self.status(msg, "warn")
        self.push_undo()
        self.file_parse_err = ""
        sc = self.uscale()
        if self.blank:
            pt = mk_pt(fmt_eng(tv, pref=sc), fmt_eng(vv), tv, vv)
            self.points, self.blank, idx = [pt], False, 0
        elif self.is_rel_time():
            cums = [c[0] for c in self.canvas._coords()]
            idx = next((i for i, ct in enumerate(cums) if ct > tv + ulp_eps(ct, tv)), len(self.points))
            prev_cum = cums[idx - 1] if idx > 0 else 0.0
            new_dt = max(0.0, tv - prev_cum)
            pt = mk_pt(fmt_eng(new_dt, pref=sc), fmt_eng(vv), new_dt, vv)
            if idx < len(self.points) and self.points[idx]["tNum"] is not None:
                rem = max(0.0, cums[idx] - (prev_cum + new_dt))
                self.points[idx]["tNum"] = rem
                self.points[idx]["t"] = fmt_eng(rem, pref=sc)
            self.points.insert(idx, pt)
        else:
            pt = mk_pt(fmt_eng(tv, pref=sc), fmt_eng(vv), tv, vv)
            idx = next((i for i, p in enumerate(self.points) if p["tNum"] is not None and p["tNum"] > tv + ulp_eps(p["tNum"], tv)), len(self.points))
            self.points.insert(idx, pt)
        self.sel = idx
        self.sync_views()
        tlb = "\u0394t" if self.is_rel_time() else "t"
        self.status(f"Inserted Pt #{idx + 1} ({tlb}={pt['t']}, V={pt['v']})")
        return idx

    def drag_pt(self, idx, tv, vv):
        pt = self.points[idx]
        if tv is not None:
            pt["tNum"], pt["t"] = float(tv), fmt_eng(tv, pref=self.uscale())
        if vv is not None:
            pt["vNum"], pt["v"] = float(vv), fmt_eng(vv)
        self.sel = idx
        self.sync_views()
        return idx

    def nudge_pt(self, dt, dv):
        if self.sel is None or self.sel >= len(self.points):
            return
        pt = self.points[self.sel]
        if (dt and pt["tNum"] is None) or (dv and pt["vNum"] is None):
            return self.status("Can't nudge a variable point \u2014 edit its t or V box above", "warn")
        i = self.sel
        tn = pt["tNum"] + dt if dt else pt["tNum"]
        if dt:
            if self.is_rel_time():
                tn = max(0.0, tn)
            else:
                pi = next((j for j in range(i - 1, -1, -1) if self.points[j]["tNum"] is not None), None)
                ni = next((j for j in range(i + 1, len(self.points)) if self.points[j]["tNum"] is not None), None)
                lo_t = max(0.0, self.points[pi]["tNum"]) if pi is not None else 0.0
                tn = max(lo_t, tn)
                if ni is not None and self.points[ni]["tNum"] >= lo_t - ulp_eps(self.points[ni]["tNum"], lo_t):
                    tn = min(self.points[ni]["tNum"], tn)
        self.push_undo()
        self.drag_pt(i, tn, (pt["vNum"] + dv) if dv else pt["vNum"])
        self.canvas.queue_draw()

    def del_pt(self, idx):
        if self.blank or not (0 <= idx < len(self.points)):
            return
        if len(self.points) <= 1:
            return self.status("At least 1 point is required \u2014 cannot delete the last point", "warn")
        self.push_undo()
        self.points.pop(idx)
        self.sel = min(idx, len(self.points) - 1)
        self.sync_views()
        self.canvas.queue_draw()
        self.status(f"Deleted Pt #{idx + 1}")

    def _edit_pt(self, idx, t=None, v=None):
        if not (0 <= idx < len(self.points)):
            return True
        pt = self.points[idx]
        if t is not None and not valid_cdf_val(t, "t", allow_empty=self.blank):
            self._busy = True
            self._sync_micro()
            self._busy = False
            self.status(_explain_val_err(t, "t", "time step" if self.is_rel_time() else "time"), "err")
            return False
        if v is not None and not valid_cdf_val(v, "v"):
            self._busy = True
            self._sync_micro()
            self._busy = False
            self.status(_explain_val_err(v, "v", "voltage"), "err")
            return False
        nt = norm_cdf(t, "t") if t is not None else pt["t"]
        nv = (norm_cdf(v, "v") or "0") if v is not None else pt["v"]
        t_chg = (t is not None and nt != pt["t"])
        if not t_chg and nv == pt["v"]:
            self._busy = True
            self._sync_micro()
            self._busy = False
            return True

        self.push_undo()
        old_t = pt["tNum"]
        new_t, new_v = parse_eng(nt, "t"), parse_eng(nv, "v")
        pt["t"], pt["tNum"], pt["v"], pt["vNum"] = nt, new_t, nv, new_v
        self.blank, self.sel = is_blank(self.points), idx

        rel = self.is_rel_time()
        tlb = "\u0394t" if rel else "t"
        msg, lvl = f"Pt #{idx + 1}: {tlb}={pt['t']}, V={pt['v']}", "info"
        if t_chg and new_t is not None and not self.blank:
            if rel:
                if new_t < -ulp_eps(new_t):
                    msg, lvl = f"Point #{idx + 1} time step cannot be negative in Relative Time mode", "err"
            else:
                pi = next((j for j in range(idx - 1, -1, -1) if self.points[j]["tNum"] is not None), None)
                ni = next((j for j in range(idx + 1, len(self.points)) if self.points[j]["tNum"] is not None), None)
                if ni is not None and new_t > self.points[ni]["tNum"] + ulp_eps(new_t, self.points[ni]["tNum"]):
                    # Auto-ripple ("自动顺延"): shift all subsequent numeric points forward preserving pulse widths
                    delta = (new_t - old_t) if (old_t is not None and new_t > old_t + ulp_eps(new_t, old_t)) else (new_t - self.points[ni]["tNum"])
                    sc = self.uscale()
                    shifted = 0
                    for j in range(idx + 1, len(self.points)):
                        if self.points[j]["tNum"] is not None:
                            ntj = self.points[j]["tNum"] + delta
                            self.points[j]["tNum"], self.points[j]["t"] = ntj, fmt_eng(ntj, pref=sc)
                            shifted += 1
                    rng_s = f"#{idx + 2}" if shifted == 1 else f"#{idx + 2} to #{len(self.points)}"
                    msg = f"Shifted {rng_s} by +{fmt_eng(delta, 's')} so times stay increasing (Ctrl+Z undo)"
                elif pi is not None and new_t < self.points[pi]["tNum"] - ulp_eps(new_t, self.points[pi]["tNum"]):
                    # Auto-sort chronologically while tracking edited point selection
                    n_idx = [j for j, p in enumerate(self.points) if p["tNum"] is not None]
                    for slot, sp in zip(n_idx, sorted((self.points[j] for j in n_idx), key=lambda p: p["tNum"])):
                        self.points[slot] = sp
                    self.sel = self.points.index(pt)
                    msg = f"Earlier than #{pi + 1} \u2014 sorted points by time (Ctrl+Z to undo)"
                if new_t < -ulp_eps(new_t):
                    msg, lvl = "Note: negative times occur before t = 0 unless delayed by td", "warn"

        self.sync_views()
        self.canvas.ensure_visible()
        self.status(msg, lvl)
        return True

    def _auto_shift_all(self, _b):
        if self.blank or len(self.points) < 2:
            return
        rel = self.is_rel_time()
        vpwlf = self.is_vpwlf()
        if rel and not vpwlf:
            return
        self.push_undo()
        sc, shifted = self.uscale(), 0
        if rel:
            pos_dts = [p["tNum"] for i, p in enumerate(self.points) if i > 0 and p["tNum"] is not None and p["tNum"] > 0]
            span = sum(pos_dts) if pos_dts else sc * 10
            for i in range(1, len(self.points)):
                tn = self.points[i]["tNum"]
                if tn is not None and tn <= ulp_eps(tn):
                    step = max(1e-15, span * 1e-4, sc * 1e-3)
                    ts, tn_f = _fmt_strict_t(step, 0.0, sc)
                    self.points[i]["t"], self.points[i]["tNum"] = ts, tn_f
                    shifted += 1
        else:
            nums = [p["tNum"] for p in self.points if p["tNum"] is not None]
            span = (max(nums) - min(nums)) if len(nums) >= 2 else (abs(nums[0]) if nums else sc)
            prev_t = None
            for i, p in enumerate(self.points):
                tn = p["tNum"]
                if tn is None:
                    continue
                if prev_t is not None:
                    eps = ulp_eps(tn, prev_t)
                    bad_step = (tn <= prev_t + eps) if vpwlf else (tn < prev_t - eps)
                    if bad_step:
                        step = max(1e-15, span * 1e-4, abs(prev_t) * 1e-6) if vpwlf else 0.0
                        delta = (prev_t - tn) + step
                        cur_prev = prev_t
                        for j in range(i, len(self.points)):
                            if self.points[j]["tNum"] is not None:
                                ntj = self.points[j]["tNum"] + delta
                                if vpwlf:
                                    ts, tn_f = _fmt_strict_t(ntj, cur_prev, sc)
                                    self.points[j]["t"], self.points[j]["tNum"] = ts, tn_f
                                    cur_prev = tn_f
                                else:
                                    self.points[j]["tNum"], self.points[j]["t"] = ntj, fmt_eng(ntj, pref=sc)
                        shifted += 1
                        tn = p["tNum"]
                prev_t = tn
        self.sync_views()
        self.canvas.auto_fit(False)
        if shifted:
            neg = " \u00b7 Note: negative times start at t = 0 unless delayed by td" if (self.has_neg and not rel) else ""
            kind_s = "invalid time step(s)" if rel else ("duplicate or out-of-order time(s)" if vpwlf else "out-of-order time(s)")
            self.status(f"Fixed {shifted} {kind_s} by shifting later points{neg}", "warn" if (self.has_neg and not rel) else "ok")
        else:
            self.status("All times are already strictly increasing" if vpwlf else "All times are already in order")

    def _commit_micro(self, _w):
        if not self._busy and not self.blank and self.sel is not None:
            return self._edit_pt(self.sel, self.mt.get_text(), self.mv.get_text())
        return True

    def _on_tsel(self, sel):
        if not self._busy:
            m, it = sel.get_selected()
            self.sel = None if it is None else m.get_path(it).get_indices()[0]
            self._busy = True
            self._sync_micro()
            self._busy = False
            self.canvas.queue_draw()

    def _add_pt(self, _b):
        if not self.blank and len(self.points) >= self.max_p:
            msg = f"Limit of {self.max_p} points reached" if self.is_vpwlf() else "Limit of 50 points reached for vpwl (use vpwlf for more)"
            return self.status(msg, "warn")
        self.push_undo()
        sc = self.uscale()
        if self.blank or not self.points:
            self.points, self.blank, self.sel = [mk_pt("0", "0", 0.0, 0.0)], False, 0
        elif self.is_rel_time():
            pos_dt = [p["tNum"] for i, p in enumerate(self.points) if i > 0 and p["tNum"] is not None and p["tNum"] > 1e-24]
            dt = pos_dt[-1] if pos_dt else sc * 10
            nv = self.points[-1]["vNum"] if self.points[-1]["vNum"] is not None else 0.0
            self.points.append(mk_pt(fmt_eng(dt, pref=sc), fmt_eng(nv), dt, nv))
            self.sel = len(self.points) - 1
        else:
            tn = [p["tNum"] for p in self.points if p["tNum"] is not None]
            dt = max(abs(tn[-1] - tn[-2]), sc) if len(tn) >= 2 else (max(abs(tn[0]) * 0.25, sc * 10) if tn else sc * 10)
            nt, nv = max(0.0, (tn[-1] + dt) if tn else 0.0), (self.points[-1]["vNum"] if self.points[-1]["vNum"] is not None else 0.0)
            self.points.append(mk_pt(fmt_eng(nt, pref=sc), fmt_eng(nv), nt, nv))
            self.sel = len(self.points) - 1
        self.sync_views()
        self.canvas.auto_fit(False)

    def _sort_pts(self, _b):
        if self.is_rel_time():
            return self.status("Sort only works in Absolute Time mode (abstime = 1 or default)", "warn")
        if not self.blank and len(self.points) >= 2:
            self.push_undo()
            ni = [i for i, p in enumerate(self.points) if p["tNum"] is not None]
            for s, pt in zip(ni, sorted((self.points[i] for i in ni), key=lambda p: p["tNum"])):
                self.points[s] = pt
            self.sync_views()
            self.canvas.auto_fit(False)
            self.status("Sorted points from earliest to latest (Ctrl+Z to undo)", "ok")

    def _set_unit(self, idx, rescale=True):
        self.uidx = max(0, min(len(UNITS) - 1, idx))
        self._busy = True
        for i, b in enumerate(self.ubtns):
            b.set_active(i == self.uidx)
        self._busy = False
        if rescale and self.blank:
            self.canvas.auto_fit(True)

    def _on_unit(self, b, idx):
        if self._busy:
            return
        if not b.get_active():
            if idx == self.uidx:
                self._busy = True
                b.set_active(True)
                self._busy = False
            return
        self._set_unit(idx, True)
        self.status(f"Unit: {UNITS[idx][0]}")

    def _preset_field_ui(self, pkey, fk, fsp, ftip):
        if not self.is_vpwlf():
            return fsp, ftip
        ov = {
            ("xo", "cycles"): (4, "Number of cycles (3 to 500 in vpwlf)"),
            ("ring", "cycles"): (4, "Number of ringing cycles (2 to 500 in vpwlf)"),
            ("chirp", "cycles"): (4, "Number of swept cycles (3 to 500 in vpwlf)"),
            ("stair", "steps"): (4, "Number of voltage levels (2 to 500 in vpwlf, up to 5000 pts)"),
            ("bits", "bits"): (14, "Sequence of 0s and 1s (up to 2000 bits in vpwlf; spaces allowed)"),
            ("dither", "n"): (4, "Number of clock steps (4 to 1000 in vpwlf, up to 5000 pts)"),
        }
        return ov.get((pkey, fk), (fsp, ftip))

    def _sync_pbar(self, rebuild=False):
        if not self.active_preset or self.active_preset not in PRESET_BY_KEY:
            for ch in list(self.pbar.get_children()):
                self.pbar.remove(ch)
                ch.destroy()
            self._p_widgets, self._pbar_key, self.pbar_open, self._pbar_q = {}, None, False, None
            self.pbar.hide()
            self.pgear_b.hide()
            return
        spec = PRESET_BY_KEY[self.active_preset]
        pkey_tag = (self.active_preset, self.kind)
        if rebuild or self._pbar_key != pkey_tag:
            for ch in list(self.pbar.get_children()):
                self.pbar.remove(ch)
                ch.destroy()
            self._p_widgets = {}
            self._pbar_key = pkey_tag
            tbox = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=3)
            tag = self._cls(Gtk.Label(label=spec["short"]), "ptag")
            tbox.pack_start(tag, False, False, 0)
            p_ht, p_hb = PRESET_HELP[self.active_preset]
            self._pbar_q = self._qmark(p_ht, p_hb)
            tbox.pack_start(self._pbar_q, False, False, 0)
            self.pbar.pack_start(tbox, False, False, 0)
            for fk, flb, fdef, ft, fsp, ftip in spec["fields"]:
                ui_sp, ui_tip = self._preset_field_ui(self.active_preset, fk, fsp, ftip)
                fg = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=2)
                leb = Gtk.EventBox(visible_window=False, above_child=True)
                lb = self._cls(Gtk.Label(label=flb), ("plbl", "mono"))
                leb.add(lb)
                self.help.attach(leb, f"{spec['short']} \u2014 {flb}", f"{ui_tip}\nDefault: {fdef}")
                fg.pack_start(leb, False, False, 0)
                val = str(self.preset_vals.get(fk, fdef))
                if ft == "choice":
                    w = Gtk.ComboBoxText()
                    for ch_opt in fsp:
                        w.append(ch_opt, ch_opt)
                    w.set_active_id(val if val in fsp else fdef)
                    w.connect("changed", lambda _c: self._on_pbar_change(True))
                else:
                    w = Gtk.Entry(width_chars=ui_sp, max_width_chars=ui_sp)
                    w.set_text(val)
                    w.connect("activate", lambda _e: self._on_pbar_change(True))
                    w.connect("focus-out-event", lambda _e, _ev: self._on_pbar_change(False) or False)
                    w.connect("changed", lambda e: self._cls(e, (), "perr"))
                self.help.attach(w, f"{spec['short']} \u2014 {flb}", f"{ui_tip}\nDefault: {fdef}")
                fg.pack_start(w, False, False, 0)
                self.pbar.pack_start(fg, False, False, 1)
                self._p_widgets[fk] = w
            cb = self._cls(Gtk.Button(label="\u00d7"), "pclose")
            self.help.attach(cb, "Hide Parameter Bar", "Collapse preset parameters (click \u2699 in toolbar to reopen).")
            cb.connect("clicked", self._close_pbar)
            self.pbar.pack_end(cb, False, False, 0)
        else:
            self._busy = True
            try:
                for fk, _, fdef, ft, fsp, _ in spec["fields"]:
                    w = self._p_widgets.get(fk)
                    val = str(self.preset_vals.get(fk, fdef))
                    if isinstance(w, Gtk.Entry):
                        if w.get_text() != val:
                            w.set_text(val)
                        self._cls(w, (), "perr")
                    elif isinstance(w, Gtk.ComboBoxText):
                        w.set_active_id(val if val in fsp else fdef)
            finally:
                self._busy = False
        if self.pbar_open:
            for ch in self.pbar.get_children():
                ch.show_all()
            self.pbar.show()
            self.pgear_b.hide()
        else:
            self.pbar.hide()
            self.pgear_b.show()

    def _read_pbar_vals(self):
        out = {}
        for fk, w in self._p_widgets.items():
            out[fk] = (w.get_active_id() or "") if isinstance(w, Gtk.ComboBoxText) else w.get_text().strip()
        return out

    def _close_pbar(self, _b):
        self.pbar_open = False
        self.pbar.hide()
        if self.active_preset:
            self.pgear_b.show()

    def _reopen_pbar(self, _b):
        if self.active_preset:
            self.pbar_open = True
            self._sync_pbar(rebuild=(self._pbar_key != (self.active_preset, self.kind)))

    def _on_pbar_change(self, force):
        if self._busy or not self.active_preset:
            return False
        vals = self._read_pbar_vals()
        if not force and vals == self.preset_vals:
            return False
        self._apply_preset(self.active_preset, vals, open_bar=True, push_hist=True)
        return False

    def _apply_preset(self, key, vals=None, open_bar=True, push_hist=True):
        spec = PRESET_BY_KEY[key]
        pvals = {**preset_defaults(key), **(vals or {})}
        try:
            pts, edgetype, note = gen_preset(key, pvals, self.max_p, strict_mono=self.is_vpwlf())
        except PresetError as exc:
            for fk, w in self._p_widgets.items():
                if isinstance(w, Gtk.Entry):
                    self._cls(w, "perr" if fk in exc.bad_keys else (), () if fk in exc.bad_keys else "perr")
            msg = str(exc) if self.pbar_open else f"{spec['short']}: {exc}"
            self.status(msg, "err")
            return False
        if push_hist:
            self.push_undo()
        if self.is_rel_time():
            pref = UNITS[_pick_unit_idx([p["tNum"] for p in pts])][1]
            rpts, prev_t = [], 0.0
            for idx_p, pt in enumerate(pts):
                tn = pt["tNum"] or 0.0
                dt = tn if idx_p == 0 else max(0.0, tn - prev_t)
                if self.is_vpwlf() and idx_p >= 1 and dt <= ulp_eps(dt):
                    ts, dtn = _fmt_strict_t(max(1e-15, pref * 1e-3), 0.0, pref)
                else:
                    ts = fmt_eng(dt, pref=pref, prec=6)
                    dtn = parse_eng(ts, "t")
                rpts.append(mk_pt(ts, pt["v"], dtn, pt["vNum"]))
                prev_t = tn
            pts = rpts
        self.file_parse_err = ""
        self.points, self.blank, self.sel = pts, False, 0
        self.mods["edgetype"] = edgetype
        self.active_preset, self.preset_vals = key, dict(pvals)
        if open_bar:
            self.pbar_open = True
        self._set_unit(_pick_unit_idx([c[0] for c in self.canvas._coords()] if self.is_rel_time() else [p["tNum"] for p in pts]), False)
        self._sync_pbar(rebuild=(self._pbar_key != (key, self.kind)))
        self._sync_mods()
        self.sync_views()
        self.canvas.auto_fit(False)
        if note:
            self.status(f"Preset: {spec['short']} ({len(pts)} pts \u00b7 {note})", "warn")
        else:
            es = ", halfsine" if edgetype == "halfsine" else ""
            self.status(f"Preset: {spec['short']} ({len(pts)} pts{es})")
        return True

    def _preset(self, key):
        if key == "__reset__":
            self.push_undo()
            self.points, self.blank, self.sel = [mk_pt("0", "0"), mk_pt("10n", "0")], False, 0
            self.mods["edgetype"] = ""
            self.active_preset, self.preset_vals, self.pbar_open = None, {}, False
            self._set_unit(1, False)
            self._sync_pbar(rebuild=True)
            self._sync_mods()
            self.sync_views()
            self.canvas.auto_fit(False)
            self.status("Reset to 2-point baseline (0 s / 0 V, 10 ns / 0 V)")
            return
        if key == self.active_preset and not self.pbar_open:
            self._reopen_pbar(None)
            self.status(f"Showing {PRESET_BY_KEY[key]['short']} parameters")
            return
        self._apply_preset(key, preset_defaults(key), open_bar=True, push_hist=True)

    def _on_mod(self, k, v):
        if not self._busy:
            self.mods[k] = v
            if k == "pwlfilter":
                self._sync_nrc_vis()
            act = self._mod_active_count()
            self.mod_exp_lbl.set_text(f"Spectre Modifiers ({act})" if act else "Spectre Modifiers")
            if k == "abstime":
                self.sync_views()
                self.canvas.auto_fit(False)
            else:
                self._revalidate()
                self.canvas.queue_draw()
            if self.val_errs:
                self.status(self.val_errs[0], "err")
            elif self._status_lvl == "err":
                self.status(self.HINT, "info")

    def _commit(self, cmd):
        if not self._commit_micro(None):
            if cmd == "switch_raw_cdf":
                self.status("Fix the highlighted error before switching to Raw CDF", "err")
            return
        if self.active_preset and self.pbar_open:
            pvals = self._read_pbar_vals()
            if pvals != self.preset_vals and not self._apply_preset(self.active_preset, pvals, open_bar=True, push_hist=True):
                if cmd == "switch_raw_cdf":
                    self.status("Fix the highlighted error before switching to Raw CDF", "err")
                return
        self._revalidate()
        if self.val_errs:
            msg = "Fix the highlighted error before switching to Raw CDF" if cmd == "switch_raw_cdf" else f"Fix error first: {self.val_errs[0]}"
            return self.status(msg, "err")
        is_nrc = self.mods.get("pwlfilter", "").strip() == "nrc"
        mods = {}
        for k in MODS:
            _, kind, choices, _, _ = MOD_SPECS[k]
            raw = str(self.mods.get(k, "") or "").strip()
            if choices is not None:
                valid_ids = {cid for cid, _ in choices}
                mods[k] = raw if raw in valid_ids else ""
            elif k in ("rolloff", "pwlbandwidth") and not is_nrc:
                mods[k] = ""
            else:
                mods[k] = norm_cdf(raw, kind)
        pos = self._get_outer_pos() if cmd == "switch_raw_cdf" else None

        if self.is_vpwlf():
            fn = self.file_name.strip()
            if not fn:
                return self.status("Enter a PWL file path first, or click Browse...", "err")
            wrote_cnt = 0
            if not self.file_as_var and not self.vcsv_detected:
                if self.blank:
                    if cmd != "switch_raw_cdf":
                        return self.status("Add at least 1 point or choose a Preset before saving", "err")
                else:
                    abs_path = resolve_pwl_path(fn, self.cwd)
                    try:
                        wrote_cnt = self._write_session_pwl(abs_path, self.points[:self.max_p])
                    except PwlFileError as exc:
                        return self.status(str(exc), "err")
            elif self.vcsv_detected and not self.file_as_var and cmd != "switch_raw_cdf":
                return self.status("ViVA .vcsv files are read-only here \u2014 Browse a .pwl file or open Raw CDF", "warn")
            wcmd = {"apply": "apply_file", "ok": "ok_file", "switch_raw_cdf": "switch_raw_cdf_file"}[cmd]
            wire = sexpr_file(wcmd, fn, self.file_as_var, mods, pos=pos)
            if self.demo:
                if cmd == "switch_raw_cdf":
                    self._emit(wire)
                    return self.status(f"[Demo] {wcmd} ({wrote_cnt} pts -> {os.path.basename(fn)})", "ok")
                return self.status(f"[Demo] {cmd.upper()} ({wrote_cnt} pts -> {os.path.basename(fn)})", "ok")
            self._emit(wire)
            if cmd == "switch_raw_cdf":
                self.status("Applying & switching to Raw CDF...")
            elif self.file_as_var:
                self.status(f"{'Saving' if cmd == 'ok' else 'Applying'} design variable '{fn}'...")
            else:
                self.status(f"Saved {wrote_cnt} pts to {os.path.basename(fn)} \u00b7 updating Virtuoso...")
            return

        pts = [{"t": norm_cdf(p["t"], "t"), "v": norm_cdf(p["v"], "v") or "0"} for p in self.points[:self.max_p]] or [{"t": "0", "v": "0"}]
        if self.demo:
            if cmd == "switch_raw_cdf":
                self._emit(sexpr(cmd, pts, mods, pos=pos))
                return self.status(f"[Demo] Apply & switch to Raw CDF ({len(pts)} points)", "ok")
            return self.status(f"[Demo] {cmd.upper()} ({len(pts)} points)", "ok")
        self._emit(sexpr(cmd, pts, mods, pos=pos))
        self.status("Applying & switching to Raw CDF..." if cmd == "switch_raw_cdf" else f"{'Saving' if cmd == 'ok' else 'Applying'} {len(pts)} points...")

    def _act(self, cmd):
        if cmd == "cancel":
            if self.is_vpwlf():
                self._rollback_pwl_files()
            if not self.demo:
                self._emit('("cancel")')
                self._emit_closed()
            return self._shutdown()
        if cmd == "revert" and self.is_vpwlf():
            self._rollback_pwl_files()
        if self.demo:
            if cmd == "revert" and self._init_s:
                self.push_undo()
                self._restore(self._init_s)
                self.canvas.auto_fit(True)
            return self.status(f"[Demo] {cmd}")
        self._emit(f'("{cmd}")')

    def _on_win_key(self, _w, ev):
        kv, ct, sh = ev.keyval, bool(ev.state & Gdk.ModifierType.CONTROL_MASK), bool(ev.state & Gdk.ModifierType.SHIFT_MASK)
        in_e = isinstance(self.get_focus(), Gtk.Entry)
        if kv == Gdk.KEY_Escape:
            self.canvas.grab_focus() if in_e else self._act("cancel")
            return True
        if ct and not in_e:
            if kv in (Gdk.KEY_z, Gdk.KEY_Z):
                self.step_hist(not sh)
                return True
            if kv in (Gdk.KEY_y, Gdk.KEY_Y):
                self.step_hist(False)
                return True
            if kv in (Gdk.KEY_s, Gdk.KEY_S):
                self._commit("apply")
                return True
        return False

    def _emit(self, line):
        try:
            sys.stdout.write(line + "\n")
            sys.stdout.flush()
        except BrokenPipeError:
            self._shutdown()
        except Exception:
            pass

    def _emit_closed(self):
        if not self._closed:
            self._closed = True
            self._emit('("closed")')

    def _setup_ipc(self):
        try:
            self._fd = sys.stdin.fileno()
            os.set_blocking(self._fd, False)
            self._watch = GLib.io_add_watch(self._fd, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, self._on_stdin)
            GLib.idle_add(lambda: (self._read_stdin() and False))
        except Exception as exc:
            self.status(f"Connection warning: {exc}", "warn")

    def _read_stdin(self):
        if self._fd is None:
            return False
        eof = False
        while True:
            try:
                raw = os.read(self._fd, 65536)
                if not raw:
                    eof = True
                    break
                self._buf += self._dec.decode(raw, final=False)
            except BlockingIOError:
                break
            except OSError as exc:
                if exc.errno in (errno.EAGAIN, errno.EWOULDBLOCK):
                    break
                eof = True
                break
        if eof:
            self._buf += self._dec.decode(b"", final=True)
        while "\n" in self._buf:
            ln, self._buf = self._buf.split("\n", 1)
            if ln.strip():
                self._handle_ipc(ln.strip())
        return not eof

    def _on_stdin(self, _fd, cond):
        if not self._read_stdin() or (cond & (GLib.IO_HUP | GLib.IO_ERR)):
            if self._buf.strip():
                t, self._buf = self._buf.strip(), ""
                self._handle_ipc(t)
            self._shutdown()
            return False
        return True

    def _handle_ipc(self, line):
        try:
            msg = json.loads(line)
        except Exception as exc:
            return self.status(f"Communication error with Virtuoso: {exc}", "err")
        if not isinstance(msg, dict):
            return
        cmd = msg.get("cmd", "")
        if cmd == "load_inst":
            if "theme" in msg:
                self.apply_theme(msg.get("theme"))
            self._load_state(
                msg.get("instance") or {},
                msg.get("points") or [],
                msg.get("modifiers") or {},
                msg.get("maxPairs", 50),
                kind=msg.get("kind", "vpwl"),
                file_name=msg.get("fileName", ""),
                file_as_var=bool(msg.get("fileAsVar", False)),
                cwd=msg.get("cwd", ""),
                default_file=msg.get("defaultFile", ""),
            )
            if "pos" in msg:
                self._apply_outer_pos(msg.get("pos"))
            if not self._shown:
                self._ensure_shown()
            else:
                self.present()
        elif cmd == "set_theme":
            self.apply_theme(msg.get("theme"))
        elif cmd == "status":
            ok = bool(msg.get("ok", True))
            self.status(str(msg.get("message", "")) or ("OK" if ok else "Failed"), "ok" if ok else "err")
            if ok and str(msg.get("action", "")) in ("ok", "ok_file"):
                self._emit_closed()
                self._shutdown()
        elif cmd == "raise":
            if "pos" in msg:
                self._apply_outer_pos(msg.get("pos"))
            if not self._shown:
                self._ensure_shown()
            else:
                self.present()
        elif cmd == "close":
            self._emit_closed()
            self._shutdown()

    def _shutdown(self):
        if self._show_timer is not None:
            try:
                GLib.source_remove(self._show_timer)
            except Exception:
                pass
            self._show_timer = None
        if self._watch is not None:
            try:
                GLib.source_remove(self._watch)
            except Exception:
                pass
            self._watch = None
        if hasattr(self, "help") and self.help is not None:
            self.help.destroy()
        self.destroy()
        if Gtk.main_level() > 0:
            Gtk.main_quit()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--demo", action="store_true")
    p.add_argument("--kind", choices=("vpwl", "vpwlf"), default="vpwl")
    p.add_argument("--file", default=None)
    p.add_argument("--scenario", choices=("standard", "overlays", "blank", "broken", "xo", "xo60", "reltime", "nrc"), default="standard")
    p.add_argument("--preset", choices=tuple(PRESET_BY_KEY.keys()), default=None)
    p.add_argument("--expanded", action="store_true")
    p.add_argument("--theme", default="dark")
    a, _ = p.parse_known_args()
    VPWLEditorWindow(demo=a.demo, scenario=a.scenario, expanded=a.expanded, theme=norm_theme(a.theme), preset=a.preset, kind=a.kind, file_path=a.file)
    Gtk.main()


if __name__ == "__main__":
    main()
