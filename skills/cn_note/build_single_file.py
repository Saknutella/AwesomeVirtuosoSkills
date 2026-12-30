#!/usr/bin/env python3
"""Build a standalone single-file SKILL deliverable (cn_note.il) for CN Note.

Bundles the split SKILL modules under src/ together with zlib9+base64-embedded
cn_gui.py and ttf_vectorize.py into a single drop-in SKILL file. At runtime,
embedded Python helpers are atomically extracted on demand into a per-user
/tmp/cn_note_<user>_<hash>/ directory (never modifying ~/.cache, dotfiles, or
read-only repository directories).
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import os
import re
import sys
import zlib

CHUNK_WIDTH = 160

SKILL_MODULES = [
    "cnv2_core.il",
    "cnv2_native.il",
    "cnv2_fonts.il",
    "cnv2_render.il",
    "cnv2_hooks.il",
    "cnv2_ui.il",
]

# IC25.1-only tokens are strictly isolated inside version-guarded cnv2_native.il
# (and pure-ASCII guide text in cnv2_ui.il); pre-IC25.1 core/font/render/hooks
# modules must never reference them.
NATIVE_ISOLATED_TOKENS = [
    "fontsOverride",
    "FONTCONFIG_FILE",
]
NATIVE_TOKEN_ALLOWLIST = {"cnv2_native.il", "cnv2_ui.il", "cn_note.il"}
FORBIDDEN_TOKENS_EXACT = [
    "%04X",
    "%08X",
]


def check_balanced_skill_parens(source: str) -> None:
    """Verify SKILL parentheses, strings, and comments are properly balanced."""
    depth = 0
    in_string = False
    in_line_comment = False
    in_block_comment = False
    escaped = False
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""
        if in_line_comment:
            if ch == "\n":
                in_line_comment = False
            i += 1
            continue
        if in_block_comment:
            if ch == "*" and nxt == "/":
                in_block_comment = False
                i += 2
                continue
            i += 1
            continue
        if in_string:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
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
                raise ValueError(f"Unmatched closing parenthesis at char offset {i}")
        i += 1

    if in_string:
        raise ValueError("Unterminated string literal in SKILL source")
    if in_block_comment:
        raise ValueError("Unterminated /* */ block comment in SKILL source")
    if depth != 0:
        raise ValueError(f"Unbalanced parentheses in SKILL source (remaining depth={depth})")


def check_forbidden_tokens(source: str, label: str, is_skill: bool = True) -> None:
    if label not in NATIVE_TOKEN_ALLOWLIST:
        code_lines = [
            ln for ln in source.splitlines()
            if not ln.lstrip().startswith(";")
        ]
        code_lower = "\n".join(code_lines).lower()
        for tok in NATIVE_ISOLATED_TOKENS:
            if tok.lower() in code_lower:
                raise ValueError(f"Unguarded IC25.1 token '{tok}' found outside cnv2_native.il: {label}")
    if is_skill:
        for tok in FORBIDDEN_TOKENS_EXACT:
            if tok in source:
                raise ValueError(f"Forbidden SKILL format token '{tok}' found in {label}")


def check_extract_cmd_no_double_quotes(source: str) -> None:
    m = re.search(
        r'procedure\(cnV2BundleExtractPyCode\(\)\s*"((?:[^"\\]|\\.)*)"\s*\)',
        source,
        re.DOTALL,
    )
    if not m:
        raise ValueError("Could not locate cnV2BundleExtractPyCode() string literal")
    inner = m.group(1)
    if '\\"' in inner or '"' in inner:
        raise ValueError("cnV2BundleExtractPyCode() must not contain double quotes (cdsServIpc safety)")
    if "zlib.decompress" not in inner:
        raise ValueError("cnV2BundleExtractPyCode() must call zlib.decompress")


def encode_payload(proc_name: str, file_label: str, raw_bytes: bytes) -> tuple[str, int, int, int]:
    compressed = zlib.compress(raw_bytes, level=9)
    b64 = base64.b64encode(compressed).decode("ascii")
    chunks = [b64[i : i + CHUNK_WIDTH] for i in range(0, len(b64), CHUNK_WIDTH)]
    sha256 = hashlib.sha256(raw_bytes).hexdigest()

    lines = [
        f";; Embedded {file_label} (zlib9+b64; raw={len(raw_bytes)}B, z={len(compressed)}B, b64={len(b64)}B, chunks={len(chunks)}, sha256={sha256})",
        f"procedure({proc_name}()",
        "  '(",
    ]
    for ch in chunks:
        lines.append(f'    "{ch}"')
    lines.append("  )")
    lines.append(")")
    block = "\n".join(lines)

    # Verify byte-for-byte round-trip extraction
    extracted = re.findall(r'^\s*"([A-Za-z0-9+/=]+)"\s*$', block, re.MULTILINE)
    if len(extracted) != len(chunks):
        raise RuntimeError(f"{proc_name}: chunk count mismatch ({len(extracted)} != {len(chunks)})")
    decoded = zlib.decompress(base64.b64decode("".join(extracted)))
    if decoded != raw_bytes:
        raise RuntimeError(f"{proc_name}: round-trip zlib+base64 mismatch")

    return block, len(compressed), len(b64), len(chunks)


def build_bootstrap_section(bundle_hash: str, gui_block: str, vec_block: str) -> str:
    return f''';; ============================================================================
;; Embedded Helper Payloads & Single-File Runtime Extractor
;; ============================================================================

procedure(cnV2BundleHash()
  "{bundle_hash}"
)

{gui_block}

{vec_block}

procedure(cnV2BundleSafeUser()
  let((u out i ch c)
    u = or(
      if(isCallable('getShellEnvVar) then car(errset(getShellEnvVar("USER"))) else nil)
      if(isCallable('getShellEnvVar) then car(errset(getShellEnvVar("LOGNAME"))) else nil)
      "user"
    )
    unless(stringp(u) && strlen(u) > 0
      u = "user"
    )
    out = ""
    for(i 1 strlen(u)
      ch = substring(u i 1)
      c = charToInt(stringToSymbol(ch))
      when((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 45
        out = strcat(out ch)
      )
    )
    if(strlen(out) > 0 then out else "user")
  )
)

procedure(cnV2BundleWriteChunks(path chunks)
  prog((p)
    p = car(errset(outfile(path "w")))
    unless(p
      return(nil)
    )
    foreach(ch chunks
      fprintf(p "%s" ch)
    )
    close(p)
    return(t)
  )
)

procedure(cnV2BundleFindPython()
  cond(
    (isFile("/usr/bin/python3") "/usr/bin/python3")
    (isFile("/usr/local/bin/python3") "/usr/local/bin/python3")
    (t "python3")
  )
)

;; Zero double-quotes inside command string for cdsServIpc safety.
procedure(cnV2BundleExtractPyCode()
  "import base64,os,sys,zlib; d=sys.argv[1]; pid=str(os.getpid()); [((t:=os.path.join(d,f+chr(46)+pid)), open(t,chr(119)+chr(98)).write(zlib.decompress(base64.b64decode(open(os.path.join(d,z)).read()))), os.chmod(t,493), os.replace(t,os.path.join(d,f)), os.remove(os.path.join(d,z))) for f,z in [(sys.argv[2],sys.argv[3]),(sys.argv[4],sys.argv[5])]]"
)

procedure(cnV2BundleTmpRoot()
  let((td len)
    td = if(isCallable('getShellEnvVar) then car(errset(getShellEnvVar("TMPDIR"))) else nil)
    when(stringp(td) && strlen(td) > 1
      len = strlen(td)
      while(len > 1 && substring(td len 1) == "/"
        td = substring(td 1 len - 1)
        len = strlen(td)
      )
    )
    if(stringp(td) && strlen(td) > 0 && isDir(td) then td else "/tmp")
  )
)

procedure(cnV2EnsureBundledTools()
  prog((baseDir toolsDir cacheDir guiPath vecPath guiZ vecZ py cmd cid)
    baseDir = sprintf(nil "%s/cn_note_%s_%s" cnV2BundleTmpRoot() cnV2BundleSafeUser() cnV2BundleHash())
    toolsDir = strcat(baseDir "/tools")
    cacheDir = strcat(baseDir "/cache")
    guiPath = strcat(toolsDir "/cn_gui.py")
    vecPath = strcat(toolsDir "/ttf_vectorize.py")

    cnV2ToolsDir = toolsDir
    cnV2CacheDir = cacheDir

    when(isDir(baseDir) && isDir(toolsDir) && isDir(cacheDir) && isFile(guiPath) && isFile(vecPath)
      return(t)
    )

    unless(isDir(baseDir)  errset(createDir(baseDir)))
    unless(isDir(toolsDir) errset(createDir(toolsDir)))
    unless(isDir(cacheDir) errset(createDir(cacheDir)))

    guiZ = strcat(toolsDir "/cn_gui.z64")
    vecZ = strcat(toolsDir "/ttf_vectorize.z64")
    unless(cnV2BundleWriteChunks(guiZ cnV2GuiPayloadChunks()) &&
           cnV2BundleWriteChunks(vecZ cnV2VecPayloadChunks())
      warn("[cnfont_v2] Failed to stage bundled Python helpers in %s\\n" toolsDir)
      return(nil)
    )

    py = cnV2BundleFindPython()
    cmd = sprintf(nil
      "env -u LD_LIBRARY_PATH -u PYTHONHOME -u PYTHONPATH '%s' -c '%s' '%s' 'cn_gui.py' 'cn_gui.z64' 'ttf_vectorize.py' 'ttf_vectorize.z64'"
      py cnV2BundleExtractPyCode() toolsDir
    )
    if(isCallable('ipcBeginProcess) && isCallable('ipcWait) then
      cid = car(errset(ipcBeginProcess(cmd)))
      when(cid
        errset(ipcWait(cid))
      )
    else
      when(isCallable('system)
        errset(system(cmd))
      )
    )
    return(isFile(guiPath) && isFile(vecPath))
  )
)

;; ============================================================================
;; Single-File Entrypoint Bootstrap
;; ============================================================================

let((thisFile fullPath slashPos dirCandidate defaultDir ver fcnt)
  defaultDir = if(isCallable('getWorkingDir) then car(errset(getWorkingDir())) else ".")
  unless(stringp(defaultDir) && strlen(defaultDir) > 0
    defaultDir = "."
  )
  dirCandidate = nil

  when(boundp('piport) && portp(piport)
    thisFile = car(errset(get_filename(piport)))
    when(stringp(thisFile) && strlen(thisFile) > 0
      fullPath = car(errset(simplifyFilename(thisFile)))
      unless(stringp(fullPath) fullPath = thisFile)
      slashPos = rindex(fullPath "/")
      when(slashPos
        dirCandidate = substring(fullPath 1 strlen(fullPath) - strlen(slashPos))
      )
    )
  )

  if(stringp(dirCandidate) && strlen(dirCandidate) > 0 then
    cnV2RootDir = dirCandidate
  else
    unless(boundp('cnV2RootDir) && stringp(cnV2RootDir) && strlen(cnV2RootDir) > 0
      cnV2RootDir = defaultDir
    )
  )

  cnV2Active = t

  ;; Extract embedded Python helpers into per-user /tmp dir (zero repo/home writes)
  car(errset(cnV2EnsureBundledTools()))

  when(isCallable('cnV2InitDefaultFonts)
    car(errset(cnV2InitDefaultFonts()))
  )

  when(isCallable('cnV2VersionAtLeast) && car(errset(cnV2VersionAtLeast(25 1))) && isCallable('cnV2NativeAutoInit)
    car(errset(cnV2NativeAutoInit()))
  )

  when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode()))
    when(isCallable('cnV2RegisterHooks)
      car(errset(cnV2RegisterHooks()))
    )
    when(isCallable('cnV2AttachToOpenWindows)
      car(errset(cnV2AttachToOpenWindows()))
    )
  )

  when(isCallable('cnV2RegisterWithLoader)
    car(errset(cnV2RegisterWithLoader()))
  )

  ver = if(isCallable('cnV2GetVersionString) then cnV2GetVersionString() else "unknown")
  fcnt = if(isCallable('cnV2ListFonts) then length(car(errset(cnV2ListFonts()))) else 0)
  printf("[cnfont_v2] Loaded CN Note single-file bundle (%s -> %s, %d overlay font(s))\\n"
    ver (if isCallable('cnV2CompatModeLabel) then cnV2CompatModeLabel() else "Pre-IC25.1 Vector Overlay") fcnt)
  printf("[cnfont_v2] Place via Shift+N/N ('CN Note v2' button), select + 'q' to edit, or cnV2Status().\\n")
  t
)
'''


def bundle(src_dir: str, out_path: str) -> None:
    skill_parts: list[str] = []
    skill_total_bytes = 0
    for mod in SKILL_MODULES:
        p = os.path.join(src_dir, mod)
        if not os.path.isfile(p):
            raise FileNotFoundError(f"Missing SKILL module: {p}")
        with open(p, "r", encoding="utf-8") as f:
            txt = f.read()
        check_forbidden_tokens(txt, mod)
        skill_total_bytes += len(txt.encode("utf-8"))
        skill_parts.append(
            f";; ----------------------------------------------------------------------------\n"
            f";; Module: {mod}\n"
            f";; ----------------------------------------------------------------------------\n\n"
            + txt.rstrip()
            + "\n"
        )

    gui_path = os.path.join(src_dir, "cn_gui.py")
    vec_path = os.path.join(src_dir, "ttf_vectorize.py")
    for p in (gui_path, vec_path):
        if not os.path.isfile(p):
            raise FileNotFoundError(f"Missing Python helper: {p}")

    with open(gui_path, "rb") as f:
        gui_bytes = f.read()
    with open(vec_path, "rb") as f:
        vec_bytes = f.read()

    # Validate Python syntax & cleanliness before embedding
    gui_text = gui_bytes.decode("utf-8")
    vec_text = vec_bytes.decode("utf-8")
    compile(gui_text, "cn_gui.py", "exec")
    compile(vec_text, "ttf_vectorize.py", "exec")
    check_forbidden_tokens(gui_text, "cn_gui.py", is_skill=False)
    check_forbidden_tokens(vec_text, "ttf_vectorize.py", is_skill=False)

    bundle_hash = hashlib.sha256(gui_bytes + vec_bytes).hexdigest()[:12]
    gui_block, gui_z, gui_b64, gui_chunks = encode_payload("cnV2GuiPayloadChunks", "cn_gui.py", gui_bytes)
    vec_block, vec_z, vec_b64, vec_chunks = encode_payload("cnV2VecPayloadChunks", "ttf_vectorize.py", vec_bytes)

    header = (
        ";;; ============================================================================\n"
        ";;; cn_note.il - CN Note (Single-File Drop-In Bundle for Cadence Virtuoso)\n"
        ";;; ============================================================================\n"
        ";;; Automatic Compatibility Layer for Virtuoso Schematic Chinese Notes:\n"
        ";;;   - Universal OA storage (tight figGroup box + fitted ASCII fallback)\n"
        ";;;   - IC25.1+ : Auto anti-aliased Native TrueType via geAddHilightLabel\n"
        ";;;   - Pre-IC25.1 / Fallback : External TTF Vector Overlays (RO-safe)\n"
        ";;; Generated by build_single_file.py from src/ — do not hand-edit.\n"
        ";;;\n"
        ";;; Usage:\n"
        ";;;   load(\"/path/to/cn_note.il\")              ;; standalone\n"
        ";;;   load(\"/path/to/AwesomeVirtuosoSkills/loader.il\")  ;; unified menu\n"
        ";;; ============================================================================\n\n"
    )

    bootstrap = build_bootstrap_section(bundle_hash, gui_block, vec_block)
    bundled = header + "\n".join(skill_parts) + "\n" + bootstrap

    # Full invariants verification
    check_extract_cmd_no_double_quotes(bundled)
    check_balanced_skill_parens(bundled)
    check_forbidden_tokens(bundled, os.path.basename(out_path))

    out_dir = os.path.dirname(os.path.abspath(out_path))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(bundled)

    print(
        f"Built {out_path} ({len(bundled):,} bytes; "
        f"skill={skill_total_bytes:,} B, "
        f"cn_gui.py {len(gui_bytes):,}B->{gui_z:,}B ({gui_chunks} chunks), "
        f"ttf_vectorize.py {len(vec_bytes):,}B->{vec_z:,}B ({vec_chunks} chunks), "
        f"hash={bundle_hash})"
    )


def main() -> int:
    root = os.path.dirname(os.path.abspath(__file__))
    parser = argparse.ArgumentParser(description="Bundle CN Note into a single SKILL file.")
    parser.add_argument("--src", default=os.path.join(root, "src"))
    parser.add_argument("--out", default=os.path.join(root, "cn_note.il"))
    args = parser.parse_args()
    try:
        bundle(args.src, args.out)
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
