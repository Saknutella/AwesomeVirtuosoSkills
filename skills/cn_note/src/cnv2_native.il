;;; ============================================================================
;;; cnv2_native.il — IC25.1+ Native TrueType Font Engine for CNFont v2
;;; ============================================================================
;;; Automatically activates IC25.1+ Graphic Canvas TrueType font overrides with
;;; the variable-font Fontconfig workaround (zero user dotfile edits; zero
;;; personal paths or PDK names), while remaining 100% silent and safe on
;;; pre-IC25.1 Virtuoso (IC6.1 / IC23.1).
;;;
;;; Every graphic.fontsOverride* access is strictly guarded by:
;;;   cnV2VersionAtLeast(25 1) && isCallable('envIsVal) &&
;;;   envIsVal("graphic" "fontsOverrideMapping")
;;;
;;; Public API:
;;;   cnV2ParseVersionString(str)
;;;   cnV2GetVirtuosoVersion()
;;;   cnV2VersionAtLeast(major minor)
;;;   cnV2NativeEnsureFcConfig()
;;;   cnV2NativeDiscoverMapping(@optional fcPath)
;;;   cnV2NativeAutoInit()
;;;   cnV2NativeApply(mapping)
;;;   cnV2NativeRestore()
;;;   cnV2NativeRestoreEnvironment()
;;;   cnV2NativeDiagnose()
;;;   cnV2NativeIsReady()
;;;   cnV2NativeInstallGuide()
;;; ============================================================================

;; ----------------------------------------------------------------------------
;; 1. Global State (reload-safe)
;; ----------------------------------------------------------------------------

unless(boundp('cnV2NativeMappingOverride) cnV2NativeMappingOverride = nil)
unless(boundp('cnV2NativeDiscoveredMap)   cnV2NativeDiscoveredMap = 'cnV2Unset)
unless(boundp('cnV2NativeAssumeVfSafe)    cnV2NativeAssumeVfSafe = nil)
unless(boundp('cnV2NativeSnapshotTaken)   cnV2NativeSnapshotTaken = nil)
unless(boundp('cnV2NativePrevEnable)      cnV2NativePrevEnable = nil)
unless(boundp('cnV2NativePrevMapping)     cnV2NativePrevMapping = nil)
unless(boundp('cnV2NativeFcSaved)         cnV2NativeFcSaved = nil)
unless(boundp('cnV2NativePrevFc)          cnV2NativePrevFc = nil)
unless(boundp('cnV2NativeDiagCache)       cnV2NativeDiagCache = nil)
unless(boundp('cnV2SavedMaxLabelSizeEnv)  cnV2SavedMaxLabelSizeEnv = 'cnV2Unset)
unless(boundp('cnV2SavedWinMaxLabelSize) && tablep(cnV2SavedWinMaxLabelSize)
  cnV2SavedWinMaxLabelSize = makeTable('cnV2SavedWinMaxLabelSize 'cnV2Unset)
)
unless(boundp('cnV2NativePoisonedFonts)   cnV2NativePoisonedFonts = nil)
unless(boundp('cnV2NativeStartupChecked)  cnV2NativeStartupChecked = nil)
unless(boundp('cnV2NativeStartupPoisoned) cnV2NativeStartupPoisoned = nil)
unless(boundp('cnV2NativeAllSlots)
  cnV2NativeAllSlots = list("stick" "roman" "gothic" "fixed" "euroStyle" "milSpec" "script" "swedish")
)
unless(boundp('cnV2NativeSlotMap) && tablep(cnV2NativeSlotMap)
  cnV2NativeSlotMap = makeTable('cnV2NativeSlotMap nil)
)
unless(boundp('cnV2NativeSlotToKey) && tablep(cnV2NativeSlotToKey)
  cnV2NativeSlotToKey = makeTable('cnV2NativeSlotToKey nil)
)
unless(boundp('cnV2NativeSlotToPs) && tablep(cnV2NativeSlotToPs)
  cnV2NativeSlotToPs = makeTable('cnV2NativeSlotToPs nil)
)
unless(boundp('cnV2NativePathToPs) && tablep(cnV2NativePathToPs)
  cnV2NativePathToPs = makeTable('cnV2NativePathToPs nil)
)
unless(boundp('cnV2NativeUnpackedMap) && tablep(cnV2NativeUnpackedMap)
  cnV2NativeUnpackedMap = makeTable('cnV2NativeUnpackedMap nil)
)
unless(boundp('cnV2NativeFontsDir)
  cnV2NativeFontsDir = nil
)
unless(boundp('cnV2NativeUserAssignedSlots)
  cnV2NativeUserAssignedSlots = nil
)

; Built-in Virtuoso font names (IDs 1..24) that never invoke Fontconfig
; and do NOT provide CJK glyphs.
unless(boundp('cnV2NativeBuiltinFonts)
  cnV2NativeBuiltinFonts = list(
    "unknown" "euroStyle" "gothic" "math" "roman" "script" "stick"
    "fixed" "swedish" "milSpec" "raster"
    "DroidSerifRegular" "DroidSerifItalic" "DroidSerifBold" "DroidSerifBoldItalic"
    "OpenSansRegular" "OpenSansBold" "OpenSansLight"
    "RobotoMonoRegular" "RobotoMonoBold" "RobotoMonoItalic" "RobotoMonoBoldItalic"
    "RobotoMonoLight" "RobotoMonoLightItalic" "RobotoMonoMedium" "RobotoMonoMediumItalic"
    "RobotoMonoThin" "RobotoMonoThinItalic"
    "NotoSansRegular" "NotoSansBold" "NotoSansItalic" "NotoSansBoldItalic"
    "NotoSerifRegular" "NotoSerifBold" "NotoSerifItalic" "NotoSerifBoldItalic"
    "NotoMonoRegular"
    "Canterbury" "LiberationMono" "LiberationSans" "LiberationSerif" "Pacifico"
    "IconMono-Inverse"
  )
)

;; ----------------------------------------------------------------------------
;; 2. Virtuoso Version Parsing & Capability Guards (100% Pre-IC25.1 Safe)
;; ----------------------------------------------------------------------------

procedure(cnV2ParseVersionString(str)
  let((maj min raw)
    if(stringp(str) &&
       rexCompile("IC[A-Za-z]*\\([0-9][0-9]*\\)\\.\\([0-9][0-9]*\\)[^ \t\r\n]*") &&
       rexExecute(str) then
      maj = atoi(rexSubstitute("\\1"))
      min = atoi(rexSubstitute("\\2"))
      raw = rexSubstitute("\\0")
      list(maj min raw)
    else
      nil
    )
  )
)

procedure(cnV2GetVirtuosoVersion()
  let((vSub vMain parsed raw)
    vSub = car(errset(getVersion(t)))
    vMain = car(errset(getVersion()))
    parsed = cnV2ParseVersionString(vSub)
    unless(parsed
      parsed = cnV2ParseVersionString(vMain)
    )
    if(parsed then
      parsed
    else
      raw = cond(
        (stringp(vSub) vSub)
        (stringp(vMain) vMain)
        (t "unknown")
      )
      list(0 0 raw)
    )
  )
)

procedure(cnV2VersionAtLeast(major minor)
  let((v vmaj vmin)
    v = cnV2GetVirtuosoVersion()
    vmaj = car(v)
    vmin = cadr(v)
    or(vmaj > major and(vmaj == major vmin >= minor))
  )
)

procedure(cnV2NativeSupportedP()
  and(
    cnV2VersionAtLeast(25 1)
    isCallable('envIsVal)
    isCallable('envGetVal)
    isCallable('envSetVal)
    car(errset(envIsVal("graphic" "fontsOverrideMapping")))
    car(errset(envIsVal("graphic" "fontsOverrideEnable")))
  )
)

procedure(cnV2NativeInvalidateCache()
  cnV2NativeDiagCache = nil
)

;; ----------------------------------------------------------------------------
;; 3. Fontconfig Safety Inspection & Startup Poisoning Detection
;; ----------------------------------------------------------------------------

procedure(cnV2NativeForceReloadP()
  let((v)
    v = car(errset(getShellEnvVar("CDS_FORCE_LOAD_FONT_CONFIG")))
    and(stringp(v) strlen(v) > 0 !equal(v "0"))
  )
)

procedure(cnV2NativeFileRejectsVfP(path)
  let((p line hasReject hasVar hasPrivateOnly hasSysInclude)
    if(stringp(path) && isFile(path) then
      p = infile(path)
      if(p then
        while(gets(line p)
          when(rexMatchp("rejectfont" line) hasReject = t)
          when(rexMatchp("name=\"variable\"" line) || rexMatchp("name='variable'" line)
            hasVar = t
          )
          when(rexMatchp("/etc/fonts/fonts\\.conf" line) hasSysInclude = t)
          when(rexMatchp("<dir>" line) hasPrivateOnly = t)
        )
        close(p)
        or(
          and(hasReject hasVar)
          and(hasPrivateOnly !hasSysInclude)
        )
      else
        nil
      )
    else
      nil
    )
  )
)

procedure(cnV2NativeUserFcSafeP()
  let((home fcDir found fpath)
    home = car(errset(getShellEnvVar("HOME")))
    if(stringp(home) && strlen(home) > 0 then
      when(cnV2NativeFileRejectsVfP(strcat(home "/.config/fontconfig/fonts.conf"))
        found = t
      )
      fcDir = strcat(home "/.config/fontconfig/conf.d")
      when(!found && isDir(fcDir) && isCallable('getDirFiles)
        foreach(entry car(errset(getDirFiles(fcDir)))
          when(!found && stringp(entry) && rexMatchp("\\.conf$" entry)
            fpath = strcat(fcDir "/" entry)
            when(cnV2NativeFileRejectsVfP(fpath)
              found = t
            )
          )
        )
      )
      found
    else
      nil
    )
  )
)

procedure(cnV2NativeCurrentFcSafeP()
  let((fcEnv)
    fcEnv = car(errset(getShellEnvVar("FONTCONFIG_FILE")))
    cond(
      (cnV2NativeAssumeVfSafe t)
      (stringp(fcEnv) && strlen(fcEnv) > 0
        cnV2NativeFileRejectsVfP(fcEnv)
      )
      (cnV2NativeUserFcSafeP() t)
      (t nil)
    )
  )
)

procedure(cnV2NativeParseMapping(mappingStr)
  let((tokens pairs i n)
    if(!stringp(mappingStr) || strlen(mappingStr) == 0 then
      nil
    else
      tokens = parseString(mappingStr "(), \t\n\r")
      n = length(tokens)
      i = 0
      while(i + 1 < n
        pairs = cons(list(nth(i tokens) nth(i + 1 tokens)) pairs)
        i = i + 2
      )
      reverse(pairs)
    )
  )
)

procedure(cnV2NativeIsBuiltinFont(fontName)
  and(stringp(fontName) member(fontName cnV2NativeBuiltinFonts) != nil)
)

procedure(cnV2NativeCustomFontsInMapping(mappingStr)
  let((pairs custom)
    pairs = cnV2NativeParseMapping(mappingStr)
    foreach(pr pairs
      when(cadr(pr) && !cnV2NativeIsBuiltinFont(cadr(pr))
        unless(member(cadr(pr) custom)
          custom = cons(cadr(pr) custom)
        )
      )
    )
    reverse(custom)
  )
)

procedure(cnV2NativeLoadedExternalFontsFromLog()
  let((logPath p line fn seen)
    logPath = if(isCallable('hiGetLogFileName) then car(errset(hiGetLogFileName())) else nil)
    when(stringp(logPath) && isFile(logPath)
      p = infile(logPath)
      when(p
        while(gets(line p)
          when(rexMatchp("(GE-1088): Font name \\([^ ]+\\) not loaded yet" line)
            fn = rexSubstitute("\\1")
            when(stringp(fn) && strlen(fn) > 0 && !member(fn seen)
              seen = cons(fn seen)
            )
          )
        )
        close(p)
      )
    )
    reverse(seen)
  )
)

procedure(cnV2NativeCheckStartupState()
  unless(cnV2NativeStartupChecked
    cnV2NativeStartupChecked = t
    when(cnV2NativeSupportedP() && !cnV2NativeCurrentFcSafeP()
      let((curMap curCustom logLoaded)
        curMap = car(errset(envGetVal("graphic" "fontsOverrideMapping")))
        curCustom = cnV2NativeCustomFontsInMapping(curMap)
        logLoaded = cnV2NativeLoadedExternalFontsFromLog()
        foreach(fn append(curCustom logLoaded)
          unless(member(fn cnV2NativePoisonedFonts)
            cnV2NativePoisonedFonts = cons(fn cnV2NativePoisonedFonts)
          )
        )
        when(cnV2NativePoisonedFonts
          cnV2NativeStartupPoisoned = t
        )
      )
    )
  )
)

procedure(cnV2NativeRedrawOpenWindows()
  when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) &&
       isCallable('hiGetWindowList) && isCallable('hiRedraw)
    let((ciw)
      ciw = if(isCallable('hiGetCIWindow) then car(errset(hiGetCIWindow())) else nil)
      foreach(w car(errset(hiGetWindowList()))
        when(w && w != ciw && (!isCallable('hiGetWidgetType) || equal(car(errset(hiGetWidgetType(w))) "graphics"))
          errset(hiRedraw(w))
        )
      )
    )
  )
)

;; ----------------------------------------------------------------------------
;; 4. Auto-Generated fonts_no_vf.conf, TTC Unpacker & Multi-Slot CJK Discovery
;; ----------------------------------------------------------------------------

procedure(cnV2NativeTrimStr(str)
  let((res)
    res = if(stringp(str) then str else "")
    while(strlen(res) > 0 && member(substring(res 1 1) list(" " "\t" "\r" "\n"))
      res = substring(res 2 strlen(res) - 1)
    )
    while(strlen(res) > 0 && member(substring(res strlen(res) 1) list(" " "\t" "\r" "\n"))
      res = substring(res 1 strlen(res) - 1)
    )
    res
  )
)

procedure(cnV2NativeCanonPath(path)
  let((c)
    if(stringp(path) && strlen(path) > 0 then
      c = if(isCallable('cnV2CanonicalFontPath) then
            car(errset(cnV2CanonicalFontPath(path)))
          else
            if(isCallable('simplifyFilename) then car(errset(simplifyFilename(path))) else path)
          )
      if(stringp(c) && strlen(c) > 0 then c else path)
    else
      ""
    )
  )
)

procedure(cnV2NativeSanitizeStem(str)
  let((out i n ch code)
    out = nil
    n = if(stringp(str) then strlen(str) else 0)
    for(i 1 n
      ch = substring(str i 1)
      code = charToInt(stringToSymbol(ch))
      if((code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || code == 95 then
        out = cons(ch out)
      else
        out = cons("_" out)
      )
    )
    if(dtpr(out) then buildString(reverse(out) "") else "font")
  )
)

procedure(cnV2NativeShellQuote(str)
  let((out i n ch)
    if(!stringp(str) then
      "''"
    else
      if(!index(str "'") then
        strcat("'" str "'")
      else
        out = list("'")
        n = strlen(str)
        for(i 1 n
          ch = substring(str i 1)
          if(ch == "'" then
            out = cons("'\"'\"'" out)
          else
            out = cons(ch out)
          )
        )
        out = cons("'" out)
        buildString(reverse(out) "")
      )
    )
  )
)

procedure(cnV2NativeFileHasDirP(path fontsDir)
  prog((port line needle found)
    unless(stringp(path) && isFile(path) && stringp(fontsDir) && strlen(fontsDir) > 0
      return(nil)
    )
    needle = sprintf(nil "<dir>%s</dir>" fontsDir)
    port = car(errset(infile(path)))
    unless(port return(nil))
    found = nil
    while(!found && gets(line port)
      when(index(line needle)
        found = t
      )
    )
    close(port)
    return(found)
  )
)

procedure(cnV2NativeRunCmd(cmd)
  prog((cid chunks chunk done tries)
    unless(isCallable('ipcBeginProcess) && isCallable('ipcWaitForProcess) &&
           isCallable('ipcReadProcess) && isCallable('ipcKillProcess)
      return(nil)
    )
    cid = car(errset(ipcBeginProcess(cmd)))
    unless(cid return(nil))
    errset(ipcWaitForProcess(cid))
    chunks = nil
    done = nil
    tries = 0
    while(!done && tries < 20
      chunk = car(errset(ipcReadProcess(cid 1)))
      cond(
        (stringp(chunk) && strlen(chunk) > 0
          chunks = cons(chunk chunks)
        )
        (null(chunk)
          done = t
        )
        (t
          when(!isCallable('ipcIsAliveProcess) || !car(errset(ipcIsAliveProcess(cid)))
            done = t
          )
        )
      )
      tries = tries + 1
    )
    errset(ipcKillProcess(cid))
    return(buildString(reverse(chunks) ""))
  )
)

; Pure-Python stdlib struct TTC unpacker (zero fontTools dependency, idempotent skip).
; Extracts single-face .otf/.ttf from registered .ttc collections (e.g. NotoSansCJK /
; NotoSerifCJK idx 2) into <fontsDir>/ so Virtuoso's face_index=0 FreeType loader
; renders Simplified Chinese cleanly.
procedure(cnV2NativeUnpackRegisteredTtcs(fontsDir)
  prog((fkeys fk cfg idx stem otfCand ttfCand pending
        pyCmd pyScript port pyCode argsList item cmd out lines line parts outPath flen)
    unless(stringp(fontsDir) && strlen(fontsDir) > 0 && isDir(fontsDir)
      return(nil)
    )
    unless(isCallable('cnV2ListFonts) && boundp('cnV2Fonts) && tablep(cnV2Fonts)
      return(nil)
    )

    fkeys = car(errset(cnV2ListFonts()))
    pending = nil
    foreach(fk fkeys
      cfg = cnV2Fonts[fk]
      when(dtpr(cfg) && stringp(cfg->ttfPath) && isFile(cfg->ttfPath) &&
           index(lowerCase(cfg->ttfPath) ".ttc")
        idx = if(fixp(cfg->ttcIndex) && cfg->ttcIndex >= 0 then cfg->ttcIndex else 0)
        stem = sprintf(nil "cn_%s_idx%d" cnV2NativeSanitizeStem(fk) idx)
        otfCand = sprintf(nil "%s/%s.otf" fontsDir stem)
        ttfCand = sprintf(nil "%s/%s.ttf" fontsDir stem)
        cond(
          (isFile(otfCand) && numberp(flen = car(errset(fileLength(otfCand)))) && flen > 1024
            cnV2NativeUnpackedMap[fk] = otfCand
          )
          (isFile(ttfCand) && numberp(flen = car(errset(fileLength(ttfCand)))) && flen > 1024
            cnV2NativeUnpackedMap[fk] = ttfCand
          )
          (t
            pending = cons(list(fk cfg->ttfPath idx sprintf(nil "%s/%s" fontsDir stem)) pending)
          )
        )
      )
    )

    unless(dtpr(pending)
      return(t)
    )

    ; Write compact pure-Python stdlib struct TTC extractor into <fontsDir>/unpack_ttc.py
    ; so ipcBeginProcess executes a clean single-line command (zero newlines in sh cmd!).
    pyScript = strcat(fontsDir "/unpack_ttc.py")
    unless(isFile(pyScript) && numberp(flen = car(errset(fileLength(pyScript)))) && flen > 100
      pyCode = buildString(list(
        "import struct, sys, os"
        "a = sys.argv[1:]"
        "i = 0"
        "while i + 3 < len(a):"
        "    fk, src, idx, stem = a[i], a[i+1], int(a[i+2]), a[i+3]"
        "    i += 4"
        "    try:"
        "        with open(src, 'rb') as f:"
        "            d = f.read()"
        "        if d[:4] != b'ttcf':"
        "            continue"
        "        n = struct.unpack_from('>I', d, 8)[0]"
        "        if idx < 0 or idx >= n:"
        "            continue"
        "        off = struct.unpack_from('>I', d, 12 + 4 * idx)[0]"
        "        sfnt, nt, sr, es, rs = struct.unpack_from('>4sHHHH', d, off)"
        "        ext = '.otf' if sfnt == b'OTTO' else '.ttf'"
        "        dst = stem + ext"
        "        cur = 12 + 16 * nt"
        "        hdr = [struct.pack('>4sHHHH', sfnt, nt, sr, es, rs)]"
        "        body = []"
        "        for k in range(nt):"
        "            tag, cs, to, tl = struct.unpack_from('>4sIII', d, off + 12 + 16 * k)"
        "            hdr.append(struct.pack('>4sIII', tag, cs, cur, tl))"
        "            pad = (4 - (tl % 4)) % 4"
        "            body.append(d[to:to + tl] + b'\\x00' * pad)"
        "            cur += tl + pad"
        "        tmp = dst + '.tmp'"
        "        with open(tmp, 'wb') as out:"
        "            out.write(b''.join(hdr + body))"
        "        os.replace(tmp, dst)"
        "        print(fk + '\\t' + dst)"
        "    except Exception:"
        "        pass"
      ) "\n")
      port = car(errset(outfile(pyScript)))
      unless(port
        return(nil)
      )
      fprintf(port "%s\n" pyCode)
      close(port)
    )

    ; Prefer system /usr/bin/python3 (clean stdlib struct, ~15ms), fallback to cnV2FindPython()
    pyCmd = cond(
      (isFile("/usr/bin/python3") "env -u LD_LIBRARY_PATH /usr/bin/python3")
      (isCallable('cnV2FindPython) && stringp(car(errset(cnV2FindPython())))
        cnV2NativeShellQuote(car(errset(cnV2FindPython())))
      )
      (t "python3")
    )

    argsList = nil
    foreach(item reverse(pending)
      argsList = cons(cnV2NativeShellQuote(nth(0 item)) argsList)
      argsList = cons(cnV2NativeShellQuote(nth(1 item)) argsList)
      argsList = cons(sprintf(nil "%d" nth(2 item)) argsList)
      argsList = cons(cnV2NativeShellQuote(nth(3 item)) argsList)
    )
    cmd = sprintf(nil "%s %s %s 2>/dev/null"
      pyCmd
      cnV2NativeShellQuote(pyScript)
      buildString(reverse(argsList) " "))

    out = cnV2NativeRunCmd(cmd)
    when(stringp(out) && strlen(out) > 0
      lines = parseString(out "\r\n")
      foreach(line lines
        parts = parseString(line "\t")
        when(length(parts) >= 2
          fk = cnV2NativeTrimStr(car(parts))
          outPath = cnV2NativeTrimStr(cadr(parts))
          when(strlen(fk) > 0 && strlen(outPath) > 0 && isFile(outPath)
            cnV2NativeUnpackedMap[fk] = outPath
          )
        )
      )
    )
    return(t)
  )
)

; Write fonts_no_vf.conf (with <dir><fontsDir></dir> + variable=true rejection) inside
; cnV2GetToolsDir() when under /tmp (bundled mode), else /tmp/cn_note_<user>_fc/.
; Never touches ~/.config/fontconfig/ or ~/.cdsenv.
procedure(cnV2NativeEnsureFcConfig()
  prog((toolsDir dir fontsDir userName fcPath port xml tmpRoot)
    toolsDir = if(isCallable('cnV2GetToolsDir) then cnV2GetToolsDir() else "")
    when(stringp(toolsDir) && strlen(toolsDir) > 0 && !isDir(toolsDir) && isCallable('cnV2EnsureBundledTools)
      car(errset(cnV2EnsureBundledTools()))
      toolsDir = if(isCallable('cnV2GetToolsDir) then cnV2GetToolsDir() else "")
    )
    ; Write inside toolsDir ONLY when already under /tmp (bundled single-file mode);
    ; otherwise use /tmp/cn_note_<user>_fc so source checkouts stay 100% clean.
    tmpRoot = if(isCallable('cnV2BundleTmpRoot) then cnV2BundleTmpRoot() else "/tmp")
    if(stringp(toolsDir) &&
       (strncmp(toolsDir "/tmp/" 5) == 0 || strncmp(toolsDir strcat(tmpRoot "/") strlen(tmpRoot) + 1) == 0) &&
       isDir(toolsDir) then
      dir = toolsDir
    else
      userName = car(errset(getShellEnvVar("USER")))
      unless(stringp(userName) && strlen(userName) > 0 userName = "user")
      dir = sprintf(nil "%s/cn_note_%s_fc" tmpRoot userName)
      unless(isDir(dir)
        errset(createDir(dir))
      )
    )

    fontsDir = strcat(dir "/fonts")
    unless(isDir(fontsDir)
      errset(createDir(fontsDir))
    )
    when(isDir(fontsDir)
      cnV2NativeFontsDir = fontsDir
      cnV2NativeUnpackRegisteredTtcs(fontsDir)
    )

    fcPath = strcat(dir "/fonts_no_vf.conf")
    when(isFile(fcPath) && cnV2NativeFileRejectsVfP(fcPath) &&
         (!isDir(fontsDir) || cnV2NativeFileHasDirP(fcPath fontsDir))
      return(fcPath)
    )

    xml = buildString(list(
      "<?xml version=\"1.0\"?>"
      "<!DOCTYPE fontconfig SYSTEM \"urn:fontconfig:fonts.dtd\">"
      "<fontconfig>"
      "  <include ignore_missing=\"yes\">/etc/fonts/fonts.conf</include>"
      (if isDir(fontsDir) then sprintf(nil "  <dir>%s</dir>" fontsDir) else "")
      "  <selectfont>"
      "    <rejectfont>"
      "      <pattern>"
      "        <patelt name=\"variable\"><bool>true</bool></patelt>"
      "      </pattern>"
      "    </rejectfont>"
      "  </selectfont>"
      "</fontconfig>"
    ) "\n")

    port = car(errset(outfile(fcPath)))
    unless(port
      ; Read-only directory fallback -> /tmp
      userName = car(errset(getShellEnvVar("USER")))
      unless(stringp(userName) && strlen(userName) > 0 userName = "user")
      dir = sprintf(nil "/tmp/cn_note_%s_fc" userName)
      unless(isDir(dir)
        errset(createDir(dir))
      )
      fontsDir = strcat(dir "/fonts")
      unless(isDir(fontsDir)
        errset(createDir(fontsDir))
      )
      when(isDir(fontsDir)
        cnV2NativeFontsDir = fontsDir
        cnV2NativeUnpackRegisteredTtcs(fontsDir)
      )
      fcPath = strcat(dir "/fonts_no_vf.conf")
      xml = buildString(list(
        "<?xml version=\"1.0\"?>"
        "<!DOCTYPE fontconfig SYSTEM \"urn:fontconfig:fonts.dtd\">"
        "<fontconfig>"
        "  <include ignore_missing=\"yes\">/etc/fonts/fonts.conf</include>"
        (if isDir(fontsDir) then sprintf(nil "  <dir>%s</dir>" fontsDir) else "")
        "  <selectfont>"
        "    <rejectfont>"
        "      <pattern>"
        "        <patelt name=\"variable\"><bool>true</bool></patelt>"
        "      </pattern>"
        "    </rejectfont>"
        "  </selectfont>"
        "</fontconfig>"
      ) "\n")
      port = car(errset(outfile(fcPath)))
    )
    unless(port
      return(nil)
    )
    fprintf(port "%s\n" xml)
    close(port)
    return(if(isFile(fcPath) then fcPath else nil))
  )
)

procedure(cnV2NativeClearTable(tbl)
  when(tablep(tbl)
    let((k)
      foreach(k tbl->?
        remove(k tbl)
      )
    )
  )
)

; Scan fc-list under cfg (or active FONTCONFIG_FILE) and populate cnV2NativePathToPs.
; Returns list(bestReg bestBold) fallback sans-serif PostScript names.
procedure(cnV2NativeScanFcFonts(@optional (fcPath nil))
  prog((cfg cmd out lines line parts fpath canonPath ps lowPath lowPs
        bestReg bestRegScore bestBold bestBoldScore sc)
    cfg = if(stringp(fcPath) && isFile(fcPath) then fcPath else car(errset(getShellEnvVar("FONTCONFIG_FILE"))))
    cmd = if(stringp(cfg) && isFile(cfg) then
            sprintf(nil "FONTCONFIG_FILE=%s fc-list -f '%%{file}\\t%%{postscriptname}\\n' :lang=zh-cn 2>/dev/null"
              cnV2NativeShellQuote(cfg))
          else
            "fc-list -f '%{file}\\t%{postscriptname}\\n' :lang=zh-cn 2>/dev/null"
          )

    out = cnV2NativeRunCmd(cmd)
    cnV2NativeClearTable(cnV2NativePathToPs)
    bestReg = nil bestRegScore = -1
    bestBold = nil bestBoldScore = -1

    when(stringp(out) && strlen(out) > 0
      lines = parseString(out "\r\n")
      foreach(line lines
        parts = parseString(line "\t")
        when(length(parts) >= 2
          fpath = cnV2NativeTrimStr(car(parts))
          ps = cnV2NativeTrimStr(cadr(parts))
          lowPath = lowerCase(fpath)
          lowPs = lowerCase(ps)
          ; Single-face .ttf/.otf only (never .ttc!), non-empty space-free PS name, not DroidSansFallback
          when(strlen(fpath) > 0 && strlen(ps) > 0 && !index(ps " ") &&
               !index(lowPath ".ttc") &&
               (index(lowPath ".ttf") || index(lowPath ".otf")) &&
               !index(lowPs "droidsansfallback")
            canonPath = cnV2NativeCanonPath(fpath)
            cnV2NativePathToPs[fpath] = ps
            cnV2NativePathToPs[canonPath] = ps

            ; Score fallback Regular/Bold sans-serif candidates (exclude pixel fonts from default fallback)
            when(!index(lowPs "chillbitmap") && !index(lowPs "fusion-pixel")
              unless(index(lowPs "bold") || index(lowPs "italic") || index(lowPs "oblique") || index(lowPs "light") || index(lowPs "heavy")
                sc = cond(
                  (ps == "Sarasa-UI-SC-Regular" 100)
                  (index(lowPs "sarasa") && index(lowPs "sc") && index(lowPs "regular") 95)
                  (index(lowPs "notosanscjksc") && index(lowPs "regular") 90)
                  (index(lowPs "notosanssc") && index(lowPs "regular") 88)
                  (index(lowPs "sourcehansanssc") && index(lowPs "regular") 85)
                  (index(lowPs "regular") 50)
                  (t 20)
                )
                when(sc > bestRegScore
                  bestReg = ps
                  bestRegScore = sc
                )
              )
              when(index(lowPs "bold") && !index(lowPs "italic") && !index(lowPs "oblique")
                sc = cond(
                  (ps == "Sarasa-UI-SC-Bold" 100)
                  (index(lowPs "sarasa") && index(lowPs "sc") && index(lowPs "bold") && !index(lowPs "semibold") 95)
                  (index(lowPs "sarasa") && index(lowPs "sc") && index(lowPs "semibold") 85)
                  (index(lowPs "notosanscjksc") && index(lowPs "bold") 90)
                  (index(lowPs "notosanssc") && index(lowPs "bold") 88)
                  (index(lowPs "sourcehansanssc") && index(lowPs "bold") 85)
                  (t 40)
                )
                when(sc > bestBoldScore
                  bestBold = ps
                  bestBoldScore = sc
                )
              )
            )
          )
        )
      )
    )
    return(list(bestReg bestBold))
  )
)

; Resolve canonical single-face path for a registered fontKey (unpacked .otf/.ttf for .ttc fonts)
procedure(cnV2NativeEffectiveFontPath(fontKey)
  let((up cfg p)
    up = when(stringp(fontKey) cnV2NativeUnpackedMap[fontKey])
    if(stringp(up) && isFile(up) then
      up
    else
      cfg = when(stringp(fontKey) && boundp('cnV2Fonts) && tablep(cnV2Fonts) cnV2Fonts[fontKey])
      p = when(dtpr(cfg) cfg->ttfPath)
      if(stringp(p) && isFile(p) && !index(lowerCase(p) ".ttc") then p else nil)
    )
  )
)

; Query whether a single-face font file is ALREADY indexed in active Fontconfig
; (required because Virtuoso's initialized FcConfig cannot add new dirs mid-session).
procedure(cnV2NativeQueryPsInCurrentFc(ttfPath)
  prog((canon cfg cmd out lines line parts fpath ps lowPath)
    unless(stringp(ttfPath) && isFile(ttfPath) && !index(lowerCase(ttfPath) ".ttc")
      return(nil)
    )
    canon = cnV2NativeCanonPath(ttfPath)
    ps = or(cnV2NativePathToPs[ttfPath] cnV2NativePathToPs[canon])
    when(stringp(ps) && strlen(ps) > 0
      return(ps)
    )
    cfg = car(errset(getShellEnvVar("FONTCONFIG_FILE")))
    cmd = if(stringp(cfg) && isFile(cfg) then
            sprintf(nil "FONTCONFIG_FILE=%s fc-list -f '%%{file}\\t%%{postscriptname}\\n' 2>/dev/null"
              cnV2NativeShellQuote(cfg))
          else
            "fc-list -f '%{file}\\t%{postscriptname}\\n' 2>/dev/null"
          )
    out = cnV2NativeRunCmd(cmd)
    when(stringp(out) && strlen(out) > 0
      lines = parseString(out "\r\n")
      foreach(line lines
        parts = parseString(line "\t")
        when(length(parts) >= 2
          fpath = cnV2NativeTrimStr(car(parts))
          ps = cnV2NativeTrimStr(cadr(parts))
          lowPath = lowerCase(fpath)
          when(strlen(ps) > 0 && !index(ps " ") && !index(lowPath ".ttc") &&
               (fpath == ttfPath || cnV2NativeCanonPath(fpath) == canon)
            cnV2NativePathToPs[ttfPath] = ps
            cnV2NativePathToPs[canon] = ps
            return(ps)
          )
        )
      )
    )
    return(nil)
  )
)

; Resolve Fontconfig-verified PostScript name for a registered fontKey (nil if ineligible).
procedure(cnV2NativePsForFontKey(fontKey @optional (queryFc nil))
  let((srcPath ps)
    srcPath = cnV2NativeEffectiveFontPath(fontKey)
    when(stringp(srcPath)
      ps = or(cnV2NativePathToPs[srcPath] cnV2NativePathToPs[cnV2NativeCanonPath(srcPath)])
      when(null(ps) && queryFc
        ps = cnV2NativeQueryPsInCurrentFc(srcPath)
      )
      when(stringp(ps) && strlen(ps) > 0 && !index(ps " ")
        ps
      )
    )
  )
)

procedure(cnV2NativeBuildMappingString()
  let((parts slot ps)
    parts = nil
    foreach(slot cnV2NativeAllSlots
      ps = cnV2NativeSlotToPs[slot]
      when(stringp(ps) && strlen(ps) > 0
        parts = cons(sprintf(nil "( %s , %s )" slot ps) parts)
      )
    )
    when(dtpr(parts)
      buildString(reverse(parts) " ")
    )
  )
)

; Discover single-face CJK fonts via Fontconfig (using variable-font-free config) and
; deterministically assign all 8 OA font slots across registered fonts while leaving
; unused slots free for dynamic runtime font registration.
procedure(cnV2NativeDiscoverMapping(@optional (fcPath nil))
  prog((scanRes bestReg bestBold preferredPairs pair fk targetSlot
        ps fkeys slot freeSlot mapping)
    when(stringp(cnV2NativeMappingOverride) && strlen(cnV2NativeMappingOverride) > 0
      return(cnV2NativeMappingOverride)
    )
    when(stringp(cnV2NativeDiscoveredMap) && null(fcPath)
      return(cnV2NativeDiscoveredMap)
    )

    scanRes = cnV2NativeScanFcFonts(fcPath)
    bestReg = car(scanRes)
    bestBold = cadr(scanRes)

    cnV2NativeClearTable(cnV2NativeSlotMap)
    cnV2NativeClearTable(cnV2NativeSlotToKey)
    cnV2NativeClearTable(cnV2NativeSlotToPs)

    ; 1. Deterministic preferred OA slot assignments for auto-discovered CJK fonts
    preferredPairs = list(
      list("sarasa-regular"  "stick")
      list("sarasa-bold"     "roman")
      list("noto-sc"         "gothic")
      list("noto-serif-sc"   "fixed")
      list("sarasa-semibold" "euroStyle")
      list("chill-bitmap"    "milSpec")
    )
    foreach(pair preferredPairs
      fk = car(pair)
      targetSlot = cadr(pair)
      ps = cnV2NativePsForFontKey(fk nil)
      when(stringp(ps)
        cnV2NativeSlotMap[fk] = targetSlot
        cnV2NativeSlotToKey[targetSlot] = fk
        cnV2NativeSlotToPs[targetSlot] = ps
        when(isCallable('cnV2SetFontPsName)
          cnV2SetFontPsName(fk ps)
        )
      )
    )

    ; 2. Guarantee stick / roman defaults when machine lacks Sarasa (e.g. Noto-only systems)
    when(null(cnV2NativeSlotToPs["stick"]) && stringp(bestReg)
      cnV2NativeSlotToPs["stick"] = bestReg
      when(null(cnV2NativeSlotMap["sarasa-regular"])
        cnV2NativeSlotMap["sarasa-regular"] = "stick"
        cnV2NativeSlotToKey["stick"] = "sarasa-regular"
      )
    )
    when(null(cnV2NativeSlotToPs["roman"]) && stringp(or(bestBold bestReg cnV2NativeSlotToPs["stick"]))
      cnV2NativeSlotToPs["roman"] = or(bestBold bestReg cnV2NativeSlotToPs["stick"])
      when(null(cnV2NativeSlotMap["sarasa-bold"]) && stringp(bestBold)
        cnV2NativeSlotMap["sarasa-bold"] = "roman"
        cnV2NativeSlotToKey["roman"] = "sarasa-bold"
      )
    )

    ; 3. Assign any other registered single-face CJK fonts into remaining free OA slots
    fkeys = if(isCallable('cnV2ListFonts) then car(errset(cnV2ListFonts())) else nil)
    foreach(fk fkeys
      when(null(cnV2NativeSlotMap[fk])
        ps = cnV2NativePsForFontKey(fk nil)
        when(stringp(ps)
          ; Reuse existing slot if identical PS name already mapped, else claim next free slot
          freeSlot = nil
          foreach(slot cnV2NativeAllSlots
            when(null(freeSlot) && cnV2NativeSlotToPs[slot] == ps
              freeSlot = slot
            )
          )
          unless(freeSlot
            foreach(slot cnV2NativeAllSlots
              when(null(freeSlot) && null(cnV2NativeSlotToPs[slot])
                freeSlot = slot
              )
            )
          )
          when(freeSlot
            cnV2NativeSlotMap[fk] = freeSlot
            unless(cnV2NativeSlotToKey[freeSlot]
              cnV2NativeSlotToKey[freeSlot] = fk
            )
            cnV2NativeSlotToPs[freeSlot] = ps
            when(isCallable('cnV2SetFontPsName)
              cnV2SetFontPsName(fk ps)
            )
          )
        )
      )
    )

    mapping = cnV2NativeBuildMappingString()
    if(stringp(mapping) && strlen(mapping) > 0 then
      cnV2NativeDiscoveredMap = mapping
      return(mapping)
    else
      cnV2NativeDiscoveredMap = nil
      return(nil)
    )
  )
)

; Extract <dir>...</dir> paths from an active Fontconfig XML file so hot-reloads
; can immediately recognize already-unpacked single-face .otf/.ttf files.
procedure(cnV2NativeExtractDirsFromFc(fcPath)
  prog((port line p1 rest p2 dirPath dirs)
    unless(stringp(fcPath) && isFile(fcPath)
      return(nil)
    )
    port = car(errset(infile(fcPath)))
    unless(port return(nil))
    dirs = nil
    while(gets(line port)
      p1 = index(line "<dir>")
      when(p1
        rest = substring(p1 6 strlen(p1) - 5)
        p2 = index(rest "</dir>")
        when(p2
          dirPath = cnV2NativeTrimStr(substring(rest 1 strlen(rest) - strlen(p2)))
          when(strlen(dirPath) > 0 && isDir(dirPath) && !member(dirPath dirs)
            dirs = cons(dirPath dirs)
          )
        )
      )
    )
    close(port)
    return(reverse(dirs))
  )
)

; Re-hydrate cnV2NativeUnpackedMap from any <dir> already referenced by active FONTCONFIG_FILE
; (so hot-reload over an already-initialized session finds previously unpacked .otf faces).
procedure(cnV2NativeHydrateUnpackedFromActiveFc()
  let((curFc dirs d fkeys fk cfg idx stem otfCand ttfCand flen)
    curFc = car(errset(getShellEnvVar("FONTCONFIG_FILE")))
    dirs = cnV2NativeExtractDirsFromFc(curFc)
    when(dtpr(dirs) && isCallable('cnV2ListFonts) && boundp('cnV2Fonts) && tablep(cnV2Fonts)
      unless(stringp(cnV2NativeFontsDir) && isDir(cnV2NativeFontsDir)
        cnV2NativeFontsDir = car(dirs)
      )
      fkeys = car(errset(cnV2ListFonts()))
      foreach(d dirs
        foreach(fk fkeys
          cfg = cnV2Fonts[fk]
          when(dtpr(cfg) && stringp(cfg->ttfPath) && index(lowerCase(cfg->ttfPath) ".ttc") &&
               null(cnV2NativeUnpackedMap[fk])
            idx = if(fixp(cfg->ttcIndex) && cfg->ttcIndex >= 0 then cfg->ttcIndex else 0)
            stem = sprintf(nil "cn_%s_idx%d" cnV2NativeSanitizeStem(fk) idx)
            otfCand = sprintf(nil "%s/%s.otf" d stem)
            ttfCand = sprintf(nil "%s/%s.ttf" d stem)
            cond(
              (isFile(otfCand) && numberp(flen = car(errset(fileLength(otfCand)))) && flen > 1024
                cnV2NativeUnpackedMap[fk] = otfCand
              )
              (isFile(ttfCand) && numberp(flen = car(errset(fileLength(ttfCand)))) && flen > 1024
                cnV2NativeUnpackedMap[fk] = ttfCand
              )
            )
          )
        )
      )
    )
    t
  )
)

; Sync cnV2NativeSlotToPs / cnV2NativeSlotToKey / cnV2NativeSlotMap from active mapping
procedure(cnV2NativeSyncSlotMapFromCurrentMapping()
  prog((curMap pairs p slot ps fkeys fk fontPs matchSlot)
    unless(cnV2NativeSupportedP()
      return(nil)
    )
    cnV2NativeHydrateUnpackedFromActiveFc()
    curMap = car(errset(envGetVal("graphic" "fontsOverrideMapping")))
    unless(stringp(curMap) && strlen(curMap) > 0
      return(nil)
    )
    pairs = cnV2NativeParseMapping(curMap)
    unless(dtpr(pairs)
      return(nil)
    )
    cnV2NativeClearTable(cnV2NativeSlotToPs)
    cnV2NativeClearTable(cnV2NativeSlotToKey)
    foreach(p pairs
      slot = car(p)
      ps = cadr(p)
      when(stringp(slot) && stringp(ps) && !cnV2NativeIsBuiltinFont(ps)
        cnV2NativeSlotToPs[slot] = ps
      )
    )
    cnV2NativeScanFcFonts()
    cnV2NativeClearTable(cnV2NativeSlotMap)
    fkeys = if(isCallable('cnV2ListFonts) then car(errset(cnV2ListFonts())) else nil)
    foreach(fk fkeys
      fontPs = cnV2NativePsForFontKey(fk nil)
      when(stringp(fontPs)
        when(isCallable('cnV2SetFontPsName) cnV2SetFontPsName(fk fontPs))
        matchSlot = nil
        foreach(slot cnV2NativeAllSlots
          when(null(matchSlot) && cnV2NativeSlotToPs[slot] == fontPs
            matchSlot = slot
          )
        )
        when(matchSlot
          cnV2NativeSlotMap[fk] = matchSlot
          unless(cnV2NativeSlotToKey[matchSlot]
            cnV2NativeSlotToKey[matchSlot] = fk
          )
        )
      )
    )
    ; Ensure default sarasa-regular / sarasa-bold link cleanly even with custom user mapping
    when(null(cnV2NativeSlotMap["sarasa-regular"]) && stringp(cnV2NativeSlotToPs["stick"])
      cnV2NativeSlotMap["sarasa-regular"] = "stick"
      unless(cnV2NativeSlotToKey["stick"] cnV2NativeSlotToKey["stick"] = "sarasa-regular")
    )
    when(null(cnV2NativeSlotMap["sarasa-bold"]) && stringp(cnV2NativeSlotToPs["roman"])
      cnV2NativeSlotMap["sarasa-bold"] = "roman"
      unless(cnV2NativeSlotToKey["roman"] cnV2NativeSlotToKey["roman"] = "sarasa-bold")
    )
    return(t)
  )
)

; Preserve valid unique existing slot assignments on hot reload over a partial or legacy
; mapping (e.g. 2-slot stick/roman or legacy 4-slot duplicate stick/roman/gothic/fixed),
; reclaim redundant legacy duplicates of stick, and auto-fill remaining unused OA slots
; with all Fontconfig-eligible discovered fonts!
procedure(cnV2NativeAutoFillUnusedSlots()
  prog((stickPs slot ps preferredPairs pair fk targetSlot fkeys freeSlot curMap newMap)
    unless(cnV2NativeSupportedP() && cnV2NativeCurrentFcSafeP()
      return(nil)
    )
    when(cnV2NativeUserAssignedSlots
      return(nil)
    )

    ; 1. Reclaim legacy redundant duplicate slots (e.g. old gothic/fixed copying stick's PS name)
    stickPs = cnV2NativeSlotToPs["stick"]
    when(stringp(stickPs) && strlen(stickPs) > 0
      foreach(slot list("gothic" "fixed" "euroStyle" "milSpec" "script" "swedish")
        when(cnV2NativeSlotToPs[slot] == stickPs && null(cnV2NativeSlotToKey[slot])
          remove(slot cnV2NativeSlotToPs)
        )
      )
    )

    ; 2. Fill preferred OA slots for eligible discovered fonts not yet assigned
    preferredPairs = list(
      list("sarasa-regular"  "stick")
      list("sarasa-bold"     "roman")
      list("noto-sc"         "gothic")
      list("noto-serif-sc"   "fixed")
      list("sarasa-semibold" "euroStyle")
      list("chill-bitmap"    "milSpec")
    )
    foreach(pair preferredPairs
      fk = car(pair)
      targetSlot = cadr(pair)
      when(!stringp(cnV2NativeSlotMap[fk])
        ps = cnV2NativePsForFontKey(fk nil)
        when(stringp(ps) && !member(ps cnV2NativePoisonedFonts)
          freeSlot = nil
          ; Reuse existing slot if identical PS name already mapped
          foreach(slot cnV2NativeAllSlots
            when(null(freeSlot) && cnV2NativeSlotToPs[slot] == ps
              freeSlot = slot
            )
          )
          ; Else prefer canonical targetSlot if free, or first unused slot
          unless(freeSlot
            if(null(cnV2NativeSlotToPs[targetSlot]) then
              freeSlot = targetSlot
            else
              foreach(slot cnV2NativeAllSlots
                when(null(freeSlot) && null(cnV2NativeSlotToPs[slot])
                  freeSlot = slot
                )
              )
            )
          )
          when(freeSlot
            cnV2NativeSlotMap[fk] = freeSlot
            unless(cnV2NativeSlotToKey[freeSlot]
              cnV2NativeSlotToKey[freeSlot] = fk
            )
            cnV2NativeSlotToPs[freeSlot] = ps
            when(isCallable('cnV2SetFontPsName) cnV2SetFontPsName(fk ps))
          )
        )
      )
    )

    ; 3. Fill any other eligible registered fonts into remaining free slots
    fkeys = if(isCallable('cnV2ListFonts) then car(errset(cnV2ListFonts())) else nil)
    foreach(fk fkeys
      when(!stringp(cnV2NativeSlotMap[fk])
        ps = cnV2NativePsForFontKey(fk nil)
        when(stringp(ps) && !member(ps cnV2NativePoisonedFonts)
          freeSlot = nil
          foreach(slot cnV2NativeAllSlots
            when(null(freeSlot) && cnV2NativeSlotToPs[slot] == ps
              freeSlot = slot
            )
          )
          unless(freeSlot
            foreach(slot cnV2NativeAllSlots
              when(null(freeSlot) && null(cnV2NativeSlotToPs[slot])
                freeSlot = slot
              )
            )
          )
          when(freeSlot
            cnV2NativeSlotMap[fk] = freeSlot
            unless(cnV2NativeSlotToKey[freeSlot]
              cnV2NativeSlotToKey[freeSlot] = fk
            )
            cnV2NativeSlotToPs[freeSlot] = ps
            when(isCallable('cnV2SetFontPsName) cnV2SetFontPsName(fk ps))
          )
        )
      )
    )

    newMap = cnV2NativeBuildMappingString()
    curMap = car(errset(envGetVal("graphic" "fontsOverrideMapping")))
    when(stringp(newMap) && strlen(newMap) > 0 && newMap != curMap
      cnV2NativeDiscoveredMap = newMap
      cnV2NativeApply(newMap)
      return(t)
    )
    return(nil)
  )
)

; Called by cnV2RegisterFont whenever a new fontKey is registered:
; clears stale cache, unpacks .ttc face when fontsDir is available, and probes PS name
; without forcefully hijacking an OA slot (respecting explicit cnV2NativeAssignSlots!).
procedure(cnV2NativeRemapFontKey(oldKey newKey)
  let((slot oldSlot oldUp)
    when(stringp(oldKey) && stringp(newKey) && oldKey != newKey
      when(tablep(cnV2NativeSlotToKey)
        foreach(slot cnV2NativeAllSlots
          when(cnV2NativeSlotToKey[slot] == oldKey
            cnV2NativeSlotToKey[slot] = newKey
          )
        )
      )
      when(tablep(cnV2NativeSlotMap)
        oldSlot = cnV2NativeSlotMap[oldKey]
        when(stringp(oldSlot) && !stringp(cnV2NativeSlotMap[newKey])
          cnV2NativeSlotMap[newKey] = oldSlot
        )
        remove(oldKey cnV2NativeSlotMap)
      )
      when(tablep(cnV2NativeUnpackedMap)
        oldUp = cnV2NativeUnpackedMap[oldKey]
        when(stringp(oldUp) && !stringp(cnV2NativeUnpackedMap[newKey])
          cnV2NativeUnpackedMap[newKey] = oldUp
        )
        remove(oldKey cnV2NativeUnpackedMap)
      )
    )
    t
  )
)

procedure(cnV2NativeOnFontRegistered(fontKey)
  let((cfg ps)
    when(stringp(fontKey)
      when(tablep(cnV2NativeSlotMap) remove(fontKey cnV2NativeSlotMap))
      when(tablep(cnV2NativeUnpackedMap) remove(fontKey cnV2NativeUnpackedMap))
      cfg = when(boundp('cnV2Fonts) && tablep(cnV2Fonts) cnV2Fonts[fontKey])
      when(dtpr(cfg) && stringp(cfg->ttfPath) && isFile(cfg->ttfPath)
        when(index(lowerCase(cfg->ttfPath) ".ttc") && stringp(cnV2NativeFontsDir) && isDir(cnV2NativeFontsDir)
          cnV2NativeUnpackRegisteredTtcs(cnV2NativeFontsDir)
        )
        when(cnV2NativeSupportedP() && cnV2NativeCurrentFcSafeP()
          ps = cnV2NativePsForFontKey(fontKey t)
          when(stringp(ps) && isCallable('cnV2SetFontPsName)
            cnV2SetFontPsName(fontKey ps)
          )
        )
      )
    )
    t
  )
)

; Attempt to claim a free OA slot dynamically for a newly registered single-face Fontconfig font
; (only when user has NOT taken explicit slot control via cnV2NativeAssignSlots).
procedure(cnV2NativeClaimDynamicSlot(fontKey)
  prog((ps slot freeSlot newMap)
    unless(stringp(fontKey) && cnV2NativeIsReady()
      return(nil)
    )
    when(cnV2NativeUserAssignedSlots
      return(nil)
    )
    ps = cnV2NativePsForFontKey(fontKey t)
    unless(stringp(ps) && !member(ps cnV2NativePoisonedFonts)
      cnV2NativeSlotMap[fontKey] = 'cnV2HybridOverlay
      return(nil)
    )

    ; Reuse existing slot if identical PS name is already mapped
    foreach(slot cnV2NativeAllSlots
      when(cnV2NativeSlotToPs[slot] == ps
        cnV2NativeSlotMap[fontKey] = slot
        unless(cnV2NativeSlotToKey[slot] cnV2NativeSlotToKey[slot] = fontKey)
        when(isCallable('cnV2SetFontPsName) cnV2SetFontPsName(fontKey ps))
        return(slot)
      )
    )

    ; Claim next free OA slot
    freeSlot = nil
    foreach(slot cnV2NativeAllSlots
      when(null(freeSlot) && null(cnV2NativeSlotToPs[slot])
        freeSlot = slot
      )
    )
    unless(freeSlot
      cnV2NativeSlotMap[fontKey] = 'cnV2HybridOverlay
      return(nil)
    )

    cnV2NativeSlotMap[fontKey] = freeSlot
    cnV2NativeSlotToKey[freeSlot] = fontKey
    cnV2NativeSlotToPs[freeSlot] = ps
    when(isCallable('cnV2SetFontPsName) cnV2SetFontPsName(fontKey ps))

    newMap = cnV2NativeBuildMappingString()
    when(stringp(newMap) && strlen(newMap) > 0
      errset(envSetVal("graphic" "fontsOverrideMapping" 'string newMap))
      cnV2NativeDiscoveredMap = newMap
      cnV2NativeInvalidateCache()
    )
    return(freeSlot)
  )
)

; Resolve the OA font slot ("stick", "roman", "gothic", "fixed", "euroStyle", "milSpec",
; "script", "swedish") for a note's (fontKey, style) in IC25.1+ Native TrueType mode.
; Returns nil when the font is NOT mapped in Native mode -> triggers seamless per-note
; Vector Overlay hybrid fallback!
procedure(cnV2NativeFontSlotForKey(fontKey @optional (style "stroke"))
  prog((fk st boldSlot slot)
    unless(cnV2NativeIsReady()
      return(nil)
    )
    when(null(cnV2NativeSlotToPs->?) && !cnV2NativeUserAssignedSlots
      cnV2NativeSyncSlotMapFromCurrentMapping()
    )
    fk = if(stringp(fontKey) && strlen(fontKey) > 0 then fontKey else "sarasa-regular")
    st = if(isCallable('cnV2NormalizeStyle) then
           cnV2NormalizeStyle(style)
         else
           if(style == "solid" then "solid" else "stroke")
         )

    ; Preserve intuitive Solid=Bold convenience when using default sarasa-regular
    when(fk == "sarasa-regular" && st == "solid"
      boldSlot = cnV2NativeSlotMap["sarasa-bold"]
      when(stringp(boldSlot)
        return(boldSlot)
      )
      when(stringp(cnV2NativeSlotToPs["roman"]) && !cnV2NativeUserAssignedSlots
        return("roman")
      )
    )

    slot = cnV2NativeSlotMap[fk]
    when(stringp(slot)
      return(slot)
    )
    when(slot == 'cnV2HybridOverlay || slot == 'cnV2ExplicitUnmapped || cnV2NativeUserAssignedSlots
      return(nil)
    )

    return(cnV2NativeClaimDynamicSlot(fk))
  )
)

; Return ordered list of all 8 OA slots: list(list(oaSlot fontKey psName) ...)
procedure(cnV2NativeGetSlotAssignments()
  let((out slot fk ps)
    when(cnV2NativeIsReady() && null(cnV2NativeSlotToPs->?) && !cnV2NativeUserAssignedSlots
      cnV2NativeSyncSlotMapFromCurrentMapping()
    )
    out = nil
    foreach(slot cnV2NativeAllSlots
      ps = cnV2NativeSlotToPs[slot]
      fk = cnV2NativeSlotToKey[slot]
      unless(stringp(ps) && strlen(ps) > 0 ps = nil)
      unless(stringp(fk) && strlen(fk) > 0 fk = nil)
      out = cons(list(slot fk ps) out)
    )
    reverse(out)
  )
)

; Return list of registered fontKeys eligible for graphic.fontsOverrideMapping
; (verified resolvable by Virtuoso's current Fontconfig as a single-face font).
procedure(cnV2NativeEligibleFonts()
  let((fkeys out fk ps fcSafe)
    fcSafe = and(cnV2NativeSupportedP() cnV2NativeCurrentFcSafeP()
                 (!cnV2NativeStartupPoisoned || cnV2NativeForceReloadP()))
    when(fcSafe
      when(null(cnV2NativePathToPs->?)
        cnV2NativeScanFcFonts()
      )
      fkeys = if(isCallable('cnV2ListFonts) then car(errset(cnV2ListFonts())) else nil)
      out = nil
      foreach(fk fkeys
        ps = cnV2NativePsForFontKey(fk t)
        when(stringp(ps) && !member(ps cnV2NativePoisonedFonts)
          out = cons(fk out)
        )
      )
      reverse(out)
    )
  )
)

; Structured Font Metadata API for cn_gui.py & cnv2_ui.il (Plan A 7-element format):
; Returns list of (list key path ttcIdx psName eligible slot reason) in stable display order.
; `reason` machine codes:
;   ""            -> eligible == t (Fontconfig can load as IC25.1 Native TTF)
;   "pre_ic251"   -> Virtuoso < IC25.1 or Native TTF mode unavailable/poisoned
;   "ttc_restart" -> .ttc font not in pre-boot Fontconfig (restart Virtuoso to enable Native)
;   "not_in_fc"   -> single-face .ttf/.otf not indexed by current Fontconfig
procedure(cnV2NativeGetFontMetaList()
  let((fkeys supported natReady fcSafe eff out fk cfg path ttcIdx ps eligible slot reason isTtc)
    supported = cnV2NativeSupportedP()
    natReady = cnV2NativeIsReady()
    fcSafe = and(supported natReady cnV2NativeCurrentFcSafeP()
                 (!cnV2NativeStartupPoisoned || cnV2NativeForceReloadP()))
    eff = if(isCallable('cnV2ResolveEngine) then car(errset(cnV2ResolveEngine())) else nil)
    when(fcSafe && null(cnV2NativePathToPs->?)
      cnV2NativeScanFcFonts()
    )
    when(natReady && null(cnV2NativeSlotToPs->?) && !cnV2NativeUserAssignedSlots
      cnV2NativeSyncSlotMapFromCurrentMapping()
    )
    fkeys = if(isCallable('cnV2ListFonts) then car(errset(cnV2ListFonts())) else nil)
    out = nil
    foreach(fk fkeys
      cfg = when(boundp('cnV2Fonts) && tablep(cnV2Fonts) cnV2Fonts[fk])
      path = if(dtpr(cfg) && stringp(cfg->ttfPath) then cfg->ttfPath else "")
      ttcIdx = if(dtpr(cfg) && fixp(cfg->ttcIndex) then cfg->ttcIndex else 0)
      ps = if(fcSafe then cnV2NativePsForFontKey(fk t) else nil)
      eligible = and(fcSafe stringp(ps) strlen(ps) > 0 !member(ps cnV2NativePoisonedFonts) t)
      when(!stringp(ps) && dtpr(cfg) && stringp(cfg->psName)
        ps = cfg->psName
      )
      slot = when(natReady && eff == 'native && eligible
               let((s)
                 s = cnV2NativeSlotMap[fk]
                 if(stringp(s) then s else nil)
               )
             )
      isTtc = or(
        (stringp(path) && index(lowerCase(path) ".ttc") != nil)
        (tablep(cnV2NativeUnpackedMap) && stringp(cnV2NativeUnpackedMap[fk]))
      )
      reason = cond(
        (eligible "")
        (!supported || !natReady "pre_ic251")
        (isTtc "ttc_restart")
        (t "not_in_fc")
      )
      out = cons(list(fk path ttcIdx ps eligible slot reason) out)
    )
    reverse(out)
  )
)

; Apply full or partial 8-slot assignment alist: accepts BOTH '(("stick" "sarasa-regular") ...)
; AND dotted-pair '(("stick" . "sarasa-regular") ("gothic" . nil) ...).
; Strict Eligibility Guard: nil / "" / "(none)" OR any non-eligible font explicitly unmaps
; that OA slot (never leaving a stale/fake mapping entry!).
; Updates graphic.fontsOverrideMapping live and refreshes all open schematics!
procedure(cnV2NativeAssignSlots(slotAlist)
  prog((newKeyBySlot newPsBySlot slot fk ps entry fkeys mappingStr)
    unless(cnV2NativeSupportedP() && cnV2NativeCurrentFcSafeP() &&
           (!cnV2NativeStartupPoisoned || cnV2NativeForceReloadP())
      return(nil)
    )
    when(null(cnV2NativePathToPs->?)
      cnV2NativeScanFcFonts()
    )
    when(null(cnV2NativeSlotToPs->?) && !cnV2NativeUserAssignedSlots
      cnV2NativeSyncSlotMapFromCurrentMapping()
    )

    ; Start from current slot assignments so partial alists preserve untouched slots
    newKeyBySlot = makeTable('cnV2NewSlotKey nil)
    newPsBySlot = makeTable('cnV2NewSlotPs nil)
    foreach(slot cnV2NativeAllSlots
      when(stringp(cnV2NativeSlotToPs[slot])
        newPsBySlot[slot] = cnV2NativeSlotToPs[slot]
      )
      when(stringp(cnV2NativeSlotToKey[slot])
        newKeyBySlot[slot] = cnV2NativeSlotToKey[slot]
      )
    )

    foreach(entry slotAlist
      when(dtpr(entry) && stringp(car(entry)) && member(car(entry) cnV2NativeAllSlots)
        slot = car(entry)
        ; Support both (slot fk) 2-element list AND (slot . fk) dotted pair
        fk = if(dtpr(cdr(entry)) then cadr(entry) else cdr(entry))
        if(null(fk) || fk == "" || fk == "(none)" then
          ; Explicitly unmap this OA slot (release back to stock Cadence)
          remove(slot newKeyBySlot)
          remove(slot newPsBySlot)
        else
          ps = if(stringp(fk) then cnV2NativePsForFontKey(fk t) else nil)
          if(stringp(ps) && strlen(ps) > 0 && !member(ps cnV2NativePoisonedFonts) then
            newKeyBySlot[slot] = fk
            newPsBySlot[slot] = ps
            when(isCallable('cnV2SetFontPsName) cnV2SetFontPsName(fk ps))
          else
            ; Strict eligibility guard: non-eligible font unmaps the slot cleanly!
            remove(slot newKeyBySlot)
            remove(slot newPsBySlot)
          )
        )
      )
    )

    cnV2NativeClearTable(cnV2NativeSlotMap)
    cnV2NativeClearTable(cnV2NativeSlotToKey)
    cnV2NativeClearTable(cnV2NativeSlotToPs)

    foreach(slot cnV2NativeAllSlots
      fk = newKeyBySlot[slot]
      ps = newPsBySlot[slot]
      when(stringp(ps) && strlen(ps) > 0
        cnV2NativeSlotToPs[slot] = ps
        when(stringp(fk) && strlen(fk) > 0
          cnV2NativeSlotToKey[slot] = fk
          unless(stringp(cnV2NativeSlotMap[fk])
            cnV2NativeSlotMap[fk] = slot
          )
        )
      )
    )

    ; Mark user explicit slot control and explicitly mark unmapped fonts so they stay
    ; Vector Overlay instead of silently re-claiming released slots!
    cnV2NativeUserAssignedSlots = t
    fkeys = if(isCallable('cnV2ListFonts) then car(errset(cnV2ListFonts())) else nil)
    foreach(fk fkeys
      unless(stringp(cnV2NativeSlotMap[fk])
        cnV2NativeSlotMap[fk] = 'cnV2ExplicitUnmapped
      )
    )

    mappingStr = cnV2NativeBuildMappingString()
    if(stringp(mappingStr) && strlen(mappingStr) > 0 then
      cnV2NativeDiscoveredMap = mappingStr
      cnV2NativeApply(mappingStr)
    else
      ; All 8 slots unmapped -> clear override mapping cleanly (safe Vector Overlay fallback)
      cnV2NativeDiscoveredMap = nil
      errset(envSetVal("graphic" "fontsOverrideMapping" 'string ""))
      cnV2NativeInvalidateCache()
    )

    when(isCallable('cnV2RefreshAllOpenWindows)
      errset(cnV2RefreshAllOpenWindows(t))
    )
    return(mappingStr)
  )
)

; Return concise display badge for a fontKey in UI dropdowns:
; "[Native: stick]" when mapped & Native TrueType mode active, else "[Vector Overlay]".
procedure(cnV2NativeFontBadge(fontKey)
  let((eff slot)
    eff = if(isCallable('cnV2ResolveEngine) then car(errset(cnV2ResolveEngine())) else nil)
    if(eff == 'native && cnV2NativeIsReady() then
      when(null(cnV2NativeSlotToPs->?) && !cnV2NativeUserAssignedSlots
        cnV2NativeSyncSlotMapFromCurrentMapping()
      )
      slot = when(stringp(fontKey) cnV2NativeSlotMap[fontKey])
      if(stringp(slot) then
        sprintf(nil "[Native: %s]" slot)
      else
        "[Vector Overlay]"
      )
    else
      "[Vector Overlay]"
    )
  )
)

procedure(cnV2NativeSlotSummary()
  let((parts slot fk ps)
    when(cnV2NativeIsReady()
      when(null(cnV2NativeSlotToPs->?) && !cnV2NativeUserAssignedSlots
        cnV2NativeSyncSlotMapFromCurrentMapping()
      )
      parts = nil
      foreach(slot cnV2NativeAllSlots
        fk = cnV2NativeSlotToKey[slot]
        ps = cnV2NativeSlotToPs[slot]
        cond(
          (stringp(fk) && stringp(ps)
            parts = cons(sprintf(nil "%s=%s(%s)" slot fk ps) parts)
          )
          (stringp(ps)
            parts = cons(sprintf(nil "%s=%s" slot ps) parts)
          )
        )
      )
      when(dtpr(parts)
        buildString(reverse(parts) ", ")
      )
    )
  )
)

;; ----------------------------------------------------------------------------
;; 5. Public Lifecycle & Diagnostics API
;; ----------------------------------------------------------------------------

procedure(cnV2NativeApply(mapping)
  prog((m)
    unless(cnV2NativeSupportedP()
      return(nil)
    )
    cnV2NativeCheckStartupState()
    m = if(stringp(mapping) && strlen(mapping) > 0 then mapping else cnV2NativeDiscoverMapping())
    unless(stringp(m) && strlen(m) > 0
      return(nil)
    )
    unless(cnV2NativeSnapshotTaken
      cnV2NativePrevEnable  = car(errset(envGetVal("graphic" "fontsOverrideEnable")))
      cnV2NativePrevMapping = car(errset(envGetVal("graphic" "fontsOverrideMapping")))
      cnV2NativeSnapshotTaken = t
    )
    errset(envSetVal("graphic" "fontsOverrideEnable" 'boolean t))
    errset(envSetVal("graphic" "fontsOverrideMapping" 'string m))
    unless(cnV2NativeCurrentFcSafeP()
      foreach(fn cnV2NativeCustomFontsInMapping(m)
        unless(member(fn cnV2NativePoisonedFonts)
          cnV2NativePoisonedFonts = cons(fn cnV2NativePoisonedFonts)
        )
      )
      when(cnV2NativePoisonedFonts
        cnV2NativeStartupPoisoned = t
      )
    )
    cnV2NativeInvalidateCache()
    cnV2NativeRedrawOpenWindows()
    return(t)
  )
)

procedure(cnV2NativeRestore()
  if(!cnV2NativeSupportedP() then
    nil
  else
    if(cnV2NativeSnapshotTaken then
      when(stringp(cnV2NativePrevMapping)
        errset(envSetVal("graphic" "fontsOverrideMapping" 'string cnV2NativePrevMapping))
      )
      errset(envSetVal("graphic" "fontsOverrideEnable" 'boolean (cnV2NativePrevEnable != nil)))
      cnV2NativeSnapshotTaken = nil
      cnV2NativeClearTable(cnV2NativeSlotMap)
      cnV2NativeClearTable(cnV2NativeSlotToKey)
      cnV2NativeClearTable(cnV2NativeSlotToPs)
      cnV2NativeUserAssignedSlots = nil
      cnV2NativeInvalidateCache()
      cnV2NativeRedrawOpenWindows()
      t
    else
      nil
    )
  )
)

procedure(cnV2ApplyMaxLabelSize(@optional win)
  prog((ciw targets cur)
    unless(isCallable('cnV2VersionAtLeast) && car(errset(cnV2VersionAtLeast(25 1)))
      return(nil)
    )
    ;; Set graphic.maxLabelSize = 0 so IC25.1+ TrueType scales 1:1 at deep zoom
    ;; instead of clamping at 10% of screen height.
    when(isCallable('envIsVal) && car(errset(envIsVal("graphic" "maxLabelSize")))
      when(cnV2SavedMaxLabelSizeEnv == 'cnV2Unset
        cur = car(errset(envGetVal("graphic" "maxLabelSize")))
        when(fixp(cur)
          cnV2SavedMaxLabelSizeEnv = cur
        )
      )
      when(isCallable('envSetVal)
        errset(envSetVal("graphic" "maxLabelSize" 'int 0))
      )
    )
    ;; Update open schematic window(s) directly (envSetVal only applies to future windows)
    when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode()))
      ciw = if(isCallable('hiGetCIWindow) then car(errset(hiGetCIWindow())) else nil)
      targets = cond(
        (win list(win))
        (isCallable('hiGetWindowList) car(errset(hiGetWindowList())))
        (t nil)
      )
      foreach(w targets
        when(w && w != ciw && (!isCallable('windowp) || windowp(w)) &&
             (!isCallable('cnV2IsSchematicWindow) || cnV2IsSchematicWindow(w))
          cur = car(errset(w->maxLabelSize))
          when(tablep(cnV2SavedWinMaxLabelSize) && cnV2SavedWinMaxLabelSize[w] == 'cnV2Unset && fixp(cur)
            cnV2SavedWinMaxLabelSize[w] = cur
          )
          errset(w->maxLabelSize = 0)
          when(isCallable('hiRedraw)
            errset(hiRedraw(w))
          )
        )
      )
    )
    return(t)
  )
)

procedure(cnV2RestoreMaxLabelSize()
  let((orig)
    when(cnV2SavedMaxLabelSizeEnv != 'cnV2Unset &&
         isCallable('envIsVal) && car(errset(envIsVal("graphic" "maxLabelSize")))
      when(fixp(cnV2SavedMaxLabelSizeEnv) && isCallable('envSetVal)
        errset(envSetVal("graphic" "maxLabelSize" 'int cnV2SavedMaxLabelSizeEnv))
      )
      cnV2SavedMaxLabelSizeEnv = 'cnV2Unset
    )
    when(tablep(cnV2SavedWinMaxLabelSize)
      foreach(w copy(cnV2SavedWinMaxLabelSize->?)
        orig = cnV2SavedWinMaxLabelSize[w]
        when(w && (!isCallable('windowp) || windowp(w)) && fixp(orig)
          errset(w->maxLabelSize = orig)
          when(isCallable('hiRedraw)
            errset(hiRedraw(w))
          )
        )
        remove(w cnV2SavedWinMaxLabelSize)
      )
    )
    t
  )
)

procedure(cnV2NativeRestoreEnvironment()
  let((r)
    r = cnV2NativeRestore()
    cnV2RestoreMaxLabelSize()
    when(cnV2NativeFcSaved
      if(stringp(cnV2NativePrevFc) && strlen(cnV2NativePrevFc) > 0 then
        errset(setShellEnvVar("FONTCONFIG_FILE" cnV2NativePrevFc))
      else
        when(isCallable('unsetShellEnvVar)
          errset(unsetShellEnvVar("FONTCONFIG_FILE"))
        )
      )
      cnV2NativeFcSaved = nil
    )
    cnV2NativeInvalidateCache()
    r
  )
)

; Called automatically on load ONLY on IC25.1+.
; Sets FONTCONFIG_FILE to auto-generated fonts_no_vf.conf and applies discovered
; single-face CJK mapping when the session's Fontconfig is not already poisoned.
procedure(cnV2NativeAutoInit()
  prog((fcPath mapping curMap curEn)
    unless(cnV2NativeSupportedP()
      return(nil)
    )
    cnV2NativeCheckStartupState()

    ; If startup already poisoned cached Fontconfig without CDS_FORCE_LOAD_FONT_CONFIG=1,
    ; do not mutate fontsOverride* — leave ready=nil so Auto falls back to Vector Overlay.
    when(cnV2NativeStartupPoisoned && !cnV2NativeForceReloadP()
      cnV2NativeInvalidateCache()
      return(nil)
    )

    ; If user already configured a valid safe Fontconfig + custom CJK mapping externally, preserve it.
    curEn = car(errset(envGetVal("graphic" "fontsOverrideEnable")))
    curMap = car(errset(envGetVal("graphic" "fontsOverrideMapping")))
    when(curEn && cnV2NativeCurrentFcSafeP() && stringp(curMap) && cnV2NativeCustomFontsInMapping(curMap)
      cnV2NativeSyncSlotMapFromCurrentMapping()
      cnV2NativeAutoFillUnusedSlots()
      cnV2NativeInvalidateCache()
      cnV2ApplyMaxLabelSize()
      return(t)
    )

    fcPath = cnV2NativeEnsureFcConfig()
    unless(stringp(fcPath) && isFile(fcPath)
      cnV2NativeInvalidateCache()
      return(nil)
    )

    mapping = cnV2NativeDiscoverMapping(fcPath)
    unless(stringp(mapping) && strlen(mapping) > 0
      cnV2NativeInvalidateCache()
      return(nil)
    )

    ; Set FONTCONFIG_FILE before applying mapping so Virtuoso loads clean Fontconfig!
    unless(cnV2NativeCurrentFcSafeP()
      unless(cnV2NativeFcSaved
        cnV2NativePrevFc = car(errset(getShellEnvVar("FONTCONFIG_FILE")))
        cnV2NativeFcSaved = t
      )
      when(isCallable('setShellEnvVar)
        errset(setShellEnvVar("FONTCONFIG_FILE" fcPath))
      )
    )

    cnV2NativeApply(mapping)
    when(cnV2NativeIsReady()
      cnV2ApplyMaxLabelSize()
    )
    return(cnV2NativeIsReady())
  )
)

procedure(cnV2NativeDiagnose()
  cnV2NativeCheckStartupState()
  if(cnV2NativeDiagCache then
    cnV2NativeDiagCache
  else
    let((ver supported enabled mapping fcEnv fcSafe forceReload
         customFonts poisonedActive vfSafe ready reason)
      ver = caddr(cnV2GetVirtuosoVersion())
      unless(stringp(ver) ver = "unknown")

      supported   = cnV2NativeSupportedP()
      enabled     = if(supported then (car(errset(envGetVal("graphic" "fontsOverrideEnable"))) != nil) else nil)
      mapping     = if(supported then car(errset(envGetVal("graphic" "fontsOverrideMapping"))) else nil)
      fcEnv       = car(errset(getShellEnvVar("FONTCONFIG_FILE")))
      fcSafe      = cnV2NativeCurrentFcSafeP()
      forceReload = cnV2NativeForceReloadP()
      customFonts = if(stringp(mapping) then cnV2NativeCustomFontsInMapping(mapping) else nil)

      poisonedActive = nil
      foreach(fn customFonts
        when(member(fn cnV2NativePoisonedFonts)
          poisonedActive = fn
        )
      )

      vfSafe = and(
        fcSafe
        or(
          !cnV2NativeStartupPoisoned
          and(forceReload !poisonedActive)
        )
      )

      cond(
        (!supported
          ready  = nil
          reason = "Virtuoso < IC25.1 (using Pre-IC25.1 Vector Overlay engine)."
        )
        (!enabled
          ready  = nil
          reason = "graphic.fontsOverrideEnable is nil; call cnV2NativeAutoInit() or enable Graphic Canvas Font Mappings."
        )
        (!stringp(mapping) || strlen(mapping) == 0
          ready  = nil
          reason = "graphic.fontsOverrideMapping is empty (no single-face CJK TTF auto-mapped)."
        )
        (!customFonts
          ready  = nil
          reason = "graphic.fontsOverrideMapping only references built-in non-CJK fonts."
        )
        (!fcSafe
          ready  = nil
          reason = "Fontconfig does not reject variable=true fonts (Cadence FcFontMatch bug). See Native TTF Setup Guide."
        )
        (cnV2NativeStartupPoisoned && !forceReload
          ready  = nil
          reason = "Startup Fontconfig was already poisoned before CNote loaded (without CDS_FORCE_LOAD_FONT_CONFIG=1). Auto uses Vector Overlay."
        )
        (poisonedActive
          ready  = nil
          reason = sprintf(nil "Font %s was already cached under poisoned Fontconfig; restart Virtuoso with variable-font rejection." poisonedActive)
        )
        (t
          ready  = t
          reason = "ok"
        )
      )

      cnV2NativeDiagCache = list(nil
        'supported  supported
        'version    ver
        'enabled    enabled
        'mapping    mapping
        'fontConfig fcEnv
        'vfSafe     vfSafe
        'ready      ready
        'reason     reason
      )
      cnV2NativeDiagCache
    )
  )
)

procedure(cnV2NativeIsReady()
  let((d)
    d = cnV2NativeDiagnose()
    d->ready != nil
  )
)

; Pure-ASCII setup guide safe for native Cadence hiDisplayAppDBox (zero & or UTF-8).
procedure(cnV2NativeInstallGuide()
  let((d fcPath discMap sampleMap)
    d = cnV2NativeDiagnose()
    fcPath = car(errset(cnV2NativeEnsureFcConfig()))
    discMap = if(stringp(fcPath) && isFile(fcPath) then
                car(errset(cnV2NativeDiscoverMapping(fcPath)))
              else
                nil
              )
    sampleMap = if(stringp(discMap) && strlen(discMap) > 0 then
                  discMap
                else
                  "( stick , Sarasa-UI-SC-Regular ) ( roman , Sarasa-UI-SC-Bold ) "
                )
    buildString(list(
      "=== CNote - Native TrueType Setup Guide (IC25.1+) ==="
      ""
      sprintf(nil "Current Status: version=%s | supported=%L | vfSafe=%L | ready=%L"
        d->version d->supported d->vfSafe d->ready)
      sprintf(nil "Diagnostic    : %s" d->reason)
      ""
      "Why IC25.1+ sometimes falls back to Vector Overlay:"
      "  On modern Linux (RHEL9 / Fedora), variable fonts (e.g. Cantarell-VF.otf)"
      "  lack a Fontconfig postscriptname and hijack Virtuoso's FcFontMatch()."
      "  If ~/.cdsenv triggers a custom font load at startup before CNote loads,"
      "  Virtuoso caches that poisoned Fontconfig for the rest of the session."
      ""
      "How to enable automatic IC25.1+ Native TrueType:"
      "  [Method 1 - Easiest / Zero-config (Recommended)]"
      "    Remove or comment out any stale 'graphic fontsOverride*' lines in"
      "    ~/.cdsenv, then restart Virtuoso. CNote automatically generates a"
      "    private variable-font filter in /tmp, discovers full static CJK TTF"
      "    fonts, and activates Native TrueType with 1:1 zoom scaling."
      ""
      "  [Method 2 - Keep custom ~/.cdsenv via user Fontconfig drop-in]"
      "    Create ~/.config/fontconfig/conf.d/99-virtuoso-no-vf.conf:"
      "      <?xml version=\"1.0\"?>"
      "      <!DOCTYPE fontconfig SYSTEM \"urn:fontconfig:fonts.dtd\">"
      "      <fontconfig>"
      "        <selectfont><rejectfont><pattern>"
      "          <patelt name=\"variable\"><bool>true</bool></patelt>"
      "        </pattern></rejectfont></selectfont>"
      "      </fontconfig>"
      "    Optional ~/.cdsenv full CJK mapping:"
      "      graphic fontsOverrideEnable boolean t"
      sprintf(nil "      graphic fontsOverrideMapping string \"%s\"" sampleMap)
      "    Then restart Virtuoso."
      ""
      "  [Method 3 - Launch with runtime Fontconfig reload]"
      "    Start Virtuoso with:  CDS_FORCE_LOAD_FONT_CONFIG=1 virtuoso"
      "    Then load CNote (or run cnV2NativeAutoInit() in CIW)."
      ""
      "Font tips:"
      "  - Single-face static TTF works best (e.g. Sarasa-UI-SC-Regular / Bold)."
      "  - Multi-face .ttc collections are skipped for Native mode because Virtuoso"
      "    always opens face_index=0 (JP in NotoSansCJK-Regular.ttc)."
      "  - Pre-IC25.1 Virtuoso (IC6.1 / IC23.1) automatically uses Vector Overlay."
    ) "\n")
  )
)

; Record initial process Fontconfig state once upon load.
cnV2NativeCheckStartupState()
