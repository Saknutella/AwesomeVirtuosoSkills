#!/usr/bin/env python3
"""Bundle src/vpwl_host.il + zlib-compressed src/vpwl_gui.py into a single SKILL file.

Usage:
    python3 build_single_file.py [--host src/vpwl_host.il] [--gui src/vpwl_gui.py] [--out vpwl_visual_editor.il]
"""

import argparse
import base64
import hashlib
import os
import re
import sys
import zlib

BEGIN_MARKER = ";; @@VPWL_GUI_PAYLOAD_BEGIN@@"
END_MARKER = ";; @@VPWL_GUI_PAYLOAD_END@@"
CHUNK_WIDTH = 160


def check_balanced_skill_parens(skill_text: str) -> None:
    """Verify parentheses balance in generated SKILL source (respecting strings & comments)."""
    depth = 0
    in_string = False
    escape = False
    in_line_comment = False
    in_block_comment = False
    line = 1
    i = 0
    n = len(skill_text)

    while i < n:
        ch = skill_text[i]
        nxt = skill_text[i + 1] if i + 1 < n else ""

        if ch == "\n":
            line += 1
            in_line_comment = False
            escape = False
            i += 1
            continue

        if in_line_comment:
            i += 1
            continue

        if in_block_comment:
            if ch == "*" and nxt == "/":
                in_block_comment = False
                i += 2
            else:
                i += 1
            continue

        if in_string:
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == '"':
                in_string = False
            i += 1
            continue

        if ch == ";":
            in_line_comment = True
            i += 1
            continue

        if ch == "/" and nxt == "*":
            in_block_comment = True
            i += 2
            continue

        if ch == '"':
            in_string = True
            i += 1
            continue

        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth < 0:
                raise ValueError(f"Unmatched closing parenthesis at line {line}")

        i += 1

    if in_string:
        raise ValueError("Unterminated string literal in SKILL source")
    if in_block_comment:
        raise ValueError("Unterminated /* */ block comment in SKILL source")
    if depth != 0:
        raise ValueError(f"Unbalanced parentheses in SKILL source (remaining depth={depth})")


def check_python_cmd_no_double_quotes(host_src: str) -> None:
    """Ensure vpwlVisPythonCmd() contains no escaped double quotes (cdsServIpc safety)."""
    m = re.search(
        r'procedure\(vpwlVisPythonCmd\(\)\s*"((?:[^"\\]|\\.)*)"\s*\)',
        host_src,
        re.DOTALL,
    )
    if not m:
        raise ValueError("Could not locate string literal inside procedure(vpwlVisPythonCmd() ...)")
    cmd_inner = m.group(1)
    if '\\"' in cmd_inner or '"' in cmd_inner:
        raise ValueError("vpwlVisPythonCmd() must not contain double quotes (breaks cdsServIpc)")
    if "zlib.decompress" not in cmd_inner:
        raise ValueError("vpwlVisPythonCmd() must decompress payload with zlib.decompress")


def build_payload_procedure(gui_bytes: bytes) -> tuple[str, int, int, int]:
    """Return (SKILL payload block, zlib_len, b64_len, num_chunks)."""
    compressed = zlib.compress(gui_bytes, level=9)
    b64 = base64.b64encode(compressed).decode("ascii")
    chunks = [b64[i : i + CHUNK_WIDTH] for i in range(0, len(b64), CHUNK_WIDTH)]
    sha256 = hashlib.sha256(gui_bytes).hexdigest()

    lines = [
        BEGIN_MARKER,
        f";; Embedded vpwl_gui.py (zlib9+b64; raw={len(gui_bytes)}B, z={len(compressed)}B, b64={len(b64)}B, chunks={len(chunks)}, sha256={sha256})",
        "procedure(vpwlVisGuiPayloadChunks()",
        "  '(",
    ]
    for chunk in chunks:
        lines.append(f'  "{chunk}"')
    lines.append("  )")
    lines.append(")")
    lines.append(END_MARKER)
    return "\n".join(lines), len(compressed), len(b64), len(chunks)


def bundle(host_path: str, gui_path: str, out_path: str) -> None:
    if not os.path.isfile(host_path):
        raise FileNotFoundError(f"Host SKILL file not found: {host_path}")
    if not os.path.isfile(gui_path):
        raise FileNotFoundError(f"GUI Python file not found: {gui_path}")

    with open(host_path, "r", encoding="utf-8") as f:
        host_src = f.read()

    with open(gui_path, "rb") as f:
        gui_bytes = f.read()

    # Validate GUI Python syntax before bundling
    gui_text = gui_bytes.decode("utf-8")
    compile(gui_text, os.path.basename(gui_path), "exec")

    # Verify cdsServIpc zero-double-quote & zlib bootstrap invariant
    check_python_cmd_no_double_quotes(host_src)

    # Locate marker block in host SKILL source
    pattern = re.compile(
        re.escape(BEGIN_MARKER) + r".*?" + re.escape(END_MARKER),
        re.DOTALL,
    )
    matches = list(pattern.finditer(host_src))
    if len(matches) != 1:
        raise ValueError(
            f"Expected exactly 1 {BEGIN_MARKER}..{END_MARKER} block in {host_path}, found {len(matches)}"
        )

    payload_block, z_len, b64_len, num_chunks = build_payload_procedure(gui_bytes)
    bundled = host_src[: matches[0].start()] + payload_block + host_src[matches[0].end() :]

    # Verify byte-for-byte round-trip extraction + zlib decompression from generated SKILL payload
    extracted_chunks = re.findall(r'^\s*"([A-Za-z0-9+/=]+)"\s*$', payload_block, re.MULTILINE)
    if len(extracted_chunks) != num_chunks:
        raise RuntimeError(f"Chunk count mismatch: expected {num_chunks}, extracted {len(extracted_chunks)}")
    decoded = zlib.decompress(base64.b64decode("".join(extracted_chunks)))
    if decoded != gui_bytes:
        raise RuntimeError("Round-trip zlib+base64 verification failed!")

    # Verify balanced parentheses in complete single-file output
    check_balanced_skill_parens(bundled)

    out_dir = os.path.dirname(os.path.abspath(out_path))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(bundled)

    print(
        f"Built {out_path} ({len(bundled):,} bytes; "
        f"host={len(host_src):,} B, "
        f"embedded {os.path.basename(gui_path)} raw={len(gui_bytes):,} B -> zlib9={z_len:,} B -> b64={b64_len:,} B in {num_chunks} chunks)"
    )


def main() -> int:
    root = os.path.dirname(os.path.abspath(__file__))
    parser = argparse.ArgumentParser(description="Bundle VPWL Visual Editor into a single SKILL file.")
    parser.add_argument("--host", default=os.path.join(root, "src", "vpwl_host.il"))
    parser.add_argument("--gui", default=os.path.join(root, "src", "vpwl_gui.py"))
    parser.add_argument("--out", default=os.path.join(root, "vpwl_visual_editor.il"))
    args = parser.parse_args()

    try:
        bundle(args.host, args.gui, args.out)
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
