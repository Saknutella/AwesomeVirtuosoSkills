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
;; 4. Auto-Generated fonts_no_vf.conf & Dynamic Single-Face CJK Discovery
;; ----------------------------------------------------------------------------

; Write the 3-line variable-font rejection XML inside cnV2GetToolsDir()
; (falling back to /tmp/cn_note_<user>_fc/ if tools dir is read-only).
; Never touches ~/.config/fontconfig/ or ~/.cdsenv.
procedure(cnV2NativeEnsureFcConfig()
  prog((toolsDir dir userName fcPath port xml tmpRoot)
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
    fcPath = strcat(dir "/fonts_no_vf.conf")
    when(isFile(fcPath) && cnV2NativeFileRejectsVfP(fcPath)
      return(fcPath)
    )

    xml = buildString(list(
      "<?xml version=\"1.0\"?>"
      "<!DOCTYPE fontconfig SYSTEM \"urn:fontconfig:fonts.dtd\">"
      "<fontconfig>"
      "  <include ignore_missing=\"yes\">/etc/fonts/fonts.conf</include>"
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
      fcPath = strcat(dir "/fonts_no_vf.conf")
      when(isFile(fcPath) && cnV2NativeFileRejectsVfP(fcPath)
        return(fcPath)
      )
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
    while(!done && tries < 10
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
            chunk = car(errset(ipcReadProcess(cid 0)))
            when(stringp(chunk) && strlen(chunk) > 0
              chunks = cons(chunk chunks)
            )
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

; Dynamically discover best single-face CJK TTF/OTF PostScript names via fc-list
; (strictly excluding .ttc collections where Virtuoso hardcodes face_index=0 -> JP,
; and excluding PostScript names containing spaces).
procedure(cnV2NativeDiscoverMapping(@optional (fcPath nil))
  prog((cfg cmd out lines line parts fpath ps lowPath lowPs
        bestReg bestRegScore bestBold bestBoldScore sc mapping)
    when(boundp('cnV2NativeMappingOverride) && stringp(cnV2NativeMappingOverride) &&
         strlen(cnV2NativeMappingOverride) > 0
      return(cnV2NativeMappingOverride)
    )
    when(cnV2NativeDiscoveredMap != 'cnV2Unset
      return(cnV2NativeDiscoveredMap)
    )

    cfg = if(stringp(fcPath) && isFile(fcPath) then fcPath else cnV2NativeEnsureFcConfig())
    cmd = if(stringp(cfg) && isFile(cfg) then
            sprintf(nil "FONTCONFIG_FILE='%s' fc-list -f '%%{file}\t%%{postscriptname}\n' :lang=zh-cn 2>/dev/null" cfg)
          else
            "fc-list -f '%{file}\t%{postscriptname}\n' :lang=zh-cn 2>/dev/null"
          )

    out = cnV2NativeRunCmd(cmd)
    bestReg = nil bestRegScore = -1
    bestBold = nil bestBoldScore = -1

    when(stringp(out) && strlen(out) > 0
      lines = parseString(out "\r\n")
      foreach(line lines
        parts = parseString(line "\t")
        when(length(parts) >= 2
          fpath = car(parts)
          ; postscriptname field looks like " Sarasa-UI-SC-Regular" (strip leading/trailing spaces)
          ps = cadr(parts)
          when(stringp(ps)
            ; Trim leading/trailing spaces/tabs
            while(strlen(ps) > 0 && member(substring(ps 1 1) list(" " "\t"))
              ps = substring(ps 2 strlen(ps) - 1)
            )
            while(strlen(ps) > 0 && member(substring(ps strlen(ps) 1) list(" " "\t"))
              ps = substring(ps 1 strlen(ps) - 1)
            )
          )
          lowPath = lowerCase(fpath)
          lowPs = lowerCase(ps)
          ; Must be single-face .ttf/.otf (NOT .ttc!), non-empty PS name, no spaces,
          ; not DroidSansFallback (lacks ASCII!), not bitmap-only
          when(stringp(ps) && strlen(ps) > 0 && !index(ps " ") &&
               !index(lowPath ".ttc") &&
               (index(lowPath ".ttf") || index(lowPath ".otf")) &&
               !index(lowPs "droidsansfallback") &&
               !index(lowPs "chillbitmap") &&
               !index(lowPs "fusion-pixel")
            ; Score Regular candidates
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
            ; Score Bold candidates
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

    when(bestReg
      unless(bestBold bestBold = bestReg)
      mapping = sprintf(nil
        "( stick , %s ) ( roman , %s ) ( gothic , %s ) ( fixed , %s )"
        bestReg bestBold bestReg bestReg)
      cnV2NativeDiscoveredMap = mapping
      return(mapping)
    )

    cnV2NativeDiscoveredMap = nil
    return(nil)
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
          reason = "Startup Fontconfig was already poisoned before cn_note loaded (without CDS_FORCE_LOAD_FONT_CONFIG=1). Auto uses Vector Overlay."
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
      "=== CN Note - IC25.1+ Native TrueType Setup Guide ==="
      ""
      sprintf(nil "Current Status: version=%s | supported=%L | vfSafe=%L | ready=%L"
        d->version d->supported d->vfSafe d->ready)
      sprintf(nil "Diagnostic    : %s" d->reason)
      ""
      "Why IC25.1+ sometimes falls back to Vector Overlay:"
      "  On modern Linux (RHEL9 / Fedora), variable fonts (e.g. Cantarell-VF.otf)"
      "  lack a Fontconfig postscriptname and hijack Virtuoso's FcFontMatch()."
      "  If ~/.cdsenv triggers a custom font load at startup before cn_note loads,"
      "  Virtuoso caches that poisoned Fontconfig for the rest of the session."
      ""
      "How to enable automatic IC25.1+ Native TrueType:"
      "  [Method 1 - Easiest / Zero-config (Recommended)]"
      "    Remove or comment out any stale 'graphic fontsOverride*' lines in"
      "    ~/.cdsenv, then restart Virtuoso. cn_note automatically generates a"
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
      "    Then load cn_note (or run cnV2NativeAutoInit() in CIW)."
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
