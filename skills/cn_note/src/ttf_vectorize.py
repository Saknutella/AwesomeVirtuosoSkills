#!/usr/bin/env python3
"""ttf_vectorize.py -- External TTF/OTF/TTC vector glyph compiler & IPC renderer for cnfont_v2.

Extracts normalized 1000-UPM integer em-space geometry (baseline y=0, em=1000)
from any external TrueType / OpenType / TTC font for pre-IC25.1 Virtuoso
`geCreateHilightSet` rendering in two styles:
  - stroke : M5 single-stroke skeleton polylines (drawn via geAddHilightPath)
  - solid  : M1 solid horizontal-strip / vertical-merged boxes (drawn via geAddHilightPolygon)

Usage:
  # Build offline .vdat cache(s)
  python3 tools/ttf_vectorize.py --build --font /path/to/Font.ttf --font-key sarasa-regular --style both

  # Verify .vdat cache(s) (balanced S-exp, geometry integrity, optional SKILL lineread timing)
  python3 tools/ttf_vectorize.py --verify --cache cache/sarasa-regular_stroke.vdat --cache cache/sarasa-regular_solid.vdat

  # On-demand IPC render (prints ONE SKILL S-expression to stdout)
  python3 tools/ttf_vectorize.py --ipc-render --font /path/to/Font.ttf [--ttc-index 0] --style stroke --cps 20013,32321,65
"""

import argparse
import math
import multiprocessing
import os
import subprocess
import sys
import time
from typing import Dict, List, Optional, Sequence, Set, Tuple

import numpy as np
from fontTools.ttLib import TTCollection, TTFont
from PIL import Image, ImageDraw, ImageFont

UPM_NORM = 1000

# M5 Skeleton (stroke) parameters proven in #29 / #33
SKELETON_PX = 48
SKELETON_THRESH = 128
SKELETON_RDP_EPS = 28.0

# M1 Poly (solid) parameters proven in #29 / #33
SOLID_PX = 24
SOLID_SS = 8
SOLID_MEAN_THRESH = 0.42 * 255.0

# Canonical / compatibility Unicode fallback aliases used ONLY when a codepoint
# is absent from the source font cmap.
UNICODE_FALLBACK_ALIASES: Dict[int, int] = {
    0x03BC: 0x00B5,  # GREEK SMALL LETTER MU <-> MICRO SIGN
    0x00B5: 0x03BC,
    0x03A9: 0x2126,  # GREEK CAPITAL LETTER OMEGA <-> OHM SIGN
    0x2126: 0x03A9,
}

# Engineering, Greek, math, and typographic symbols.
EXTRA_SYMBOLS = (
    "\u00b1\u00d7\u00f7\u00b0\u03bc\u00b5\u03a9\u2126"
    "\u03b1\u03b2\u03b3\u03b4\u03b5\u03b7\u03b8\u03bb\u03bc\u03c0\u03c1\u03c3\u03c4\u03c6\u03c9"
    "\u0394\u03a3\u03a6\u03a8\u03a9"
    "\u2264\u2265\u2260\u2248\u221e\u221a\u222b\u2202\u2212"
    "\u2192\u2190\u2191\u2193\u2194\u21d2\u21d4"
    "\u2103\u00b7\u2022\u2014\u2013\u2026\u2018\u2019\u201c\u201d"
)

# Common IC / EDA Level-2 & domain characters (in addition to GB2312 Level-1).
IC_EDA_EXTRA_CHARS = (
    "耦栅漏源衬阈谐噪偏置馈阻容感压流频相幅增益带宽功耗摆率漂移温补偿校准"
    "锁环振荡滤波放大比较采样保持量化编码译时钟复位使能差分共模单端输入出"
    "电路原理图注释参数仿真测试模块顶层子芯片引脚焊盘静态瞬交直脉冲梯形"
    "斜坡阶跃正弦方三角锯齿阱沟鳍硅锗氮氧铝铜钨钛"
)

SPACE_CODEPOINTS: Set[int] = {
    0x0020,  # SPACE
    0x00A0,  # NO-BREAK SPACE
    0x3000,  # IDEOGRAPHIC SPACE
}

SPOT_CHECK_CHARS: Tuple[str, ...] = (
    "中", "文", "电", "路", "管", "理", "耦", "栅", "A", "0", "g", "Ω", "μ", "，", "。"
)


def default_root_dir() -> str:
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def skill_escape_str(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


def build_gb2312_level1() -> Set[int]:
    """Return all 3,755 GB2312 Level-1 Simplified Chinese codepoints (0xB0..0xD7)."""
    cps: Set[int] = set()
    for hi in range(0xB0, 0xD8):
        for lo in range(0xA1, 0xFF):
            try:
                ch = bytes((hi, lo)).decode("gb2312")
                if len(ch) == 1:
                    cps.add(ord(ch))
            except UnicodeDecodeError:
                pass
    return cps


def build_gb2312_all() -> Set[int]:
    """Return all 6,763 GB2312 Level-1 + Level-2 Simplified Chinese codepoints."""
    cps: Set[int] = set()
    for hi in range(0xB0, 0xF8):
        for lo in range(0xA1, 0xFF):
            try:
                ch = bytes((hi, lo)).decode("gb2312")
                if len(ch) == 1:
                    cps.add(ord(ch))
            except UnicodeDecodeError:
                pass
    return cps


def build_charset(mode: str = "default", extra_text: str = "") -> List[int]:
    """Build sorted Unicode codepoints for offline cache generation."""
    cps: Set[int] = set()
    # Printable ASCII (0x20..0x7E)
    cps.update(range(0x20, 0x7F))

    if mode != "ascii":
        # CJK Symbols and Punctuation (0x3000..0x303F)
        cps.update(range(0x3000, 0x3040))
        # Fullwidth ASCII & Punctuation (0xFF01..0xFF5E)
        cps.update(range(0xFF01, 0xFF5F))
        # Engineering / Greek / Math / Typographic symbols
        for ch in EXTRA_SYMBOLS:
            cps.add(ord(ch))
        if mode == "gb2312-all":
            cps.update(build_gb2312_all())
        else:
            # Default: GB2312 Level-1 (3,755 chars) + IC/EDA domain chars
            cps.update(build_gb2312_level1())
        for ch in IC_EDA_EXTRA_CHARS:
            cps.add(ord(ch))

    for ch in extra_text:
        cps.add(ord(ch))

    return sorted(cps)


def load_ttfont(font_path: str, ttc_index: int = 0) -> TTFont:
    """Load TTF/OTF or specific face index of a TTC lazily."""
    if font_path.lower().endswith(".ttc"):
        ttc = TTCollection(font_path, lazy=True)
        if ttc_index < 0 or ttc_index >= len(ttc.fonts):
            raise IndexError(
                "ttc_index %d out of range for %s (0..%d)"
                % (ttc_index, font_path, len(ttc.fonts) - 1)
            )
        return ttc.fonts[ttc_index]
    return TTFont(font_path, lazy=True)


# ---------------------------------------------------------------------------
# M5 Skeleton: Zhang-Suen thinning + L-corner LUT pruning + graph + RDP
# ---------------------------------------------------------------------------

def _build_l_prune_lut() -> List[bool]:
    """Precompute 256-entry LUT for 3x3 L-corner pruning.

    Bit order (clockwise from North):
      0: N  (-1,  0)
      1: NE (-1,  1)
      2: E  ( 0,  1)
      3: SE ( 1,  1)
      4: S  ( 1,  0)
      5: SW ( 1, -1)
      6: W  ( 0, -1)
      7: NW (-1, -1)

    A pixel is prunable iff:
      1) At least one orthogonal 4-neighbor pair (N&E, E&S, S&W, W&N) is present
         (forming an L-corner that bridges diagonally), AND
      2) Removing the center leaves its active 8-neighbors in exactly ONE
         8-connected component (preserving topology).
    """
    coords = [
        (-1, 0), (-1, 1), (0, 1), (1, 1),
        (1, 0), (1, -1), (0, -1), (-1, -1),
    ]
    lut = [False] * 256
    for mask in range(256):
        # Preserve 3-way T-junctions and 4-way + crossings; prune only true 2-nbr L-corners.
        c4 = bool(mask & 1) + bool(mask & 4) + bool(mask & 16) + bool(mask & 64)
        if c4 != 2:
            continue
        has_l = (
            ((mask & 1) and (mask & 4))
            or ((mask & 4) and (mask & 16))
            or ((mask & 16) and (mask & 64))
            or ((mask & 64) and (mask & 1))
        )
        if not has_l:
            continue
        active = [coords[b] for b in range(8) if (mask & (1 << b))]
        # BFS over active neighbors using 8-connectivity within the 3x3 ring.
        visited = {active[0]}
        queue = [active[0]]
        while queue:
            r, c = queue.pop()
            for nr, nc in active:
                if (nr, nc) not in visited and abs(nr - r) <= 1 and abs(nc - c) <= 1:
                    visited.add((nr, nc))
                    queue.append((nr, nc))
        if len(visited) == len(active):
            lut[mask] = True
    return lut


L_PRUNE_LUT: List[bool] = _build_l_prune_lut()


def zhang_suen_thin(binary: np.ndarray) -> np.ndarray:
    """Vectorized Zhang-Suen morphological thinning on a binary 0/1 uint8 array."""
    img = np.pad(binary.astype(np.uint8), 1, mode="constant", constant_values=0)
    while True:
        changed = False
        for step in (0, 1):
            p1 = img[1:-1, 1:-1]
            p2 = img[0:-2, 1:-1]
            p3 = img[0:-2, 2:]
            p4 = img[1:-1, 2:]
            p5 = img[2:, 2:]
            p6 = img[2:, 1:-1]
            p7 = img[2:, 0:-2]
            p8 = img[1:-1, 0:-2]
            p9 = img[0:-2, 0:-2]

            nb = p2 + p3 + p4 + p5 + p6 + p7 + p8 + p9
            t = (
                ((p2 == 0) & (p3 == 1)).astype(np.uint8)
                + ((p3 == 0) & (p4 == 1)).astype(np.uint8)
                + ((p4 == 0) & (p5 == 1)).astype(np.uint8)
                + ((p5 == 0) & (p6 == 1)).astype(np.uint8)
                + ((p6 == 0) & (p7 == 1)).astype(np.uint8)
                + ((p7 == 0) & (p8 == 1)).astype(np.uint8)
                + ((p8 == 0) & (p9 == 1)).astype(np.uint8)
                + ((p9 == 0) & (p2 == 1)).astype(np.uint8)
            )
            if step == 0:
                cond = (
                    (p1 == 1)
                    & (nb >= 2)
                    & (nb <= 6)
                    & (t == 1)
                    & ((p2 & p4 & p6) == 0)
                    & ((p4 & p6 & p8) == 0)
                )
            else:
                cond = (
                    (p1 == 1)
                    & (nb >= 2)
                    & (nb <= 6)
                    & (t == 1)
                    & ((p2 & p4 & p8) == 0)
                    & ((p2 & p6 & p8) == 0)
                )
            if np.any(cond):
                p1[cond] = 0
                changed = True
        if not changed:
            break
    return img[1:-1, 1:-1]


def prune_l_corners(skel: np.ndarray) -> np.ndarray:
    """Sequentially remove redundant L-corner pixels while preserving 8-connectivity."""
    grid = np.pad(skel.astype(np.uint8), 1, mode="constant", constant_values=0)
    lut = L_PRUNE_LUT
    rs, cs = np.nonzero(grid)
    pts = list(zip(rs.tolist(), cs.tolist()))
    while True:
        removed = False
        next_pts: List[Tuple[int, int]] = []
        for r, c in pts:
            if not grid[r, c]:
                continue
            mask = (
                (int(grid[r - 1, c]) << 0)
                | (int(grid[r - 1, c + 1]) << 1)
                | (int(grid[r, c + 1]) << 2)
                | (int(grid[r + 1, c + 1]) << 3)
                | (int(grid[r + 1, c]) << 4)
                | (int(grid[r + 1, c - 1]) << 5)
                | (int(grid[r, c - 1]) << 6)
                | (int(grid[r - 1, c - 1]) << 7)
            )
            if lut[mask]:
                grid[r, c] = 0
                removed = True
            else:
                next_pts.append((r, c))
        pts = next_pts
        if not removed:
            break
    return grid[1:-1, 1:-1]


def trace_skeleton_chains(skel: np.ndarray) -> List[List[Tuple[int, int]]]:
    """Convert thinned skeleton mask to maximal open chains and closed loops."""
    rs, cs = np.nonzero(skel)
    if len(rs) == 0:
        return []

    nodes: Set[Tuple[int, int]] = set(zip(rs.tolist(), cs.tolist()))
    adj: Dict[Tuple[int, int], List[Tuple[int, int]]] = {p: [] for p in nodes}

    # Build planar graph: all 4-neighbors + diagonal only if neither shared 4-neighbor exists.
    for r, c in nodes:
        nbs = adj[(r, c)]
        for dr, dc in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            q = (r + dr, c + dc)
            if q in nodes:
                nbs.append(q)
        for dr, dc in ((-1, -1), (-1, 1), (1, -1), (1, 1)):
            q = (r + dr, c + dc)
            if q in nodes and (r + dr, c) not in nodes and (r, c + dc) not in nodes:
                nbs.append(q)
        nbs.sort()

    visited_edges: Set[Tuple[Tuple[int, int], Tuple[int, int]]] = set()

    def edge_key(a: Tuple[int, int], b: Tuple[int, int]) -> Tuple[Tuple[int, int], Tuple[int, int]]:
        return (a, b) if a < b else (b, a)

    chains: List[List[Tuple[int, int]]] = []
    sorted_nodes = sorted(nodes)

    # 1. Isolated single pixels (deg == 0, e.g. tiny thinned dot).
    for u in sorted_nodes:
        if len(adj[u]) == 0:
            chains.append([u])

    # 2. Maximal chains anchored at non-degree-2 nodes (endpoints & junctions).
    for u in sorted_nodes:
        if len(adj[u]) == 2 or len(adj[u]) == 0:
            continue
        for v in adj[u]:
            ek = edge_key(u, v)
            if ek in visited_edges:
                continue
            visited_edges.add(ek)
            chain = [u, v]
            prev, cur = u, v
            while len(adj[cur]) == 2:
                n0, n1 = adj[cur]
                nxt = n1 if n0 == prev else n0
                ek2 = edge_key(cur, nxt)
                if ek2 in visited_edges:
                    break
                visited_edges.add(ek2)
                chain.append(nxt)
                prev, cur = cur, nxt
                if cur == u:
                    break
            chains.append(chain)

    # 3. Pure closed loops (all nodes have deg == 2).
    for u in sorted_nodes:
        if len(adj[u]) != 2:
            continue
        for v in adj[u]:
            ek = edge_key(u, v)
            if ek in visited_edges:
                continue
            visited_edges.add(ek)
            chain = [u, v]
            prev, cur = u, v
            while True:
                n0, n1 = adj[cur]
                nxt = n1 if n0 == prev else n0
                ek2 = edge_key(cur, nxt)
                if ek2 in visited_edges:
                    break
                visited_edges.add(ek2)
                chain.append(nxt)
                prev, cur = cur, nxt
                if cur == u:
                    break
            chains.append(chain)

    return chains


def _rdp_open(pts: Sequence[Tuple[int, int]], eps_sq: float) -> List[Tuple[int, int]]:
    """Iterative Ramer-Douglas-Peucker simplification for an open polyline."""
    n = len(pts)
    if n <= 2:
        return list(pts)
    keep = [False] * n
    keep[0] = True
    keep[-1] = True
    stack: List[Tuple[int, int]] = [(0, n - 1)]

    while stack:
        s, e = stack.pop()
        if e - s <= 1:
            continue
        x1, y1 = pts[s]
        x2, y2 = pts[e]
        dx = x2 - x1
        dy = y2 - y1
        seg_len_sq = float(dx * dx + dy * dy)

        best_d2 = -1.0
        best_i = -1
        for i in range(s + 1, e):
            px, py = pts[i]
            if seg_len_sq == 0.0:
                d2 = float((px - x1) * (px - x1) + (py - y1) * (py - y1))
            else:
                cross = float(dx * (py - y1) - dy * (px - x1))
                d2 = (cross * cross) / seg_len_sq
            if d2 > best_d2:
                best_d2 = d2
                best_i = i

        if best_i != -1 and best_d2 > eps_sq:
            keep[best_i] = True
            stack.append((s, best_i))
            stack.append((best_i, e))

    return [pts[i] for i in range(n) if keep[i]]


def simplify_polyline(pts: Sequence[Tuple[int, int]], eps: float = SKELETON_RDP_EPS) -> List[Tuple[int, int]]:
    """Simplify open chain or closed loop via RDP while preserving closed loops."""
    if len(pts) <= 2:
        return list(pts)
    eps_sq = eps * eps
    if pts[0] == pts[-1] and len(pts) >= 4:
        # Split closed loop at vertex farthest from start so loop never collapses.
        x0, y0 = pts[0]
        best_i = 1
        best_d2 = -1
        for i in range(1, len(pts) - 1):
            dx = pts[i][0] - x0
            dy = pts[i][1] - y0
            d2 = dx * dx + dy * dy
            if d2 > best_d2:
                best_d2 = d2
                best_i = i
        left = _rdp_open(pts[: best_i + 1], eps_sq)
        right = _rdp_open(pts[best_i:], eps_sq)
        return left[:-1] + right
    return _rdp_open(pts, eps_sq)


# ---------------------------------------------------------------------------
# Vectorizer Class
# ---------------------------------------------------------------------------

class TTFVectorizer:
    """Cached font vectorizer supporting both `stroke` (M5) and `solid` (M1)."""

    def __init__(self, font_path: str, ttc_index: int = 0) -> None:
        if not os.path.isfile(font_path):
            raise FileNotFoundError("Font file not found: %s" % font_path)
        self.font_path = font_path
        self.ttc_index = int(ttc_index)
        self.ttfont = load_ttfont(font_path, self.ttc_index)

        self.tt_upm = int(self.ttfont["head"].unitsPerEm)
        hhea = self.ttfont["hhea"]
        self.ascent = int(round(hhea.ascent * float(UPM_NORM) / self.tt_upm))
        self.descent = int(round(hhea.descent * float(UPM_NORM) / self.tt_upm))
        self.line_height = UPM_NORM

        self.cmap: Dict[int, str] = self.ttfont.getBestCmap() or {}
        self.hmtx = self.ttfont["hmtx"]

        space_gn = self.cmap.get(0x20)
        if space_gn is not None:
            raw_sp = int(round(self.hmtx[space_gn][0] * float(UPM_NORM) / self.tt_upm))
            self.space_adv = raw_sp if raw_sp > 0 else 500
        else:
            self.space_adv = 500

        # Lazy-loaded cached PIL ImageFont objects (one per style).
        self._pil_stroke: Optional[ImageFont.FreeTypeFont] = None
        self._pil_solid: Optional[ImageFont.FreeTypeFont] = None

    def close(self) -> None:
        try:
            self.ttfont.close()
        except Exception:
            pass

    def _get_stroke_font(self) -> ImageFont.FreeTypeFont:
        if self._pil_stroke is None:
            self._pil_stroke = ImageFont.truetype(
                self.font_path, SKELETON_PX, index=self.ttc_index
            )
        return self._pil_stroke

    def _get_solid_font(self) -> ImageFont.FreeTypeFont:
        if self._pil_solid is None:
            self._pil_solid = ImageFont.truetype(
                self.font_path, SOLID_PX * SOLID_SS, index=self.ttc_index
            )
        return self._pil_solid

    def meta_dict(self, font_key: Optional[str] = None, style: Optional[str] = None) -> Dict[str, object]:
        d: Dict[str, object] = {}
        if font_key is not None:
            d["fontKey"] = font_key
        if style is not None:
            d["style"] = style
        d["upm"] = UPM_NORM
        d["ascent"] = self.ascent
        d["descent"] = self.descent
        d["lineHeight"] = self.line_height
        d["spaceAdv"] = self.space_adv
        if font_key is not None:
            d["source"] = self.font_path
        return d

    def resolve_codepoint(self, cp: int) -> Tuple[Optional[int], Optional[str]]:
        gname = self.cmap.get(cp)
        if gname is not None:
            return cp, gname
        alias = UNICODE_FALLBACK_ALIASES.get(cp)
        if alias is not None:
            gname = self.cmap.get(alias)
            if gname is not None:
                return alias, gname
        return None, None

    def _advance_em(self, gname: str) -> int:
        raw = self.hmtx[gname][0]
        if raw <= 0:
            return 0
        return max(1, int(round(raw * float(UPM_NORM) / self.tt_upm)))

    def vectorize_stroke(self, cp: int) -> Optional[Tuple[int, int, Optional[List[List[Tuple[int, int]]]]]]:
        """Extract M5 Skeleton single-stroke polylines in 1000-UPM integer coords."""
        if cp < 0 or cp > 0x10FFFF:
            return None
        render_cp, gname = self.resolve_codepoint(cp)
        if render_cp is None or gname is None:
            return None

        adv = self._advance_em(gname)
        if adv <= 0:
            return None
        if cp in SPACE_CODEPOINTS:
            return (cp, adv, None)

        pf = self._get_stroke_font()
        ch = chr(render_cp)
        bbox = pf.getbbox(ch, anchor="ls")
        if bbox is None:
            return (cp, adv, None)

        bx0, by0, bx1, by1 = bbox
        scale = float(UPM_NORM) / float(SKELETON_PX)
        pad = 8
        asc_px = int(round(self.ascent * float(SKELETON_PX) / float(UPM_NORM)))
        desc_px = int(round(self.descent * float(SKELETON_PX) / float(UPM_NORM)))
        adv_px = int(math.ceil(adv * float(SKELETON_PX) / float(UPM_NORM)))

        base_x = max(pad, -bx0 + pad)
        base_y = max(asc_px + pad, -by0 + pad)
        img_w = max(base_x + bx1 + pad, base_x + adv_px + pad, SKELETON_PX + 2 * pad)
        img_h = max(base_y + by1 + pad, base_y + max(0, -desc_px) + pad, SKELETON_PX + 2 * pad)

        img = Image.new("L", (img_w, img_h), 0)
        ImageDraw.Draw(img).text((base_x, base_y), ch, fill=255, font=pf, anchor="ls")
        arr = np.asarray(img)
        binary = (arr >= SKELETON_THRESH).astype(np.uint8)

        rs, cs = np.nonzero(binary)
        if len(rs) == 0:
            return (cp, adv, None)

        # Crop tightly around ink (+2px zero border) to accelerate thinning.
        r0 = max(0, int(rs.min()) - 2)
        r1 = min(img_h, int(rs.max()) + 3)
        c0 = max(0, int(cs.min()) - 2)
        c1 = min(img_w, int(cs.max()) + 3)
        crop = binary[r0:r1, c0:c1]

        skel = zhang_suen_thin(crop)
        skel = prune_l_corners(skel)
        raw_chains = trace_skeleton_chains(skel)
        if not raw_chains:
            # Fallback for sub-pixel glyph that thinned completely: emit bbox center tick.
            cx = int(round(((int(cs.min()) + int(cs.max())) * 0.5 - base_x) * scale))
            cy = int(round((base_y - (int(rs.min()) + int(rs.max())) * 0.5) * scale))
            return (cp, adv, [[(cx - 12, cy), (cx + 12, cy)]])

        polylines: List[List[Tuple[int, int]]] = []
        tick_half = max(10, int(round(0.5 * scale)))
        for ch_pts in raw_chains:
            if len(ch_pts) == 1:
                lr, lc = ch_pts[0]
                x = int(round((c0 + lc - base_x) * scale))
                y = int(round((base_y - (r0 + lr)) * scale))
                polylines.append([(x - tick_half, y), (x + tick_half, y)])
                continue

            scaled = [
                (
                    int(round((c0 + lc - base_x) * scale)),
                    int(round((base_y - (r0 + lr)) * scale)),
                )
                for (lr, lc) in ch_pts
            ]
            # Deduplicate consecutive identical integer coords before RDP.
            dedup: List[Tuple[int, int]] = [scaled[0]]
            for pt in scaled[1:]:
                if pt != dedup[-1]:
                    dedup.append(pt)
            if len(dedup) == 1:
                x, y = dedup[0]
                polylines.append([(x - tick_half, y), (x + tick_half, y)])
                continue

            simp = simplify_polyline(dedup, SKELETON_RDP_EPS)
            if len(simp) >= 2:
                polylines.append(simp)

        if not polylines:
            return (cp, adv, None)
        return (cp, adv, polylines)

    def vectorize_solid(self, cp: int) -> Optional[Tuple[int, int, Optional[List[Tuple[int, int, int, int]]]]]:
        """Extract M1 Poly solid merged boxes (x0 y0 x1 y1) in 1000-UPM integer coords."""
        if cp < 0 or cp > 0x10FFFF:
            return None
        render_cp, gname = self.resolve_codepoint(cp)
        if render_cp is None or gname is None:
            return None

        adv = self._advance_em(gname)
        if adv <= 0:
            return None
        if cp in SPACE_CODEPOINTS:
            return (cp, adv, None)

        pf = self._get_solid_font()
        ch = chr(render_cp)
        bbox = pf.getbbox(ch, anchor="ls")
        if bbox is None:
            return (cp, adv, None)

        S = SOLID_SS
        bx0, by0, bx1, by1 = bbox
        x_lo = min(0, int(math.floor(bx0 / float(S))))
        x_hi = max(x_lo + 1, int(math.ceil(bx1 / float(S))))
        y_lo = int(math.floor(-by1 / float(S)))
        y_hi = max(y_lo + 1, int(math.ceil(-by0 / float(S))))

        pad = 2 * S
        ox = pad - x_lo * S
        oy = pad + y_hi * S
        W = ox + x_hi * S + pad
        H = oy - y_lo * S + pad

        img = Image.new("L", (W, H), 0)
        ImageDraw.Draw(img).text((ox, oy), ch, fill=255, font=pf, anchor="ls")

        nrows = y_hi - y_lo
        ncols = x_hi - x_lo
        arr = np.asarray(img)[oy - y_hi * S : oy - y_lo * S, ox + x_lo * S : ox + x_hi * S]
        block_mean = arr.reshape(nrows, S, ncols, S).mean(axis=(1, 3))
        grid = (block_mean >= SOLID_MEAN_THRESH)[::-1]  # row 0 = y_lo (bottom)

        if not np.any(grid):
            # Preserve ultra-tiny punctuation if pixel inked but below 0.42 mean.
            mx = float(block_mean.max())
            if mx > 0.0:
                grid = (block_mean >= mx * 0.5)[::-1]
            else:
                return (cp, adv, None)

        # Horizontal run extraction + vertical identical-span merging.
        raw_boxes: List[Tuple[int, int, int, int]] = []
        active: Dict[Tuple[int, int], int] = {}

        for r_idx in range(nrows):
            j = y_lo + r_idx
            row = grid[r_idx]
            cur_runs: Set[Tuple[int, int]] = set()
            c = 0
            while c < ncols:
                if row[c]:
                    start = c
                    while c < ncols and row[c]:
                        c += 1
                    cur_runs.add((x_lo + start, x_lo + c))
                else:
                    c += 1

            for span in list(active.keys()):
                if span not in cur_runs:
                    j0 = active.pop(span)
                    raw_boxes.append((span[0], j0, span[1], j))
            for span in cur_runs:
                if span not in active:
                    active[span] = j

        for span, j0 in active.items():
            raw_boxes.append((span[0], j0, span[1], y_hi))

        scale = float(UPM_NORM) / float(SOLID_PX)
        boxes: List[Tuple[int, int, int, int]] = []
        for i0, j0, i1, j1 in raw_boxes:
            x0 = int(round(i0 * scale))
            y0 = int(round(j0 * scale))
            x1 = int(round(i1 * scale))
            y1 = int(round(j1 * scale))
            if x1 > x0 and y1 > y0:
                boxes.append((x0, y0, x1, y1))

        if not boxes:
            return (cp, adv, None)
        boxes.sort(key=lambda b: (b[1], b[0], b[3], b[2]))
        return (cp, adv, boxes)

    def vectorize(self, cp: int, style: str):
        if style == "stroke":
            return self.vectorize_stroke(cp)
        if style == "solid":
            return self.vectorize_solid(cp)
        raise ValueError("Unsupported style: %r (expected 'stroke' or 'solid')" % style)


# ---------------------------------------------------------------------------
# Multiprocessing worker for fast offline cache builds
# ---------------------------------------------------------------------------

_WORKER_VEC: Optional[TTFVectorizer] = None


def _worker_init(font_path: str, ttc_index: int) -> None:
    global _WORKER_VEC
    _WORKER_VEC = TTFVectorizer(font_path, ttc_index)


def _worker_chunk(args: Tuple[str, List[int]]) -> List[tuple]:
    style, cps = args
    assert _WORKER_VEC is not None
    out: List[tuple] = []
    for cp in cps:
        rec = _WORKER_VEC.vectorize(cp, style)
        if rec is not None:
            out.append(rec)
    return out


# ---------------------------------------------------------------------------
# S-expression formatting, atomic .vdat writer, and strict parser / verifier
# ---------------------------------------------------------------------------

def format_stroke_glyph(rec: Tuple[int, int, Optional[List[List[Tuple[int, int]]]]]) -> str:
    cp, adv, polylines = rec
    if not polylines:
        return "(%d %d nil)" % (cp, adv)
    pl_strs = [
        "(" + " ".join("(%d %d)" % (x, y) for (x, y) in pl) + ")"
        for pl in polylines
    ]
    return "(%d %d (%s))" % (cp, adv, " ".join(pl_strs))


def format_solid_glyph(rec: Tuple[int, int, Optional[List[Tuple[int, int, int, int]]]]) -> str:
    cp, adv, boxes = rec
    if not boxes:
        return "(%d %d nil)" % (cp, adv)
    bx_strs = ["(%d %d %d %d)" % b for b in boxes]
    return "(%d %d (%s))" % (cp, adv, " ".join(bx_strs))


def format_glyph(rec: tuple, style: str) -> str:
    return format_stroke_glyph(rec) if style == "stroke" else format_solid_glyph(rec)


def format_meta_sexp(meta: Dict[str, object]) -> str:
    parts = ["meta"]
    for key in ("fontKey", "style", "upm", "ascent", "descent", "lineHeight", "spaceAdv", "source"):
        if key not in meta:
            continue
        val = meta[key]
        if isinstance(val, str):
            parts.append('(%s "%s")' % (key, skill_escape_str(val)))
        else:
            parts.append("(%s %d)" % (key, int(val)))
    return "(" + " ".join(parts) + ")"


def write_vdat_file(out_path: str, meta: Dict[str, object], records: Sequence[tuple], style: str) -> int:
    out_dir = os.path.dirname(os.path.abspath(out_path))
    os.makedirs(out_dir, exist_ok=True)

    lines: List[str] = [
        "(" + format_meta_sexp(meta),
        " (glyphs",
    ]
    for rec in records:
        lines.append("  " + format_glyph(rec, style))
    lines.append(" ))")
    payload = "\n".join(lines) + "\n"

    tmp_path = "%s.tmp.%d" % (out_path, os.getpid())
    try:
        with open(tmp_path, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(payload)
        os.replace(tmp_path, out_path)
    except Exception:
        if os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass
        raise
    return len(payload.encode("utf-8"))


def build_cache(
    font_path: str,
    font_key: str,
    style: str,
    out_path: str,
    ttc_index: int = 0,
    charset_mode: str = "default",
    extra_text: str = "",
    workers: int = 4,
) -> Dict[str, object]:
    t0 = time.time()
    codepoints = build_charset(mode=charset_mode, extra_text=extra_text)

    vec = TTFVectorizer(font_path, ttc_index)
    try:
        meta = vec.meta_dict(font_key=font_key, style=style)
    finally:
        vec.close()

    raw_records: List[tuple] = []
    if workers > 1 and len(codepoints) >= 128:
        chunk_size = max(32, (len(codepoints) + workers * 4 - 1) // (workers * 4))
        chunks = [
            (style, codepoints[i : i + chunk_size])
            for i in range(0, len(codepoints), chunk_size)
        ]
        with multiprocessing.Pool(
            processes=workers,
            initializer=_worker_init,
            initargs=(font_path, ttc_index),
        ) as pool:
            for part in pool.imap(_worker_chunk, chunks):
                raw_records.extend(part)
    else:
        v = TTFVectorizer(font_path, ttc_index)
        try:
            for cp in codepoints:
                rec = v.vectorize(cp, style)
                if rec is not None:
                    raw_records.append(rec)
        finally:
            v.close()

    records: List[tuple] = []
    skipped_empty = 0
    for rec in raw_records:
        cp, _, geom = rec
        if geom is None and cp not in SPACE_CODEPOINTS:
            skipped_empty += 1
            sys.stderr.write("[WARN] %s/%s: U+%04X rendered empty; omitting\n" % (font_key, style, cp))
            continue
        records.append(rec)

    records.sort(key=lambda r: r[0])
    byte_size = write_vdat_file(out_path, meta, records, style)
    elapsed = time.time() - t0

    return {
        "fontKey": font_key,
        "style": style,
        "out": out_path,
        "meta": meta,
        "glyph_count": len(records),
        "skipped_missing": len(codepoints) - len(raw_records),
        "skipped_empty": skipped_empty,
        "bytes": byte_size,
        "elapsed": elapsed,
    }


def parse_sexp(text: str):
    """Strict iterative S-expression parser supporting ints, symbols, strings, lists."""
    stack: List[list] = []
    root = None
    n = len(text)
    i = 0

    while i < n:
        ch = text[i]
        if ch in " \t\r\n":
            i += 1
            continue
        if ch == "(":
            lst: list = []
            if stack:
                stack[-1].append(lst)
            elif root is not None:
                raise ValueError("Multiple top-level S-expressions at offset %d" % i)
            stack.append(lst)
            i += 1
            continue
        if ch == ")":
            if not stack:
                raise ValueError("Unmatched ')' at offset %d" % i)
            finished = stack.pop()
            if not stack:
                root = finished
            i += 1
            continue
        if ch == '"':
            j = i + 1
            buf: List[str] = []
            closed = False
            while j < n:
                c = text[j]
                if c == "\\" and j + 1 < n:
                    buf.append(text[j + 1])
                    j += 2
                    continue
                if c == '"':
                    closed = True
                    j += 1
                    break
                buf.append(c)
                j += 1
            if not closed:
                raise ValueError("Unterminated string literal at offset %d" % i)
            atom = ("str", "".join(buf))
            if stack:
                stack[-1].append(atom)
            elif root is not None:
                raise ValueError("Unexpected trailing string at offset %d" % i)
            else:
                root = atom
            i = j
            continue

        j = i
        while j < n and text[j] not in ' \t\r\n()"':
            j += 1
        tok = text[i:j]
        if tok == "nil":
            atom = "nil"
        else:
            try:
                atom = int(tok, 10)
            except ValueError:
                atom = tok
        if stack:
            stack[-1].append(atom)
        elif root is not None:
            raise ValueError("Unexpected trailing token %r at offset %d" % (tok, i))
        else:
            root = atom
        i = j

    if stack:
        raise ValueError("Unclosed '(' (%d level(s))" % len(stack))
    if root is None:
        raise ValueError("Empty S-expression")
    return root


def _unwrap_str(v) -> Optional[str]:
    if isinstance(v, tuple) and len(v) == 2 and v[0] == "str":
        return v[1]
    return None


def measure_skill_lineread(vdat_path: str) -> Optional[Tuple[float, int]]:
    """If Cadence standalone SKILL binary exists, time real `lineread` on vdat_path."""
    candidates = [
        "/opt/eda/cadence/IC251/tools/dfII/bin/skill",
        "/opt/eda/cadence/IC261/tools/dfII/bin/skill",
    ]
    skill_bin = next((p for p in candidates if os.path.isfile(p)), None)
    if not skill_bin:
        return None

    esc = skill_escape_str(os.path.abspath(vdat_path))
    code = (
        'let( (mt p raw cnt)\n'
        '  mt = measureTime(\n'
        '    p = infile("%s")\n'
        '    raw = lineread(p)\n'
        '    close(p)\n'
        '  )\n'
        '  cnt = length(cdr(assoc(quote(glyphs) car(raw))))\n'
        '  printf("SKILL_BENCH wall=%%.4f glyphs=%%d\\n" nth(2 mt) cnt)\n'
        ')\n'
        'exit()\n' % esc
    )
    try:
        proc = subprocess.run(
            [skill_bin],
            input=code,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=30,
        )
    except Exception:
        return None
    for line in proc.stdout.splitlines():
        if "SKILL_BENCH" in line:
            parts = line.split()
            wall = None
            cnt = None
            for p in parts:
                if p.startswith("wall="):
                    wall = float(p.split("=", 1)[1])
                elif p.startswith("glyphs="):
                    cnt = int(p.split("=", 1)[1])
            if wall is not None and cnt is not None:
                return (wall, cnt)
    return None


def verify_vdat_file(vdat_path: str, run_skill_bench: bool = True) -> Tuple[bool, Dict[str, object]]:
    """Validate balanced S-exp, schema, coordinates, zero empty CJK, and SKILL lineread."""
    errors: List[str] = []
    if not os.path.isfile(vdat_path):
        return False, {"path": vdat_path, "errors": ["File does not exist"]}

    raw_bytes = os.path.getsize(vdat_path)
    with open(vdat_path, "r", encoding="utf-8") as fh:
        text = fh.read()

    try:
        sexp = parse_sexp(text)
    except ValueError as exc:
        return False, {"path": vdat_path, "bytes": raw_bytes, "errors": ["Parse error: %s" % exc]}

    if not isinstance(sexp, list) or len(sexp) != 2:
        return False, {"path": vdat_path, "bytes": raw_bytes, "errors": ["Top-level must be (meta glyphs)"]}

    meta_sec, glyphs_sec = sexp
    if not (isinstance(meta_sec, list) and len(meta_sec) >= 2 and meta_sec[0] == "meta"):
        errors.append("Invalid meta section")
    if not (isinstance(glyphs_sec, list) and len(glyphs_sec) >= 1 and glyphs_sec[0] == "glyphs"):
        errors.append("Invalid glyphs section")
    if errors:
        return False, {"path": vdat_path, "bytes": raw_bytes, "errors": errors}

    meta: Dict[str, object] = {}
    for item in meta_sec[1:]:
        if not (isinstance(item, list) and len(item) == 2 and isinstance(item[0], str)):
            errors.append("Malformed meta entry: %r" % (item,))
            continue
        k, v = item
        s = _unwrap_str(v)
        meta[k] = s if s is not None else v

    for k in ("fontKey", "style", "upm", "ascent", "descent", "lineHeight", "spaceAdv", "source"):
        if k not in meta:
            errors.append("Missing meta key: %s" % k)

    style = meta.get("style")
    if style not in ("stroke", "solid"):
        errors.append("Invalid meta.style: %r" % (style,))
    if meta.get("upm") != UPM_NORM:
        errors.append("Expected meta.upm=%d, got %r" % (UPM_NORM, meta.get("upm")))
    if not isinstance(meta.get("spaceAdv"), int) or meta["spaceAdv"] <= 0:
        errors.append("Invalid meta.spaceAdv: %r" % (meta.get("spaceAdv"),))

    glyph_map: Dict[int, Tuple[int, object]] = {}
    prev_cp = -1
    prim_counts_cjk: List[int] = []
    vert_counts_cjk: List[int] = []

    for idx, entry in enumerate(glyphs_sec[1:]):
        if not isinstance(entry, list) or len(entry) != 3:
            errors.append("Glyph #%d malformed (expected 3-tuple): %r" % (idx, entry))
            if len(errors) > 20:
                break
            continue
        cp, adv, geom = entry
        if not (isinstance(cp, int) and isinstance(adv, int)):
            errors.append("Glyph #%d non-integer cp/adv: %r" % (idx, entry[:2]))
            continue
        if cp <= prev_cp:
            errors.append("Codepoints not strictly ascending at U+%04X" % cp)
        prev_cp = cp
        if adv <= 0:
            errors.append("U+%04X has non-positive adv=%d" % (cp, adv))

        if geom == "nil":
            if cp not in SPACE_CODEPOINTS:
                errors.append("U+%04X unexpectedly has nil geometry" % cp)
            glyph_map[cp] = (adv, None)
        else:
            if not isinstance(geom, list) or len(geom) == 0:
                errors.append("U+%04X has empty/invalid geometry" % cp)
                continue
            if style == "stroke":
                vtot = 0
                for pl in geom:
                    if not isinstance(pl, list) or len(pl) < 2:
                        errors.append("U+%04X polyline has < 2 points: %r" % (cp, pl))
                        break
                    for pt in pl:
                        if not (isinstance(pt, list) and len(pt) == 2 and isinstance(pt[0], int) and isinstance(pt[1], int)):
                            errors.append("U+%04X malformed point: %r" % (cp, pt))
                            break
                    vtot += len(pl)
                if 0x4E00 <= cp <= 0x9FFF:
                    prim_counts_cjk.append(len(geom))
                    vert_counts_cjk.append(vtot)
            elif style == "solid":
                for bx in geom:
                    if not (
                        isinstance(bx, list)
                        and len(bx) == 4
                        and all(isinstance(v, int) for v in bx)
                        and bx[0] < bx[2]
                        and bx[1] < bx[3]
                    ):
                        errors.append("U+%04X invalid solid box: %r" % (cp, bx))
                        break
                if 0x4E00 <= cp <= 0x9FFF:
                    prim_counts_cjk.append(len(geom))
            glyph_map[cp] = (adv, geom)
        if len(errors) > 20:
            break

    gb1 = build_gb2312_level1()
    ascii_cnt = sum(1 for cp in glyph_map if 0x20 <= cp <= 0x7E)
    gb1_cnt = sum(1 for cp in glyph_map if cp in gb1)

    spot_results: List[str] = []
    for ch in SPOT_CHECK_CHARS:
        cp = ord(ch)
        if cp not in glyph_map:
            errors.append("Spot-check %r (U+%04X) missing" % (ch, cp))
            spot_results.append("%s:MISSING" % ch)
        else:
            adv, geom = glyph_map[cp]
            if not geom:
                errors.append("Spot-check %r (U+%04X) empty" % (ch, cp))
                spot_results.append("%s:EMPTY" % ch)
            else:
                spot_results.append("%s:OK(adv=%d,n=%d)" % (ch, adv, len(geom)))

    skill_bench = None
    if run_skill_bench and not errors:
        skill_bench = measure_skill_lineread(vdat_path)
        if skill_bench is not None and skill_bench[1] != len(glyph_map):
            errors.append(
                "SKILL lineread count %d != parsed %d" % (skill_bench[1], len(glyph_map))
            )

    ok = len(errors) == 0
    avg_prim = (sum(prim_counts_cjk) / float(len(prim_counts_cjk))) if prim_counts_cjk else 0.0
    avg_vert = (sum(vert_counts_cjk) / float(len(vert_counts_cjk))) if vert_counts_cjk else 0.0

    bench_str = (
        " | SKILL lineread=%.0fms" % (skill_bench[0] * 1000.0)
        if skill_bench is not None
        else ""
    )
    extra_stat = (
        "avg_polylines/CJK=%.1f avg_verts/CJK=%.1f" % (avg_prim, avg_vert)
        if style == "stroke"
        else "avg_boxes/CJK=%.1f" % avg_prim
    )
    print(
        "[%s] %s | style=%s glyphs=%d (ASCII=%d/95, GB2312-L1=%d/3755) | %.1f KB | %s%s"
        % (
            "PASS" if ok else "FAIL",
            os.path.basename(vdat_path),
            style,
            len(glyph_map),
            ascii_cnt,
            gb1_cnt,
            raw_bytes / 1024.0,
            extra_stat,
            bench_str,
        )
    )
    print(
        "       meta: fontKey=%s upm=%s asc=%s desc=%s lineH=%s spAdv=%s"
        % (
            meta.get("fontKey"),
            meta.get("upm"),
            meta.get("ascent"),
            meta.get("descent"),
            meta.get("lineHeight"),
            meta.get("spaceAdv"),
        )
    )
    print("       spot: %s" % "  ".join(spot_results))
    for e in errors[:20]:
        print("       ERROR: %s" % e)

    return ok, {
        "path": vdat_path,
        "bytes": raw_bytes,
        "meta": meta,
        "glyph_count": len(glyph_map),
        "ascii_count": ascii_cnt,
        "gb1_count": gb1_cnt,
        "avg_prims_cjk": avg_prim,
        "avg_verts_cjk": avg_vert,
        "skill_lineread_sec": skill_bench[0] if skill_bench else None,
        "errors": errors,
    }


def run_ipc_render(
    font_path: str,
    ttc_index: int,
    style: str,
    cp_csv: str,
) -> int:
    """Render requested codepoints on demand and print ONE SKILL S-expression to stdout."""
    if style not in ("stroke", "solid"):
        sys.stderr.write("Invalid style %r (expected 'stroke' or 'solid')\n" % style)
        return 2

    cps: List[int] = []
    seen: Set[int] = set()
    for part in cp_csv.split(","):
        tok = part.strip()
        if not tok:
            continue
        try:
            cp = int(tok, 0)
        except ValueError:
            sys.stderr.write("Invalid codepoint token: %r\n" % tok)
            return 2
        if 0 <= cp <= 0x10FFFF and cp not in seen:
            seen.add(cp)
            cps.append(cp)

    try:
        vec = TTFVectorizer(font_path, ttc_index)
    except Exception as exc:
        sys.stderr.write("Failed to load font %s (index %d): %s\n" % (font_path, ttc_index, exc))
        return 1

    records: List[tuple] = []
    try:
        meta = vec.meta_dict()
        for cp in cps:
            rec = vec.vectorize(cp, style)
            if rec is None:
                continue
            _, _, geom = rec
            if geom is None and cp not in SPACE_CODEPOINTS:
                continue
            records.append(rec)
    finally:
        vec.close()

    meta_s = format_meta_sexp(meta)
    if records:
        glyphs_s = "(glyphs " + " ".join(format_glyph(r, style) for r in records) + ")"
    else:
        glyphs_s = "(glyphs)"
    sys.stdout.write("(%s %s)\n" % (meta_s, glyphs_s))
    return 0


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Compile external TTF/OTF/TTC fonts into cnfont_v2 .vdat caches or render via IPC."
    )
    parser.add_argument(
        "--root",
        default=default_root_dir(),
        help="Path to cnfont_v2 root directory (default: parent of tools/)",
    )
    parser.add_argument(
        "--ipc-render",
        action="store_true",
        help="On-demand IPC render mode (prints ONE SKILL S-expression to stdout)",
    )
    parser.add_argument(
        "--build",
        action="store_true",
        help="Build offline .vdat cache file(s)",
    )
    parser.add_argument(
        "--verify",
        action="store_true",
        help="Verify generated .vdat cache file(s)",
    )
    parser.add_argument(
        "--font",
        default=os.path.expanduser("~/.local/share/fonts/SarasaUiSC-Regular.ttf"),
        help="Path to external .ttf/.otf/.ttc font file",
    )
    parser.add_argument(
        "--ttc-index",
        type=int,
        default=0,
        help="Face index inside .ttc font collection (default: 0)",
    )
    parser.add_argument(
        "--font-key",
        default="sarasa-regular",
        help="Logical font key for cache metadata & filename (default: sarasa-regular)",
    )
    parser.add_argument(
        "--style",
        choices=("stroke", "solid", "both"),
        default="both",
        help="Geometry style: stroke (M5 Skeleton), solid (M1 Poly), or both",
    )
    parser.add_argument(
        "--cps",
        default="",
        help="Comma-separated Unicode codepoints for --ipc-render",
    )
    parser.add_argument(
        "--out",
        default=None,
        help="Override output .vdat path (valid when building a single style)",
    )
    parser.add_argument(
        "--cache",
        action="append",
        default=[],
        help="Specific .vdat cache path(s) to check with --verify (repeatable)",
    )
    parser.add_argument(
        "--charset",
        choices=("default", "gb2312-all", "ascii"),
        default="default",
        help="Charset preset for --build (default: ASCII + punct + symbols + GB2312 L1 + IC/EDA L2)",
    )
    parser.add_argument(
        "--extra-text",
        default="",
        help="Additional characters to include in --build",
    )
    parser.add_argument(
        "--workers",
        type=int,
        default=min(4, os.cpu_count() or 1),
        help="Parallel worker processes for --build (default: min(4, nproc))",
    )
    parser.add_argument(
        "--no-skill-bench",
        action="store_true",
        help="Skip Cadence SKILL lineread benchmark during --verify",
    )

    args = parser.parse_args(argv)

    # Mode 1: On-demand IPC render (strictly silent stdout except the single S-expression).
    if args.ipc_render:
        if args.style == "both":
            sys.stderr.write("--ipc-render requires --style stroke or --style solid\n")
            return 2
        return run_ipc_render(
            font_path=args.font,
            ttc_index=args.ttc_index,
            style=args.style,
            cp_csv=args.cps,
        )

    if not args.build and not args.verify:
        parser.print_help(sys.stderr)
        return 2

    styles = ["stroke", "solid"] if args.style == "both" else [args.style]
    if args.out and len(styles) != 1:
        sys.stderr.write("--out requires a single --style (stroke or solid)\n")
        return 2

    built_paths: List[str] = []
    if args.build:
        for st in styles:
            out_path = args.out or os.path.join(
                args.root, "cache", "%s_%s.vdat" % (args.font_key, st)
            )
            stats = build_cache(
                font_path=args.font,
                font_key=args.font_key,
                style=st,
                out_path=out_path,
                ttc_index=args.ttc_index,
                charset_mode=args.charset,
                extra_text=args.extra_text,
                workers=max(1, args.workers),
            )
            built_paths.append(out_path)
            print(
                "[OK] %s/%s -> %s | %d glyphs (missing=%d, empty=%d) | %.1f KB | %.2fs"
                % (
                    stats["fontKey"],
                    stats["style"],
                    stats["out"],
                    stats["glyph_count"],
                    stats["skipped_missing"],
                    stats["skipped_empty"],
                    stats["bytes"] / 1024.0,
                    stats["elapsed"],
                )
            )

    if args.verify:
        targets = list(args.cache) if args.cache else built_paths
        if not targets:
            for st in styles:
                targets.append(
                    os.path.join(args.root, "cache", "%s_%s.vdat" % (args.font_key, st))
                )
        all_ok = True
        for path in targets:
            ok, _ = verify_vdat_file(path, run_skill_bench=not args.no_skill_bench)
            if not ok:
                all_ok = False
        return 0 if all_ok else 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
