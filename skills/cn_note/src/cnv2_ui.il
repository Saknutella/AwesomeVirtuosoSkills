;;; ============================================================================
;;; cnv2_ui.il - Schematic Editor "CN Note v2" pulldown menu, async native UTF-8
;;;              Chinese GUI editor (GTK3 primary -> Tkinter fallback via
;;;              ipcBeginProcess), Virtuoso hiCreateAppForm fallback, and
;;;              click/selected Place / Edit / Move / Delete / Preview flows.
;;;              100% Pre-IC25.1 compatible & headless-safe.
;;; ============================================================================

unless(boundp('cnV2UiEditLbl) cnV2UiEditLbl = nil)
unless(boundp('cnV2UiPendingSpec) cnV2UiPendingSpec = nil)
unless(boundp('cnV2UiMoveLbl) cnV2UiMoveLbl = nil)
unless(boundp('cnV2UiLastSpec) cnV2UiLastSpec = nil)
unless(boundp('cnV2Form) cnV2Form = nil)
unless(boundp('cnV2SlotMgrForm) cnV2SlotMgrForm = nil)
unless(boundp('cnV2PulldownMenu) cnV2PulldownMenu = nil)
unless(boundp('cnV2EnableBannerMenu) cnV2EnableBannerMenu = nil)
unless(boundp('cnV2NoteButtonEnabled) cnV2NoteButtonEnabled = t)
unless(boundp('cnV2QHookEnabled) cnV2QHookEnabled = t)
unless(boundp('cnV2QHookInstalled) cnV2QHookInstalled = nil)
unless(boundp('cnV2SavedQBindKeys) && tablep(cnV2SavedQBindKeys)
  cnV2SavedQBindKeys = makeTable('cnV2SavedQBindKeys nil)
)

;; Primary UTF-8 GUI dialog configuration (Option A)
unless(boundp('cnV2UseNativeForm) cnV2UseNativeForm = nil)
unless(boundp('cnV2GuiBackend) && stringp(cnV2GuiBackend) cnV2GuiBackend = "auto")
unless(boundp('cnV2GuiExtraArgs) cnV2GuiExtraArgs = nil)
unless(boundp('cnV2GuiIpcCid) cnV2GuiIpcCid = nil)
unless(boundp('cnV2GuiIpcCtx) && tablep(cnV2GuiIpcCtx)
  cnV2GuiIpcCtx = makeTable('cnV2GuiIpcCtx nil)
)

;; Live yellow cursor-following placement ghost preview state
unless(boundp('cnV2GhostEnabled) cnV2GhostEnabled = t)
unless(boundp('cnV2GhostActive) cnV2GhostActive = nil)
unless(boundp('cnV2GhostWin) cnV2GhostWin = nil)
unless(boundp('cnV2GhostCv) cnV2GhostCv = nil)
unless(boundp('cnV2GhostHs) cnV2GhostHs = nil)
unless(boundp('cnV2GhostObjs) cnV2GhostObjs = nil)
unless(boundp('cnV2GhostData) cnV2GhostData = nil)
unless(boundp('cnV2GhostLastPt) cnV2GhostLastPt = nil)
unless(boundp('cnV2GhostCmd) cnV2GhostCmd = nil)
unless(boundp('cnV2GhostSeq) && fixp(cnV2GhostSeq) cnV2GhostSeq = 0)
unless(boundp('cnV2GhostTicks) && fixp(cnV2GhostTicks) cnV2GhostTicks = 0)
unless(boundp('cnV2GhostSeenCmd) cnV2GhostSeenCmd = nil)

;; ----------------------------------------------------------------------------
;; GUI Availability & Choice Mapping Helpers
;; ----------------------------------------------------------------------------

procedure(cnV2UiAvailable()
  and(
    isCallable('hiGraphicMode)
    car(errset(hiGraphicMode()))
    isCallable('hiCreateAppForm)
    isCallable('hiDisplayForm)
  )
)

procedure(cnV2UiEngineToStr(eng)
  let((low)
    cond(
      (eng == 'native "native")
      (eng == 'overlay "overlay")
      (eng == 'auto "auto")
      (stringp(eng)
        low = lowerCase(eng)
        cond(
          (strncmp(low "native" 6) == 0 "native")
          (strncmp(low "overlay" 7) == 0 "overlay")
          (t "auto")
        )
      )
      (t "auto")
    )
  )
)

procedure(cnV2UiEngineToSym(eng)
  let((str)
    str = cnV2UiEngineToStr(eng)
    cond(
      (str == "native" 'native)
      (str == "overlay" 'overlay)
      (t 'auto)
    )
  )
)

procedure(cnV2UiEngineLabel(eng)
  let((str)
    str = cnV2UiEngineToStr(eng)
    cond(
      (str == "native"  "Native (IC25.1+)")
      (str == "overlay" "Overlay (Pre-IC25.1)")
      (t                "Auto")
    )
  )
)

procedure(cnV2UiRenderModeMenuText()
  let((req eff)
    req = cnV2UiEngineToStr(if(boundp('cnV2RenderEngine) then cnV2RenderEngine else 'auto))
    eff = cnV2UiResolveEffectiveEngine(req)
    cond(
      (req == "auto"
        if(eff == 'native then
          "Render Mode: Auto [Native TTF]"
        else
          "Render Mode: Auto [Pre-IC25.1 Overlay]"
        )
      )
      (req == "native"
        if(eff == 'native then
          "Render Mode: Native TTF (IC25.1+)"
        else
          "Render Mode: Native TTF [Fallback -> Overlay]"
        )
      )
      (t
        "Render Mode: Pre-IC25.1 Vector Overlay"
      )
    )
  )
)

procedure(cnV2UiStyleChoiceToKey(choice)
  if(stringp(choice) && strncmp(lowerCase(choice) "solid" 5) == 0 then "solid" else "stroke")
)

procedure(cnV2UiKeyToStyleChoice(key)
  if(cnV2CoreNormalizeStyle(key) == "solid" then "solid (Bold Fill / Native Bold)" else "stroke (Stick Vector / Native Regular)")
)

procedure(cnV2UiHeightToPreset(h)
  let((presets hit pVal)
    presets = list("0.0625" "0.075" "0.1" "0.125" "0.15" "0.2" "0.25")
    hit = "Custom"
    when(numberp(h)
      foreach(p presets
        pVal = atof(p)
        when(abs(h - pVal) < 1e-6
          hit = p
        )
      )
    )
    hit
  )
)

procedure(cnV2UiFontChoices()
  let((fs)
    fs = if(isCallable('cnV2ListFonts) then car(errset(cnV2ListFonts())) else nil)
    if(listp(fs) && length(fs) > 0 then fs else list("sarasa-regular"))
  )
)

procedure(cnV2UiShortVersionTag()
  let((raw hit is251)
    is251 = and(isCallable('cnV2VersionAtLeast) car(errset(cnV2VersionAtLeast(25 1))))
    if(!is251 then
      "Pre-IC25.1"
    else
      raw = if(isCallable('cnV2GetVersionString) then car(errset(cnV2GetVersionString())) else "")
      hit = nil
      when(stringp(raw)
        foreach(tok parseString(raw " \t\n\r")
          when(!hit && (index(tok "IC") || index(tok "."))
            hit = tok
          )
        )
      )
      if(hit then hit else "IC25.1+")
    )
  )
)

procedure(cnV2UiResolveEffectiveEngine(@optional requested)
  let((req eff)
    req = cnV2UiEngineToSym(if(requested then requested else (if boundp('cnV2RenderEngine) then cnV2RenderEngine else 'auto)))
    if(isCallable('cnV2ResolveEngine) then
      eff = car(errset(cnV2ResolveEngine(req)))
      if(eff == 'native then 'native else 'overlay)
    else
      'overlay
    )
  )
)

procedure(cnV2UiRuntimeSummary()
  let((verTag req eff fs fcnt effLabel prevSuffix)
    verTag = cnV2UiShortVersionTag()
    req = cnV2UiEngineToStr(if(boundp('cnV2RenderEngine) then cnV2RenderEngine else 'auto))
    eff = cnV2UiResolveEffectiveEngine(req)
    fs = cnV2UiFontChoices()
    fcnt = length(fs)
    effLabel = if(eff == 'native then "Native TTF" else "Vector Overlay")
    prevSuffix = if(cnV2PreviewFallback && eff != 'native then " (Fallback Preview)" else "")
    cond(
      (req == "auto"
        if(verTag == "Pre-IC25.1" then
          sprintf(nil "Pre-IC25.1 | Vector Overlay%s | Fonts: %d" prevSuffix fcnt)
        else
          sprintf(nil "%s | Auto -> %s%s | Fonts: %d" verTag effLabel prevSuffix fcnt)
        )
      )
      (req == "native"
        if(eff == 'native then
          sprintf(nil "%s | Native TTF | Fonts: %d" verTag fcnt)
        else
          sprintf(nil "%s | Native -> Vector Overlay (Fallback) | Fonts: %d" verTag fcnt)
        )
      )
      (t
        sprintf(nil "%s | Vector Overlay%s | Fonts: %d" verTag prevSuffix fcnt)
      )
    )
  )
)

procedure(cnV2UiInfoBox(title msg @optional (boxName 'cnV2InfoDBox))
  let((safeMsg)
    safeMsg = if(stringp(msg) then cnV2Utf8ToAsciiEscapes(msg) else "")
    if(cnV2UiAvailable() && isCallable('hiDisplayAppDBox) then
      hiDisplayAppDBox(
        ?name boxName
        ?dboxBanner title
        ?dboxText safeMsg
        ?dialogType if(boundp('hicInformationDialog) then hicInformationDialog else 3)
        ?dialogStyle 'modeless
        ?buttonLayout 'Close
      )
    else
      printf("[%s]\n%s\n" title msg)
    )
    msg
  )
)

;; ----------------------------------------------------------------------------
;; Pure-SKILL UTF-8 JSON & Lowercase-Hex Encoder (zero temp files / quoting bugs)
;; ----------------------------------------------------------------------------

procedure(cnV2UiJsonEscapeStr(str)
  let((s n i b parts)
    s = if(stringp(str) then str else "")
    n = strlen(s)
    parts = nil
    for(i 1 n
      b = cnV2Utf8ByteAt(s i)
      cond(
        (b == 34  parts = cons("\\\"" parts))
        (b == 92  parts = cons("\\\\" parts))
        (b == 10  parts = cons("\\n" parts))
        (b == 13  parts = cons("\\r" parts))
        (b == 9   parts = cons("\\t" parts))
        (b == 8   parts = cons("\\b" parts))
        (b == 12  parts = cons("\\f" parts))
        (b < 32   parts = cons(sprintf(nil "\\u%04x" b) parts))
        (t        parts = cons(cnV2ByteToStr(b) parts))
      )
    )
    strcat("\"" buildString(reverse(parts) "") "\"")
  )
)

procedure(cnV2UiJsonStringArray(items)
  let((parts)
    parts = nil
    foreach(it items
      when(stringp(it)
        parts = cons(cnV2UiJsonEscapeStr(it) parts)
      )
    )
    strcat("[" buildString(reverse(parts) ",") "]")
  )
)

procedure(cnV2UiFontLabelForKey(fontKey)
  let((badge)
    badge = if(isCallable('cnV2NativeFontBadge) then
              car(errset(cnV2NativeFontBadge(fontKey)))
            else
              nil
            )
    if(stringp(badge) && strlen(badge) > 0 then
      sprintf(nil "%s  %s" fontKey badge)
    else
      fontKey
    )
  )
)

procedure(cnV2UiJsonFontLabels(fonts)
  let((parts)
    parts = nil
    foreach(fk fonts
      when(stringp(fk) && strlen(fk) > 0
        parts = cons(
          strcat(cnV2UiJsonEscapeStr(fk) ":" cnV2UiJsonEscapeStr(cnV2UiFontLabelForKey(fk)))
          parts
        )
      )
    )
    strcat("{" buildString(reverse(parts) ",") "}")
  )
)

procedure(cnV2UiUtf8ToHex(str)
  let((s n i b parts)
    s = if(stringp(str) then str else "")
    n = strlen(s)
    parts = nil
    for(i 1 n
      b = cnV2Utf8ByteAt(s i)
      parts = cons(sprintf(nil "%02x" b) parts)
    )
    buildString(reverse(parts) "")
  )
)

procedure(cnV2UiBuildInitJson(action props)
  let((text font style color height justify orient ls fb fonts status)
    fonts = cnV2UiFontChoices()
    if(props then
      text = if(stringp(props->text) then props->text else "")
      font = if(stringp(props->font) && strlen(props->font) > 0 then props->font else car(fonts))
      unless(member(font fonts)
        fonts = append(fonts list(font))
      )
      style = cnV2CoreNormalizeStyle(props->style)
      color = cnV2CoreNormalizeColor(props->color)
      height = if(numberp(props->height) && props->height > 0.0 then float(props->height) else 0.1)
      justify = if(stringp(props->justify) && strlen(props->justify) > 0 then props->justify else "lowerLeft")
      orient = if(stringp(props->orient) && strlen(props->orient) > 0 then props->orient else "R0")
      ls = if(numberp(props->lineSpacing) && props->lineSpacing > 0.0 then float(props->lineSpacing) else 1.25)
      fb = if(stringp(props->fallback) && strlen(props->fallback) > 0 then props->fallback else cnV2DefaultFallback)
    else
      text = ""
      font = if(cnV2UiLastSpec && stringp(cnV2UiLastSpec->font) && member(cnV2UiLastSpec->font fonts) then cnV2UiLastSpec->font else car(fonts))
      style = if(cnV2UiLastSpec && stringp(cnV2UiLastSpec->style) then cnV2UiLastSpec->style else "stroke")
      color = if(cnV2UiLastSpec && stringp(cnV2UiLastSpec->color) then cnV2UiLastSpec->color else "white")
      height = if(cnV2UiLastSpec && numberp(cnV2UiLastSpec->height) then float(cnV2UiLastSpec->height) else 0.1)
      justify = if(cnV2UiLastSpec && stringp(cnV2UiLastSpec->justify) then cnV2UiLastSpec->justify else "lowerLeft")
      orient = if(cnV2UiLastSpec && stringp(cnV2UiLastSpec->orient) then cnV2UiLastSpec->orient else "R0")
      ls = if(cnV2UiLastSpec && numberp(cnV2UiLastSpec->lineSpacing) then float(cnV2UiLastSpec->lineSpacing) else 1.25)
      fb = if(cnV2UiLastSpec && stringp(cnV2UiLastSpec->fallback) then cnV2UiLastSpec->fallback else cnV2DefaultFallback)
    )
    status = cnV2UiRuntimeSummary()
    strcat(
      "{\"action\":" cnV2UiJsonEscapeStr(action)
      ",\"text\":" cnV2UiJsonEscapeStr(text)
      ",\"fonts\":" cnV2UiJsonStringArray(fonts)
      ",\"fontLabels\":" cnV2UiJsonFontLabels(fonts)
      ",\"font\":" cnV2UiJsonEscapeStr(font)
      ",\"style\":" cnV2UiJsonEscapeStr(style)
      ",\"color\":" cnV2UiJsonEscapeStr(color)
      ",\"height\":" sprintf(nil "%g" height)
      ",\"justify\":" cnV2UiJsonEscapeStr(justify)
      ",\"orient\":" cnV2UiJsonEscapeStr(orient)
      ",\"lineSpacing\":" sprintf(nil "%g" ls)
      ",\"fallback\":" cnV2UiJsonEscapeStr(fb)
      ",\"status\":" cnV2UiJsonEscapeStr(status)
      "}"
    )
  )
)

;; ----------------------------------------------------------------------------
;; Async External UTF-8 GUI Launcher (GTK3 -> Tkinter -> Virtuoso Native Form)
;; ----------------------------------------------------------------------------

procedure(cnV2GuiScriptPath()
  let((p)
    p = if(isCallable('cnV2GetToolsDir) then
      strcat(cnV2GetToolsDir() "/cn_gui.py")
    else
      strcat(cnV2RootDir "/tools/cn_gui.py")
    )
    when(!isFile(p) && isCallable('cnV2EnsureBundledTools)
      car(errset(cnV2EnsureBundledTools()))
      p = if(isCallable('cnV2GetToolsDir) then
        strcat(cnV2GetToolsDir() "/cn_gui.py")
      else
        strcat(cnV2RootDir "/tools/cn_gui.py")
      )
    )
    p
  )
)

procedure(cnV2GuiFindTkPython()
  prog((py cdsHome cand)
    when(isCallable('cnV2FindPython)
      py = car(errset(cnV2FindPython()))
      when(stringp(py) && strlen(py) > 0 && isFile(py)
        return(py)
      )
    )
    cdsHome = car(errset(getShellEnvVar("CDSHOME")))
    when(stringp(cdsHome) && strlen(cdsHome) > 0
      cand = strcat(cdsHome "/tools/python/bin/python3")
      when(isFile(cand) return(cand))
    )
    foreach(p list(
      "/opt/eda/cadence/IC251/tools/python/bin/python3"
      "/opt/eda/cadence/IC261/tools/python/bin/python3"
      "/usr/bin/python3"
    )
      when(isFile(p) return(p))
    )
    return(nil)
  )
)

procedure(cnV2GuiBackendQueue()
  let((b)
    b = if(stringp(cnV2GuiBackend) then lowerCase(cnV2GuiBackend) else "auto")
    cond(
      (b == "gtk"    list("gtk" "native"))
      (b == "tk"     list("tk" "native"))
      (b == "native" list("native"))
      (t             list("gtk" "tk" "native"))
    )
  )
)

procedure(cnV2GuiBuildCmd(backend scriptPath initHex)
  prog((py extra)
    extra = if(stringp(cnV2GuiExtraArgs) && strlen(cnV2GuiExtraArgs) > 0 then strcat(" " cnV2GuiExtraArgs) else "")
    cond(
      (backend == "gtk"
        unless(isFile("/usr/bin/python3") return(nil))
        return(sprintf(nil
          "env -u LD_LIBRARY_PATH LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 /usr/bin/python3 '%s' --mode v2 --backend gtk --init-hex %s%s"
          scriptPath initHex extra))
      )
      (backend == "tk"
        py = cnV2GuiFindTkPython()
        unless(py return(nil))
        return(sprintf(nil
          "env LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 '%s' '%s' --mode v2 --backend tk --init-hex %s%s"
          py scriptPath initHex extra))
      )
      (t
        return(nil)
      )
    )
  )
)

procedure(cnV2GuiParseResult(buf)
  prog((parsed hit)
    unless(stringp(buf) && strlen(buf) > 0
      return(nil)
    )
    parsed = car(errset(linereadstring(buf)))
    unless(listp(parsed)
      return(nil)
    )
    hit = nil
    foreach(item parsed
      when(listp(item) && dtpr(assoc('ok item))
        hit = item
      )
    )
    return(hit)
  )
)

procedure(cnV2GuiAlistVal(alist key @optional (defaultVal nil))
  let((e)
    e = assoc(key alist)
    if(dtpr(e) && dtpr(cdr(e)) then cadr(e) else defaultVal)
  )
)


;; ----------------------------------------------------------------------------
;; Live Yellow Cursor-Following Placement Ghost Preview (10 FPS, zero flicker)
;; ----------------------------------------------------------------------------

procedure(cnV2GhostResolveWindow(@optional win)
  prog((w schWin)
    w = win
    unless(w && isCallable('windowp) && windowp(w) &&
           (!isCallable('hiIsWindowOpen) || car(errset(hiIsWindowOpen(w))))
      w = if(isCallable('hiGetCurrentWindow) then car(errset(hiGetCurrentWindow())) else nil)
    )
    when(w && isCallable('cnV2IsSchematicWindow) && cnV2IsSchematicWindow(w)
      return(w)
    )
    schWin = nil
    when(isCallable('hiGetWindowList)
      foreach(cand car(errset(hiGetWindowList()))
        when(null(schWin) && isCallable('cnV2IsSchematicWindow) && cnV2IsSchematicWindow(cand)
          schWin = cand
        )
      )
    )
    when(schWin
      when(isCallable('hiSetCurrentWindow)
        errset(hiSetCurrentWindow(schWin))
      )
      return(schWin)
    )
    return(w)
  )
)

procedure(cnV2GhostResolveLpp(cv)
  let((tf lpp)
    lpp = list("device" "annotate")
    tf = when(cv && isCallable('techGetTechFile) car(errset(techGetTechFile(cv))))
    when(tf && isCallable('techGetLP)
      unless(car(errset(techGetLP(tf lpp)))
        when(car(errset(techGetLP(tf list("annotate" "drawing"))))
          lpp = list("annotate" "drawing")
        )
      )
    )
    lpp
  )
)

procedure(cnV2GhostSnapPt(cv pt)
  let((dbu x y)
    if(dtpr(pt) && numberp(car(pt)) && numberp(cadr(pt)) then
      dbu = if(cv && isCallable('dbobjectp) && dbobjectp(cv) &&
               numberp(car(errset(cv~>DBUPerUU))) && cv~>DBUPerUU > 0 then
              float(cv~>DBUPerUU)
            else
              160.0
            )
      x = float(round(float(car(pt)) * dbu)) / dbu
      y = float(round(float(cadr(pt)) * dbu)) / dbu
      list(x y)
    else
      nil
    )
  )
)

procedure(cnV2GhostClearObjs()
  when(listp(cnV2GhostObjs) && isCallable('geDeleteHilightObject)
    foreach(o cnV2GhostObjs
      when(o
        errset(geDeleteHilightObject(o))
      )
    )
  )
  cnV2GhostObjs = nil
  t
)

procedure(cnV2GhostDrawAt(pt)
  prog((objs)
    unless(cnV2GhostHs && cnV2GhostCv && cnV2GhostData && dtpr(pt)
      return(nil)
    )
    when(isCallable('geIsValidHilightSet) && !car(errset(geIsValidHilightSet(cnV2GhostHs)))
      return(nil)
    )
    when(isCallable('cnV2RenderGhostAt)
      objs = car(errset(cnV2RenderGhostAt(cnV2GhostHs cnV2GhostCv cnV2GhostData pt cnV2GhostObjs)))
      cnV2GhostObjs = if(listp(objs) then objs else nil)
      return(cnV2GhostObjs)
    )
    return(nil)
  )
)

procedure(cnV2GhostStop()
  let((win hs isValid remObjs)
    cnV2GhostActive = nil
    cnV2GhostSeq = if(boundp('cnV2GhostSeq) && fixp(cnV2GhostSeq) then cnV2GhostSeq + 1 else 1)
    win = cnV2GhostWin
    hs = cnV2GhostHs

    cnV2GhostClearObjs()
    when(dtpr(cnV2GhostData)
      errset(putprop(cnV2GhostData nil 'lastObjs))
    )

    when(hs
      isValid = if(isCallable('geIsValidHilightSet) then
                  car(errset(geIsValidHilightSet(hs)))
                else
                  t
                )
      when(isValid
        remObjs = car(errset(hs~>objects))
        when(listp(remObjs) && isCallable('geDeleteHilightObject)
          foreach(o remObjs
            when(o
              errset(geDeleteHilightObject(o))
            )
          )
        )
        when(isCallable('geDeleteHilightSet)
          errset(geDeleteHilightSet(hs))
        )
      )
    )

    cnV2GhostWin = nil
    cnV2GhostCv = nil
    cnV2GhostHs = nil
    cnV2GhostObjs = nil
    cnV2GhostData = nil
    cnV2GhostLastPt = nil
    cnV2GhostCmd = nil
    cnV2GhostTicks = 0
    cnV2GhostSeenCmd = nil

    when(win && isCallable('windowp) && windowp(win) &&
         (!isCallable('hiIsWindowOpen) || car(errset(hiIsWindowOpen(win)))) &&
         isCallable('hiRedraw)
      errset(hiRedraw(win))
    )
    t
  )
)

procedure(cnV2GhostStart(win spec @optional (cmdName "Place CN Note v2"))
  prog((w cv gdata lpp hs rawPt pt seq)
    cnV2GhostStop()
    when(boundp('cnV2GhostEnabled) && !cnV2GhostEnabled
      return(nil)
    )
    unless(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) &&
           isCallable('geCreateHilightSet) && isCallable('hiGetPoint) &&
           isCallable('hiRegTimer) && isCallable('cnV2PrepareGhostData) &&
           isCallable('cnV2RenderGhostAt)
      return(nil)
    )
    unless(spec && stringp(spec->text) && strlen(spec->text) > 0
      return(nil)
    )
    w = cnV2GhostResolveWindow(win)
    unless(w && isCallable('windowp) && windowp(w) &&
           (!isCallable('hiIsWindowOpen) || car(errset(hiIsWindowOpen(w))))
      return(nil)
    )
    cv = nil
    when(isCallable('geGetEditCellView)
      cv = car(errset(geGetEditCellView(w)))
    )
    unless(cv && isCallable('dbobjectp) && dbobjectp(cv)
      when(isCallable('geGetWindowCellView)
        cv = car(errset(geGetWindowCellView(w)))
      )
    )
    unless(cv && isCallable('dbobjectp) && dbobjectp(cv)
      when(isCallable('geGetEditCellView)
        cv = car(errset(geGetEditCellView()))
      )
    )
    unless(cv && isCallable('dbobjectp) && dbobjectp(cv)
      return(nil)
    )

    gdata = car(errset(cnV2PrepareGhostData(cv spec)))
    unless(gdata
      return(nil)
    )

    lpp = cnV2GhostResolveLpp(cv)
    hs = car(errset(geCreateHilightSet(cv lpp nil)))
    unless(hs
      return(nil)
    )
    hs~>enable = t

    cnV2GhostSeq = if(boundp('cnV2GhostSeq) && fixp(cnV2GhostSeq) then cnV2GhostSeq + 1 else 1)
    seq = cnV2GhostSeq
    cnV2GhostActive = t
    cnV2GhostWin = w
    cnV2GhostCv = cv
    cnV2GhostHs = hs
    cnV2GhostObjs = nil
    cnV2GhostData = gdata
    cnV2GhostLastPt = nil
    cnV2GhostCmd = if(stringp(cmdName) && strlen(cmdName) > 0 then cmdName else nil)
    cnV2GhostTicks = 0
    cnV2GhostSeenCmd = nil

    rawPt = car(errset(hiGetPoint(w)))
    pt = cnV2GhostSnapPt(cv rawPt)
    when(dtpr(pt)
      cnV2GhostDrawAt(pt)
      cnV2GhostLastPt = pt
      when(isCallable('hiRedraw)
        errset(hiRedraw(w))
      )
    )

    errset(hiRegTimer(sprintf(nil "cnV2GhostTick(%d)" seq) 1))
    return(t)
  )
)

procedure(cnV2GhostTick(@optional seq)
  prog((curCmd curCmdStr rawPt pt)
    unless(cnV2GhostActive
      return(nil)
    )
    when(fixp(seq) && seq != cnV2GhostSeq
      return(nil)
    )
    unless((!boundp('cnV2Active) || cnV2Active) &&
           cnV2GhostWin && isCallable('windowp) && windowp(cnV2GhostWin) &&
           (!isCallable('hiIsWindowOpen) || car(errset(hiIsWindowOpen(cnV2GhostWin)))) &&
           cnV2GhostCv && isCallable('dbobjectp) && dbobjectp(cnV2GhostCv) &&
           cnV2GhostHs && (!isCallable('geIsValidHilightSet) || car(errset(geIsValidHilightSet(cnV2GhostHs))))
      cnV2GhostStop()
      return(nil)
    )

    cnV2GhostTicks = if(fixp(cnV2GhostTicks) then cnV2GhostTicks + 1 else 1)

    ;; Self-stop if our enterPoint command ended (with 1-tick startup grace)
    when(stringp(cnV2GhostCmd) && isCallable('hiGetCurrentCmd)
      curCmd = car(errset(hiGetCurrentCmd(cnV2GhostWin)))
      curCmdStr = cond(
        (stringp(curCmd) curCmd)
        (symbolp(curCmd) get_pname(curCmd))
        (t nil)
      )
      if(curCmdStr == cnV2GhostCmd then
        cnV2GhostSeenCmd = t
      else
        when(cnV2GhostSeenCmd || cnV2GhostTicks > 1
          cnV2GhostStop()
          return(nil)
        )
      )
    )

    rawPt = car(errset(hiGetPoint(cnV2GhostWin)))
    pt = cnV2GhostSnapPt(cnV2GhostCv rawPt)
    when(dtpr(pt) && !equal(pt cnV2GhostLastPt)
      cnV2GhostDrawAt(pt)
      cnV2GhostLastPt = pt
      when(isCallable('hiRedraw)
        errset(hiRedraw(cnV2GhostWin))
      )
    )

    when(cnV2GhostActive && (!fixp(seq) || seq == cnV2GhostSeq) && isCallable('hiRegTimer)
      errset(hiRegTimer(sprintf(nil "cnV2GhostTick(%d)" cnV2GhostSeq) 1))
    )
    return(t)
  )
)

procedure(cnV2UiStartPlaceEnterPoint()
  let((win)
    if(isCallable('enterPoint) then
      win = cnV2GhostResolveWindow(nil)
      when(cnV2UiPendingSpec
        car(errset(cnV2GhostStart(win cnV2UiPendingSpec "Place CN Note v2")))
      )
      enterPoint(
        ?prompts list("Click location to place CN Note v2 (ESC to cancel):")
        ?doneProc "cnV2UiPlaceDoneProc"
        ?cmdName "Place CN Note v2"
      )
    else
      warn("[cnfont_v2] enterPoint unavailable.\n")
      nil
    )
  )
)

procedure(cnV2GuiApplySpec(spec editTarget)
  prog((res)
    when(!spec || !stringp(spec->text) || strlen(spec->text) == 0
      warn("[cnfont_v2] Text is empty; nothing created.\n")
      return(nil)
    )
    cnV2UiLastSpec = spec
    if(editTarget && cnV2IsV2Note(editTarget) then
      res = cnV2EditNote(editTarget
        ?text spec->text
        ?height spec->height
        ?font spec->font
        ?style spec->style
        ?color spec->color
        ?justify spec->justify
        ?orient spec->orient
        ?lineSpacing spec->lineSpacing
        ?fallback spec->fallback
        ?allowIpc t)
      if(res then
        printf("[cnfont_v2] Updated CN Note v2 successfully.\n")
      else
        warn("[cnfont_v2] Failed to update CN Note v2.\n")
      )
      return(res)
    else
      cnV2UiPendingSpec = spec
      cnV2UiStartPlaceEnterPoint()
      return(t)
    )
  )
)

procedure(cnV2GuiHandleParsedResult(res editTarget)
  prog((okFlag reg rawTxt txt font style color h just orient ls fb spec ttcIdx)
    okFlag = cnV2GuiAlistVal(res 'ok nil)
    unless(okFlag
      return(nil)
    )
    reg = cnV2GuiAlistVal(res 'registerFont nil)
    when(listp(reg) && length(reg) >= 2 && stringp(car(reg)) && stringp(cadr(reg))
      ttcIdx = if(length(reg) >= 3 && fixp(caddr(reg)) then caddr(reg) else 0)
      when(isCallable('cnV2RegisterFont)
        car(errset(cnV2RegisterFont(car(reg) cadr(reg) ?ttcIndex ttcIdx)))
      )
    )

    rawTxt = cnV2GuiAlistVal(res 'text "")
    txt = cnV2AsciiEscapesToUtf8(if(stringp(rawTxt) then rawTxt else ""))
    font = cnV2GuiAlistVal(res 'font "sarasa-regular")
    unless(stringp(font) && strlen(font) > 0 font = "sarasa-regular")
    style = cnV2CoreNormalizeStyle(cnV2GuiAlistVal(res 'style "stroke"))
    color = cnV2CoreNormalizeColor(cnV2GuiAlistVal(res 'color "white"))
    h = cnV2GuiAlistVal(res 'height 0.1)
    unless(numberp(h) && h > 0.0 h = 0.1)
    just = cnV2GuiAlistVal(res 'justify "lowerLeft")
    unless(stringp(just) && strlen(just) > 0 just = "lowerLeft")
    orient = cnV2GuiAlistVal(res 'orient "R0")
    unless(stringp(orient) && strlen(orient) > 0 orient = "R0")
    ls = cnV2GuiAlistVal(res 'lineSpacing 1.25)
    unless(numberp(ls) && ls > 0.0 ls = 1.25)
    fb = cnV2GuiAlistVal(res 'fallback cnV2DefaultFallback)
    unless(stringp(fb) && strlen(fb) > 0 fb = cnV2DefaultFallback)

    spec = list(nil
      'text txt
      'font font
      'style style
      'color color
      'height float(h)
      'justify just
      'orient orient
      'lineSpacing float(ls)
      'fallback fb
    )
    return(cnV2GuiApplySpec(spec editTarget))
  )
)

procedure(cnV2GuiIpcDataCB(cid data)
  let((ctx)
    when(tablep(cnV2GuiIpcCtx) && (ctx = cnV2GuiIpcCtx[cid]) && stringp(data)
      ctx->buf = strcat(ctx->buf data)
    )
    t
  )
)

procedure(cnV2GuiIpcErrCB(cid data)
  let((ctx)
    when(tablep(cnV2GuiIpcCtx) && (ctx = cnV2GuiIpcCtx[cid]) && stringp(data)
      ctx->errBuf = strcat(ctx->errBuf data)
    )
    t
  )
)

procedure(cnV2GuiIpcExitCB(cid exitStatus)
  prog((ctx parsed rem nextBackend)
    when(cnV2GuiIpcCid == cid
      cnV2GuiIpcCid = nil
    )
    unless(tablep(cnV2GuiIpcCtx) && (ctx = cnV2GuiIpcCtx[cid])
      return(nil)
    )
    remove(cid cnV2GuiIpcCtx)

    parsed = if(exitStatus == 0 then cnV2GuiParseResult(ctx->buf) else nil)
    when(parsed
      cnV2GuiHandleParsedResult(parsed ctx->editTarget)
      return(t)
    )

    ;; Failed or crashed backend -> automatically retry next fallback backend
    rem = ctx->remaining
    if(listp(rem) && car(rem) then
      nextBackend = car(rem)
      if(nextBackend == "native" then
        warn("[cnfont_v2] External UTF-8 GUI unavailable (exit=%L); falling back to native Virtuoso form.\n" exitStatus)
        cnV2OpenNativeForm(ctx->editTarget)
      else
        cnV2GuiLaunchFromQueue(rem ctx->initHex ctx->editTarget)
      )
    else
      warn("[cnfont_v2] External UTF-8 GUI failed (exit=%L); falling back to native Virtuoso form.\n" exitStatus)
      cnV2OpenNativeForm(ctx->editTarget)
    )
    return(nil)
  )
)

procedure(cnV2GuiLaunchFromQueue(queue initHex editTarget)
  prog((scriptPath cur backend rest cmd cid)
    scriptPath = cnV2GuiScriptPath()
    cur = queue
    while(cur
      backend = car(cur)
      rest = cdr(cur)
      if(backend == "native" then
        return(cnV2OpenNativeForm(editTarget))
      )
      cmd = if(isFile(scriptPath) && isCallable('ipcBeginProcess) then
        cnV2GuiBuildCmd(backend scriptPath initHex)
      else
        nil
      )
      when(cmd
        cid = car(errset(ipcBeginProcess(cmd "" 'cnV2GuiIpcDataCB 'cnV2GuiIpcErrCB 'cnV2GuiIpcExitCB)))
        when(cid
          cnV2GuiIpcCid = cid
          cnV2GuiIpcCtx[cid] = list(nil
            'buf ""
            'errBuf ""
            'editTarget editTarget
            'initHex initHex
            'backend backend
            'remaining rest
          )
          return(cid)
        )
      )
      cur = rest
    )
    return(cnV2OpenNativeForm(editTarget))
  )
)

;; ----------------------------------------------------------------------------
;; Native Virtuoso Form Field Callbacks & Spec Reader (Fallback Dialog)
;; ----------------------------------------------------------------------------

procedure(cnV2UiOnHeightPresetChange()
  let((f preset val)
    when(boundp('cnV2Form) && cnV2Form && isCallable('hiIsForm) && hiIsForm(cnV2Form)
      f = cnV2Form
      preset = f->cnV2HeightPresetField->value
      if(preset == "Custom" then
        hiSetFieldEnabled(f->cnV2CustomHeightField t)
      else
        val = atof(preset)
        when(numberp(val) && val > 0.0
          f->cnV2CustomHeightField->value = val
        )
        hiSetFieldEnabled(f->cnV2CustomHeightField nil)
      )
    )
  )
)

procedure(cnV2UiReadFormSpec(form)
  let((rawTxt txt font style color preset h just orient ls fb)
    rawTxt = form->cnV2TextField->value
    unless(stringp(rawTxt) rawTxt = "")
    txt = cnV2AsciiEscapesToUtf8(rawTxt)

    font = form->cnV2FontField->value
    unless(stringp(font) && strlen(font) > 0 font = "sarasa-regular")

    style = cnV2UiStyleChoiceToKey(form->cnV2StyleField->value)
    color = cnV2CoreNormalizeColor(form->cnV2ColorField->value)

    preset = form->cnV2HeightPresetField->value
    h = if(preset == "Custom" then form->cnV2CustomHeightField->value else atof(preset))
    unless(numberp(h) && h > 0.0 h = 0.1)

    just = form->cnV2JustifyField->value
    unless(stringp(just) && strlen(just) > 0 just = "lowerLeft")

    orient = form->cnV2OrientField->value
    unless(stringp(orient) && strlen(orient) > 0 orient = "R0")

    ls = form->cnV2LineSpacingField->value
    unless(numberp(ls) && ls > 0.0 ls = 1.25)

    fb = form->cnV2FallbackField->value
    unless(stringp(fb) && strlen(fb) > 0 fb = cnV2DefaultFallback)

    list(nil
      'text txt
      'font font
      'style style
      'color color
      'height float(h)
      'justify just
      'orient orient
      'lineSpacing float(ls)
      'fallback fb
    )
  )
)

;; ----------------------------------------------------------------------------
;; enterPoint Callbacks (Place / Click-Edit / Click-Move / Click-Delete)
;; ----------------------------------------------------------------------------

procedure(cnV2UiPlaceDoneProc(win done pts)
  let((pt cv spec lbl)
    cnV2GhostStop()
    spec = cnV2UiPendingSpec
    cnV2UiPendingSpec = nil
    if(done && listp(pts) && car(pts) && spec then
      pt = car(pts)
      cv = nil
      when(win && isCallable('geGetEditCellView)
        cv = car(errset(geGetEditCellView(win)))
      )
      unless(cv
        cv = car(errset(geGetEditCellView()))
      )
      cond(
        (null(cv)
          warn("[cnfont_v2] No active editable schematic cellView.\n")
        )
        (cv~>mode == "r"
          warn("[cnfont_v2] Current cellView is read-only.\n")
        )
        (t
          lbl = cnV2CreateNote(cv pt spec->text
            ?height spec->height
            ?font spec->font
            ?style spec->style
            ?color spec->color
            ?justify spec->justify
            ?orient spec->orient
            ?lineSpacing spec->lineSpacing
            ?fallback spec->fallback
            ?allowIpc t)
          if(lbl then
            printf("[cnfont_v2] Placed note (%s/%s) at %L.\n" spec->font spec->style pt)
          else
            warn("[cnfont_v2] Failed to create CN Note v2.\n")
          )
        )
      )
    else
      printf("[cnfont_v2] Placement cancelled.\n")
    )
    t
  )
)

procedure(cnV2UiEditPickDoneProc(win done pts)
  let((pt cv hit)
    when(done && listp(pts) && car(pts)
      pt = car(pts)
      cv = if(win && isCallable('geGetWindowCellView) then car(errset(geGetWindowCellView(win))) else car(errset(geGetEditCellView())))
      hit = cnV2HitTest(cv pt)
      if(hit then
        cnV2OpenForm(hit)
      else
        cnV2UiInfoBox("Edit CN Note v2" "No CN Note v2 found at clicked location.")
      )
    )
    t
  )
)

procedure(cnV2UiMoveTargetDoneProc(win done pts)
  let((pt lbl)
    cnV2GhostStop()
    lbl = cnV2UiMoveLbl
    cnV2UiMoveLbl = nil
    when(done && listp(pts) && car(pts) && cnV2IsV2Note(lbl)
      pt = car(pts)
      if(cnV2MoveNote(lbl pt) then
        printf("[cnfont_v2] Moved CN Note v2 to %L.\n" pt)
      else
        warn("[cnfont_v2] Failed to move CN Note v2.\n")
      )
    )
    t
  )
)

procedure(cnV2UiMovePickDoneProc(win done pts)
  let((pt cv hit)
    when(done && listp(pts) && car(pts)
      pt = car(pts)
      cv = if(win && isCallable('geGetWindowCellView) then car(errset(geGetWindowCellView(win))) else car(errset(geGetEditCellView())))
      hit = cnV2HitTest(cv pt)
      if(hit then
        cnV2UiMoveLbl = hit
        when(isCallable('enterPoint)
          let((mprops)
            mprops = cnV2ReadNoteProps(hit)
            when(mprops
              car(errset(cnV2GhostStart(win mprops "Move CN Note v2 Target")))
            )
          )
          enterPoint(
            ?prompts list("Click new anchor point for CN Note v2 (ESC to cancel):")
            ?doneProc "cnV2UiMoveTargetDoneProc"
            ?cmdName "Move CN Note v2 Target"
          )
        )
      else
        cnV2UiInfoBox("Move CN Note v2" "No CN Note v2 found at clicked location.")
      )
    )
    t
  )
)

procedure(cnV2UiDeletePickDoneProc(win done pts)
  let((pt cv hit)
    when(done && listp(pts) && car(pts)
      pt = car(pts)
      cv = if(win && isCallable('geGetWindowCellView) then car(errset(geGetWindowCellView(win))) else car(errset(geGetEditCellView())))
      hit = cnV2HitTest(cv pt)
      if(hit then
        if(cv && cv~>mode == "r" then
          cnV2UiInfoBox("Delete CN Note v2" "Current cellView is read-only.")
        else
          cnV2DeleteNote(hit)
          printf("[cnfont_v2] Deleted CN Note v2.\n")
        )
      else
        cnV2UiInfoBox("Delete CN Note v2" "No CN Note v2 found at clicked location.")
      )
    )
    t
  )
)

procedure(cnV2UiFormCB(form)
  prog((spec editTarget)
    spec = cnV2UiReadFormSpec(form)
    editTarget = cnV2UiEditLbl
    cnV2UiEditLbl = nil
    return(cnV2GuiApplySpec(spec editTarget))
  )
)

procedure(cnV2UiCancelCB(form)
  cnV2UiEditLbl = nil
  t
)

;; ----------------------------------------------------------------------------
;; Modeless Native Virtuoso Form (Fallback) & Primary UTF-8 Dialog Entrypoint
;; ----------------------------------------------------------------------------

procedure(cnV2UiEnsureForm()
  prog((statusField textLbl textField fontField styleField colorField
        hPresetField customHField justField orientField lsField fbField diagBtn fonts)
    unless(cnV2UiAvailable()
      return(nil)
    )
    unless(boundp('cnV2Form) && cnV2Form && isCallable('hiIsForm) && hiIsForm(cnV2Form)
      fonts = cnV2UiFontChoices()
      statusField = hiCreateStringField(
        ?name 'cnV2StatusField
        ?prompt "Plugin Status"
        ?value cnV2UiRuntimeSummary()
        ?editable nil
      )
      textLbl = hiCreateLabel(
        ?name 'cnV2TextLabel
        ?labelText "Text (ASCII or \\uXXXX / \\UXXXXXXXX escapes; raw UTF-8 via cnV2CreateNote):"
      )
      textField = hiCreateMLTextField(
        ?name 'cnV2TextField
        ?prompt ""
        ?value ""
        ?enableWordWrap t
        ?hasVerticalScrollbar t
      )
      fontField = hiCreateCyclicField(
        ?name 'cnV2FontField
        ?prompt "External Font"
        ?choices fonts
        ?value car(fonts)
      )
      styleField = hiCreateCyclicField(
        ?name 'cnV2StyleField
        ?prompt "Render Style"
        ?choices list("stroke (Stick Vector / Native Regular)" "solid (Bold Fill / Native Bold)")
        ?value "stroke (Stick Vector / Native Regular)"
      )
      colorField = hiCreateCyclicField(
        ?name 'cnV2ColorField
        ?prompt "Overlay Color"
        ?choices list("white" "green" "yellow" "cyan" "red")
        ?value "white"
      )
      hPresetField = hiCreateCyclicField(
        ?name 'cnV2HeightPresetField
        ?prompt "Height"
        ?choices list("0.0625" "0.075" "0.1" "0.125" "0.15" "0.2" "0.25" "Custom")
        ?value "0.1"
        ?callback "cnV2UiOnHeightPresetChange()"
      )
      customHField = hiCreateFloatField(
        ?name 'cnV2CustomHeightField
        ?prompt "Custom"
        ?value 0.1
        ?range list(0.01 10.0)
        ?enabled nil
      )
      justField = hiCreateCyclicField(
        ?name 'cnV2JustifyField
        ?prompt "Justify"
        ?choices list("lowerLeft" "centerLeft" "upperLeft"
                      "lowerCenter" "centerCenter" "upperCenter"
                      "lowerRight" "centerRight" "upperRight")
        ?value "lowerLeft"
      )
      orientField = hiCreateCyclicField(
        ?name 'cnV2OrientField
        ?prompt "Orient"
        ?choices list("R0" "R90" "R180" "R270" "MX" "MY")
        ?value "R0"
      )
      lsField = hiCreateFloatField(
        ?name 'cnV2LineSpacingField
        ?prompt "Line Spacing"
        ?value 1.25
        ?range list(0.5 5.0)
      )
      fbField = hiCreateStringField(
        ?name 'cnV2FallbackField
        ?prompt "Fallback Notice"
        ?value cnV2DefaultFallback
      )
      diagBtn = hiCreateButton(
        ?name 'cnV2DiagBtn
        ?buttonText "Status / Fonts..."
        ?callback "cnV2ShowStatus()"
      )
      cnV2Form = hiCreateAppForm(
        ?name 'cnV2Form
        ?formTitle "CN Note v2 (Native Virtuoso Form)"
        ?callback list("cnV2UiFormCB(hiGetCurrentForm())" "cnV2UiCancelCB(hiGetCurrentForm())")
        ?buttonLayout 'OKCancel
        ?dontBlock t
        ?initialSize list(524 476)
        ?fields list(
          list(statusField  10:10  504:28 135)
          list(textLbl      10:46  504:20)
          list(textField    10:68  504:102)
          list(fontField    10:178 286:28 135)
          list(colorField   306:178 208:28 96)
          list(styleField   10:214 504:28 135)
          list(hPresetField 10:250 286:28 135)
          list(customHField 306:250 208:28 96)
          list(justField    10:286 286:28 135)
          list(orientField  306:286 208:28 96)
          list(lsField      10:322 286:28 135)
          list(diagBtn      306:322 208:28)
          list(fbField      10:358 504:28 135)
        )
      )
    )
    return(cnV2Form)
  )
)

procedure(cnV2OpenNativeForm(@optional editLbl)
  prog((f props preset fonts curFont)
    unless(cnV2UiAvailable()
      warn("[cnfont_v2] GUI is unavailable (-nograph); use cnV2CreateNote() / cnV2EditNote().\n")
      return(nil)
    )
    f = cnV2UiEnsureForm()
    unless(f return(nil))

    fonts = cnV2UiFontChoices()
    errset(f->cnV2FontField->choices = fonts)
    f->cnV2StatusField->value = cnV2UiRuntimeSummary()

    if(editLbl then
      editLbl = cnV2ResolveNoteLabel(editLbl)
      props = cnV2ReadNoteProps(editLbl)
      unless(props
        cnV2UiInfoBox("CN Note v2" "Selected object is not a CN Note v2 note.")
        return(nil)
      )
      cnV2UiEditLbl = editLbl
      hiSetFormName(f "Edit CN Note v2 (Native Form)")
      f->cnV2TextField->value = cnV2Utf8ToAsciiEscapes(props->text)
      curFont = props->font
      unless(member(curFont fonts)
        fonts = append(fonts list(curFont))
        errset(f->cnV2FontField->choices = fonts)
      )
      f->cnV2FontField->value = curFont
      f->cnV2StyleField->value = cnV2UiKeyToStyleChoice(props->style)
      f->cnV2ColorField->value = props->color
      preset = cnV2UiHeightToPreset(props->height)
      f->cnV2HeightPresetField->value = preset
      f->cnV2CustomHeightField->value = float(props->height)
      f->cnV2JustifyField->value = props->justify
      f->cnV2OrientField->value = props->orient
      f->cnV2LineSpacingField->value = float(props->lineSpacing)
      f->cnV2FallbackField->value = cnV2Utf8ToAsciiEscapes(props->fallback)
    else
      cnV2UiEditLbl = nil
      hiSetFormName(f "Place CN Note v2 (Native Form)")
      when(stringp(f->cnV2TextField->value)
        f->cnV2TextField->value = cnV2Utf8ToAsciiEscapes(f->cnV2TextField->value)
      )
      unless(member(f->cnV2FontField->value fonts)
        f->cnV2FontField->value = car(fonts)
      )
    )

    cnV2UiOnHeightPresetChange()
    return(hiDisplayForm(f))
  )
)

procedure(cnV2OpenForm(@optional editLbl)
  prog((props action initJson initHex queue)
    unless(cnV2UiAvailable()
      warn("[cnfont_v2] GUI is unavailable (-nograph); use cnV2CreateNote() / cnV2EditNote().\n")
      return(nil)
    )
    props = nil
    when(editLbl
      editLbl = cnV2ResolveNoteLabel(editLbl)
      props = cnV2ReadNoteProps(editLbl)
      unless(props
        cnV2UiInfoBox("CN Note v2" "Selected object is not a CN Note v2 note.")
        return(nil)
      )
    )

    ;; Opt-in escape hatch to native Virtuoso form
    when(cnV2UseNativeForm || (stringp(cnV2GuiBackend) && lowerCase(cnV2GuiBackend) == "native")
      return(cnV2OpenNativeForm(editLbl))
    )

    ;; Prevent duplicate concurrent external GUI dialogs
    when(cnV2GuiIpcCid && isCallable('ipcIsAliveProcess) && car(errset(ipcIsAliveProcess(cnV2GuiIpcCid)))
      warn("[cnfont_v2] CN Note v2 UTF-8 GUI dialog is already open.\n")
      return(nil)
    )

    action = if(editLbl then "edit" else "place")
    initJson = cnV2UiBuildInitJson(action props)
    initHex = cnV2UiUtf8ToHex(initJson)
    queue = cnV2GuiBackendQueue()
    return(cnV2GuiLaunchFromQueue(queue initHex editLbl))
  )
)

;; ----------------------------------------------------------------------------
;; Menu Action Entry Points
;; ----------------------------------------------------------------------------

procedure(cnV2PlaceInteractive()
  cnV2OpenForm(nil)
)

procedure(cnV2FindFirstSelectedNote()
  let((sel hit lbl)
    hit = nil
    when(isCallable('geGetSelSet)
      sel = car(errset(geGetSelSet()))
      foreach(o sel
        when(null(hit)
          lbl = cnV2ResolveNoteLabel(o)
          when(lbl
            hit = lbl
          )
        )
      )
    )
    hit
  )
)

procedure(cnV2EditInteractive()
  let((hit)
    hit = cnV2FindFirstSelectedNote()
    if(hit then
      cnV2OpenForm(hit)
    else
      if(isCallable('enterPoint) then
        enterPoint(
          ?prompts list("Click a CN Note v2 to edit (ESC to cancel):")
          ?doneProc "cnV2UiEditPickDoneProc"
          ?cmdName "Edit CN Note v2"
        )
      else
        cnV2UiInfoBox("Edit CN Note v2" "Select a CN Note v2 or use cnV2EditNote(lbl ...).")
      )
    )
  )
)

procedure(cnV2MoveInteractive()
  let((hit)
    hit = cnV2FindFirstSelectedNote()
    if(hit then
      cnV2UiMoveLbl = hit
      when(isCallable('enterPoint)
        let((mprops)
          mprops = cnV2ReadNoteProps(hit)
          when(mprops
            car(errset(cnV2GhostStart(nil mprops "Move CN Note v2 Target")))
          )
        )
        enterPoint(
          ?prompts list("Click new anchor point for selected CN Note v2 (ESC to cancel):")
          ?doneProc "cnV2UiMoveTargetDoneProc"
          ?cmdName "Move CN Note v2 Target"
        )
      )
    else
      when(isCallable('enterPoint)
        enterPoint(
          ?prompts list("Click a CN Note v2 to move (ESC to cancel):")
          ?doneProc "cnV2UiMovePickDoneProc"
          ?cmdName "Move CN Note v2"
        )
      )
    )
  )
)

procedure(cnV2DeleteInteractive()
  let((sel targets cnt)
    targets = nil
    when(isCallable('geGetSelSet)
      sel = car(errset(geGetSelSet()))
      foreach(o sel
        let((lbl)
          lbl = cnV2ResolveNoteLabel(o)
          when(lbl && !member(lbl targets)
            targets = cons(lbl targets)
          )
        )
      )
    )
    if(targets then
      cnt = 0
      foreach(lbl targets
        when(cnV2DeleteNote(lbl)
          cnt = cnt + 1
        )
      )
      printf("[cnfont_v2] Deleted %d selected CN Note v2 object(s).\n" cnt)
      cnt
    else
      when(isCallable('enterPoint)
        enterPoint(
          ?prompts list("Click a CN Note v2 to delete (ESC to cancel):")
          ?doneProc "cnV2UiDeletePickDoneProc"
          ?cmdName "Delete CN Note v2"
        )
      )
      0
    )
  )
)

procedure(cnV2TogglePreviewAction()
  let((st)
    if(isCallable('cnV2TogglePreview) then
      st = cnV2TogglePreview()
      when(isCallable('avsSetMenuItemText)
        errset(avsSetMenuItemText('cnV2AvsPreview
          sprintf(nil "Toggle Fallback Preview (No-SKILL View) [%s]" if(st then "ON" else "OFF"))))
      )
      printf("[cnfont_v2] Fallback Preview is now %s.\n" if(st then "ON (No-SKILL view)" else "OFF (External TTF view)"))
      st
    else
      warn("[cnfont_v2] cnV2TogglePreview not loaded.\n")
      nil
    )
  )
)

procedure(cnV2RefreshActiveWindow()
  let((w synced)
    w = when(isCallable('hiGetCurrentWindow) car(errset(hiGetCurrentWindow())))
    if(w && isCallable('cnV2IsSchematicWindow) && cnV2IsSchematicWindow(w) && isCallable('cnV2SyncWindow) then
      synced = cnV2SyncWindow(w t t)
      printf("[cnfont_v2] Refreshed active schematic window overlays.\n")
      synced
    else
      cnV2RefreshAllAction()
    )
  )
)

procedure(cnV2RefreshAllAction()
  let((cnt)
    cnt = if(isCallable('cnV2AttachToOpenWindows) then cnV2AttachToOpenWindows() else 0)
    printf("[cnfont_v2] Refreshed %d open schematic window(s).\n" cnt)
    cnt
  )
)

procedure(cnV2UiNativeSlotOrder()
  list("stick" "roman" "gothic" "fixed" "euroStyle" "milSpec" "script" "swedish")
)

procedure(cnV2UiSlotFieldSym(slotName)
  stringToSymbol(strcat("cnV2Slot_" slotName))
)

procedure(cnV2UiActiveOverrideMappingStr()
  prog((val)
    when(isCallable('cnV2VersionAtLeast) && car(errset(cnV2VersionAtLeast(25 1))) &&
         isCallable('envIsVal) && isCallable('envGetVal) &&
         car(errset(envIsVal("graphic" "fontsOverrideMapping")))
      val = car(errset(envGetVal("graphic" "fontsOverrideMapping")))
      when(stringp(val) return(val))
    )
    return("")
  )
)

procedure(cnV2UiFormatSlotTable()
  let((assigns lines slot fk ps mapVal)
    lines = nil
    when(isCallable('cnV2NativeGetSlotAssignments)
      assigns = car(errset(cnV2NativeGetSlotAssignments()))
      when(listp(assigns) && dtpr(assigns)
        lines = cons("" lines)
        lines = cons("--- IC25.1+ Native TrueType OA Font Slots (8) ---" lines)
        foreach(entry assigns
          slot = car(entry)
          fk = cadr(entry)
          ps = caddr(entry)
          if(stringp(fk) && strlen(fk) > 0 then
            lines = cons(
              sprintf(nil "  %-10s -> %-18s (%s)"
                slot fk if(stringp(ps) && strlen(ps) > 0 then ps else "?"))
              lines
            )
          else
            lines = cons(sprintf(nil "  %-10s -> (unassigned)" slot) lines)
          )
        )
        mapVal = cnV2UiActiveOverrideMappingStr()
        lines = cons(
          sprintf(nil "fontsOverrideMapping: %s" if(stringp(mapVal) && strlen(mapVal) > 0 then mapVal else "(empty)"))
          lines
        )
      )
    )
    if(lines then buildString(reverse(lines) "\n") else "")
  )
)

procedure(cnV2ShowStatus()
  let((st slotTbl fullMsg)
    st = cnV2Status(t)
    slotTbl = cnV2UiFormatSlotTable()
    fullMsg = if(stringp(slotTbl) && strlen(slotTbl) > 0 then strcat(st "\n" slotTbl) else st)
    cnV2UiInfoBox("CNFont v2 Status / External Fonts" fullMsg)
  )
)

;; ----------------------------------------------------------------------------
;; Interactive 8-Slot IC25.1+ Native TrueType Manager (fontsOverrideMapping)
;; ----------------------------------------------------------------------------

procedure(cnV2SlotMgrCollectState()
  let((assigns assignTbl eligible choices fk)
    assignTbl = makeTable('cnV2SlotAssignTmp nil)
    assigns = if(isCallable('cnV2NativeGetSlotAssignments) then
                car(errset(cnV2NativeGetSlotAssignments()))
              else
                nil
              )
    eligible = if(isCallable('cnV2NativeEligibleFonts) then
                 car(errset(cnV2NativeEligibleFonts()))
               else
                 nil
               )
    unless(listp(eligible) eligible = nil)
    choices = cons("(none)" copy(eligible))
    when(listp(assigns)
      foreach(entry assigns
        when(listp(entry) && stringp(car(entry))
          fk = cadr(entry)
          when(stringp(fk) && strlen(fk) > 0
            assignTbl[car(entry)] = fk
            unless(member(fk choices)
              choices = append(choices list(fk))
            )
          )
        )
      )
    )
    list(choices assignTbl)
  )
)

procedure(cnV2SlotMgrRefreshFields(f)
  prog((state choices assignTbl slot sym fld val mapStr)
    unless(f && isCallable('hiIsForm) && hiIsForm(f)
      return(nil)
    )
    state = cnV2SlotMgrCollectState()
    choices = car(state)
    assignTbl = cadr(state)
    foreach(slot cnV2UiNativeSlotOrder()
      sym = cnV2UiSlotFieldSym(slot)
      fld = get(f sym)
      when(fld
        val = assignTbl[slot]
        unless(stringp(val) && strlen(val) > 0 && member(val choices)
          val = "(none)"
        )
        when(member("(none)" fld->choices)
          errset(fld->value = "(none)")
        )
        errset(fld->choices = choices)
        errset(fld->value = val)
      )
    )
    when(get(f 'cnV2SlotStatusField)
      f->cnV2SlotStatusField->value = cnV2UiRuntimeSummary()
    )
    when(get(f 'cnV2SlotMappingField)
      mapStr = cnV2UiActiveOverrideMappingStr()
      f->cnV2SlotMappingField->value = if(stringp(mapStr) && strlen(mapStr) > 0 then mapStr else "(empty)")
    )
    return(t)
  )
)

procedure(cnV2SlotMgrApplyCB(form)
  prog((pairs slot sym fld val res)
    unless(form && isCallable('hiIsForm) && hiIsForm(form)
      return(nil)
    )
    pairs = nil
    foreach(slot cnV2UiNativeSlotOrder()
      sym = cnV2UiSlotFieldSym(slot)
      fld = get(form sym)
      val = if(fld then fld->value else "(none)")
      when(!stringp(val) || strlen(val) == 0 || val == "(none)"
        val = nil
      )
      pairs = cons(list(slot val) pairs)
    )
    pairs = reverse(pairs)
    if(isCallable('cnV2NativeAssignSlots) then
      res = car(errset(cnV2NativeAssignSlots(pairs)))
      cnV2SlotMgrRefreshFields(form)
      when(isCallable('avsSetMenuItemText)
        errset(avsSetMenuItemText('cnV2AvsEngine cnV2UiRenderModeMenuText()))
      )
      printf("[cnfont_v2] Updated Native TTF 8-slot fontsOverrideMapping: %s\n"
        cnV2UiActiveOverrideMappingStr())
      return(res)
    else
      warn("[cnfont_v2] cnV2NativeAssignSlots is unavailable.\n")
      return(nil)
    )
  )
)

procedure(cnV2SlotMgrCancelCB(form)
  t
)

procedure(cnV2SlotMgrEnsureForm()
  prog((state choices assignTbl hintLbl fields idx y slot sym val fld statusFld mapFld mapStr)
    unless(cnV2UiAvailable()
      return(nil)
    )
    unless(boundp('cnV2SlotMgrForm) && cnV2SlotMgrForm && isCallable('hiIsForm) && hiIsForm(cnV2SlotMgrForm)
      state = cnV2SlotMgrCollectState()
      choices = car(state)
      assignTbl = cadr(state)

      hintLbl = hiCreateLabel(
        ?name 'cnV2SlotHintLbl
        ?labelText "Assign up to 8 IC25.1+ Native TTF OA slots (unmapped fonts auto-use Vector Overlay):"
      )
      fields = list(list(hintLbl list(10 10) list(540 24)))
      idx = 0
      foreach(slot cnV2UiNativeSlotOrder()
        idx = idx + 1
        y = 42 + (idx - 1) * 34
        sym = cnV2UiSlotFieldSym(slot)
        val = assignTbl[slot]
        unless(stringp(val) && strlen(val) > 0 && member(val choices)
          val = "(none)"
        )
        fld = hiCreateCyclicField(
          ?name sym
          ?prompt sprintf(nil "Slot %d (%s)" idx slot)
          ?choices choices
          ?value val
        )
        fields = append(fields list(list(fld list(10 y) list(540 28) 150)))
      )

      statusFld = hiCreateStringField(
        ?name 'cnV2SlotStatusField
        ?prompt "Render Status"
        ?value cnV2UiRuntimeSummary()
        ?editable nil
      )
      mapStr = cnV2UiActiveOverrideMappingStr()
      mapFld = hiCreateStringField(
        ?name 'cnV2SlotMappingField
        ?prompt "fontsOverrideMapping"
        ?value if(stringp(mapStr) && strlen(mapStr) > 0 then mapStr else "(empty)")
        ?editable nil
      )
      fields = append(fields list(
        list(statusFld list(10 322) list(540 28) 150)
        list(mapFld    list(10 356) list(540 28) 150)
      ))

      cnV2SlotMgrForm = hiCreateAppForm(
        ?name 'cnV2SlotMgrForm
        ?formTitle "CN Note - Manage Native TTF Slots (8)"
        ?callback list("cnV2SlotMgrApplyCB(hiGetCurrentForm())" "cnV2SlotMgrCancelCB(hiGetCurrentForm())")
        ?buttonLayout 'OKCancelApply
        ?dontBlock t
        ?initialSize list(560 440)
        ?fields fields
      )
    )
    return(cnV2SlotMgrForm)
  )
)

procedure(cnV2OpenSlotManager()
  prog((f)
    unless(cnV2UiAvailable()
      warn("[cnfont_v2] GUI is unavailable (-nograph); use cnV2NativeAssignSlots().\n")
      return(nil)
    )
    unless(isCallable('cnV2VersionAtLeast) && car(errset(cnV2VersionAtLeast(25 1)))
      cnV2UiInfoBox(
        "CN Note - Native TTF Slots (8)"
        "IC25.1+ Native TrueType 8-slot fontsOverrideMapping requires Virtuoso IC25.1 or newer.\nOn Pre-IC25.1, all registered fonts render automatically via External TTF Vector Overlays."
        'cnV2SlotMgrInfoBox
      )
      return(nil)
    )
    when(isCallable('cnV2NativeAutoInit) &&
         (!isCallable('cnV2NativeIsReady) || !car(errset(cnV2NativeIsReady())))
      car(errset(cnV2NativeAutoInit()))
    )
    f = cnV2SlotMgrEnsureForm()
    unless(f return(nil))
    cnV2SlotMgrRefreshFields(f)
    return(hiDisplayForm(f))
  )
)

;; ----------------------------------------------------------------------------
;; Schematic Editor "CN Note v2" Pulldown Menu
;; ----------------------------------------------------------------------------

procedure(cnV2BuildSchMenu()
  prog((itPlace itEdit itMove itDel itPrev itRef itNat itStat)
    unless(isCallable('hiCreatePulldownMenu) && isCallable('hiCreateMenuItem)
      return(nil)
    )
    when(boundp('cnV2PulldownMenu) && cnV2PulldownMenu && isCallable('hiIsMenu) && hiIsMenu(cnV2PulldownMenu)
      return(cnV2PulldownMenu)
    )
    itPlace = hiCreateMenuItem(
      ?name 'cnV2MenuPlace
      ?itemText "Place CN Note..."
      ?callback "cnV2PlaceInteractive()"
    )
    itEdit = hiCreateMenuItem(
      ?name 'cnV2MenuEdit
      ?itemText "Edit CN Note (Click / Selected)..."
      ?callback "cnV2EditInteractive()"
    )
    itMove = hiCreateMenuItem(
      ?name 'cnV2MenuMove
      ?itemText "Move CN Note (Click)..."
      ?callback "cnV2MoveInteractive()"
    )
    itDel = hiCreateMenuItem(
      ?name 'cnV2MenuDelete
      ?itemText "Delete CN Note (Click / Selected)"
      ?callback "cnV2DeleteInteractive()"
    )
    itPrev = hiCreateMenuItem(
      ?name 'cnV2MenuPreview
      ?itemText "Toggle Fallback Preview (No-SKILL View)"
      ?callback "cnV2TogglePreviewAction()"
    )
    itRef = hiCreateMenuItem(
      ?name 'cnV2MenuRefresh
      ?itemText "Refresh Chinese Overlays"
      ?callback "cnV2RefreshAllAction()"
    )
    itNat = hiCreateMenuItem(
      ?name 'cnV2MenuNativeForm
      ?itemText "Native Virtuoso Form (Fallback)..."
      ?callback "cnV2OpenNativeForm(nil)"
    )
    itStat = hiCreateMenuItem(
      ?name 'cnV2MenuStatus
      ?itemText "Status / External Fonts..."
      ?callback "cnV2ShowStatus()"
    )
    cnV2PulldownMenu = hiCreatePulldownMenu(
      'cnV2PulldownMenu
      "CN Note v2"
      list(itPlace itEdit itMove itDel itPrev itRef itNat itStat)
    )
    return(cnV2PulldownMenu)
  )
)

procedure(cnV2MenuTrig(args)
  let((m want)
    want = and(
      (!boundp('cnV2Active) || cnV2Active)
      boundp('cnV2EnableBannerMenu)
      cnV2EnableBannerMenu
      !(boundp('avsUnifiedMenuActive) && avsUnifiedMenuActive)
    )
    if(!want then
      nil
    else
      m = car(errset(cnV2BuildSchMenu()))
      if(m then list(m) else nil)
    )
  )
)

procedure(cnV2AttachMenuToWindow(@optional win)
  prog((w m menus)
    unless(boundp('cnV2EnableBannerMenu) && cnV2EnableBannerMenu &&
           !(boundp('avsUnifiedMenuActive) && avsUnifiedMenuActive)
      return(nil)
    )
    unless(cnV2UiAvailable() && isCallable('hiInsertBannerMenu) && isCallable('hiGetBannerMenus)
      return(nil)
    )
    w = if(win then win else car(errset(hiGetCurrentWindow())))
    unless(w return(nil))
    m = cnV2BuildSchMenu()
    unless(m return(nil))
    menus = car(errset(hiGetBannerMenus(w)))
    unless(member('cnV2PulldownMenu menus)
      car(errset(hiInsertBannerMenu(w m length(menus))))
    )
    return(t)
  )
)

procedure(cnV2DetachMenuFromOpenWindows()
  let((wins menus idx)
    when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) &&
         isCallable('hiGetWindowList) && isCallable('hiGetBannerMenus) && isCallable('hiDeleteBannerMenu)
      wins = car(errset(hiGetWindowList()))
      foreach(w wins
        menus = car(errset(hiGetBannerMenus(w)))
        when(member('cnV2PulldownMenu menus)
          idx = length(menus) - length(member('cnV2PulldownMenu menus))
          errset(hiDeleteBannerMenu(w idx))
        )
      )
    )
    t
  )
)


;; ----------------------------------------------------------------------------
;; Native Schematic Note Form Jump Button (N / Shift+N / Shift+L Integration)
;; ----------------------------------------------------------------------------

unless(boundp('cnV2SavedBindKeys) && tablep(cnV2SavedBindKeys)
  cnV2SavedBindKeys = makeTable('cnV2SavedBindKeys nil)
)

procedure(cnV2NoteBindKeyPrefix()
  "cnV2PreNoteKey() "
)

procedure(cnV2NoteBindKeyDefaults()
  list(
    list("<Key>n"       "schHiCreateNoteShape()")
    list("Shift<Key>n"  "schHiCreateNoteLabel()")
    list("Shift<Key>l"  "schHiCreateNoteLabel()")
  )
)

procedure(cnV2StripSubstr(str needle)
  let((res pos nlen slen before after)
    if(!stringp(str) || !stringp(needle) || strlen(needle) == 0 then
      if(stringp(str) then str else "")
    else
      res = str
      nlen = strlen(needle)
      while((pos = index(res needle))
        slen = strlen(res)
        before = substring(res 1 slen - strlen(pos))
        after = substring(pos nlen + 1 strlen(pos) - nlen)
        res = strcat(before after)
      )
      res
    )
  )
)

procedure(cnV2InjectButtonIntoForm(formSym)
  prog((f btn)
    unless(cnV2UiAvailable() && boundp(formSym)
      return(nil)
    )
    f = symeval(formSym)
    unless(f && isCallable('hiIsForm) && hiIsForm(f)
      return(nil)
    )
    when(member('cnV2NoteJumpBtn f->fieldList)
      return(t)
    )
    unless(isCallable('hiCreateButton)
      return(nil)
    )
    btn = hiCreateButton(
      ?name 'cnV2NoteJumpBtn
      ?buttonText "CN Note v2 (Chinese)..."
      ?callback "cnV2JumpFromNativeNoteForm()"
    )
    if(f->_layoutType == 'hiLayoutForm && isCallable('hiInsertItemToLayout) then
      car(errset(hiInsertItemToLayout(f btn ?index 0)))
    else
      when(isCallable('hiAddField)
        car(errset(hiAddField(f btn)))
      )
    )
    return(member('cnV2NoteJumpBtn f->fieldList) != nil)
  )
)

procedure(cnV2EnsureNoteFormButtons()
  let((ok1 ok2)
    when((!boundp('cnV2Active) || cnV2Active) &&
         (!boundp('cnV2NoteButtonEnabled) || cnV2NoteButtonEnabled)
      ok1 = cnV2InjectButtonIntoForm('schCreateNoteLabelForm)
      ok2 = cnV2InjectButtonIntoForm('schCreateNoteShapeForm)
      or(ok1 ok2)
    )
  )
)

procedure(cnV2ToggleNoteButton()
  cnV2NoteButtonEnabled = !cnV2NoteButtonEnabled
  if(cnV2NoteButtonEnabled then
    cnV2EnsureNoteFormButtons()
    cnV2InstallNoteBindKeys()
    printf("[cnfont_v2] Native N / Shift+N jump button is now ON.\n")
  else
    cnV2RemoveNoteFormButtons()
    cnV2RestoreNoteBindKeys()
    printf("[cnfont_v2] Native N / Shift+N jump button is now OFF.\n")
  )
  when(isCallable('avsSetMenuItemText)
    errset(avsSetMenuItemText('cnV2AvsToggleBtn
      sprintf(nil "Toggle Native N / Shift+N Button [%s]" if(cnV2NoteButtonEnabled then "ON" else "OFF"))))
  )
  cnV2NoteButtonEnabled
)

procedure(cnV2RemoveNoteFormButtons()
  let((f)
    when(isCallable('hiDeleteField) && isCallable('hiIsForm)
      foreach(formSym list('schCreateNoteLabelForm 'schCreateNoteShapeForm)
        when(boundp(formSym)
          f = symeval(formSym)
          when(f && hiIsForm(f) && member('cnV2NoteJumpBtn f->fieldList)
            errset(hiDeleteField(f 'cnV2NoteJumpBtn))
          )
        )
      )
    )
    t
  )
)

procedure(cnV2JumpFromNativeNoteForm()
  when(isCallable('cancelEnterFun)
    errset(cancelEnterFun())
  )
  if(isCallable('hiRegTimer) then
    errset(hiRegTimer("cnV2OpenForm(nil)" 0))
  else
    cnV2OpenForm(nil)
  )
  t
)

procedure(cnV2PreNoteKey()
  when(!boundp('cnV2Active) || cnV2Active
    cnV2EnsureNoteFormButtons()
    when(isCallable('hiRegTimer)
      errset(hiRegTimer("cnV2EnsureNoteFormButtons()" 0))
    )
  )
  t
)

procedure(cnV2InstallNoteBindKeys()
  prog((pfx cur baseCmd newCmd k defCmd)
    unless(!boundp('cnV2NoteButtonEnabled) || cnV2NoteButtonEnabled
      return(nil)
    )
    unless(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) &&
           isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      return(nil)
    )
    pfx = cnV2NoteBindKeyPrefix()
    foreach(entry cnV2NoteBindKeyDefaults()
      k = car(entry)
      defCmd = cadr(entry)
      cur = car(errset(hiGetBindKey("Schematics" k)))
      unless(stringp(cur) && strlen(cur) > 0
        cur = defCmd
      )
      unless(index(cur pfx)
        unless(stringp(cnV2SavedBindKeys[k])
          cnV2SavedBindKeys[k] = cur
        )
        newCmd = strcat(pfx cur)
        errset(hiSetBindKey("Schematics" k newCmd))
      )
    )
    return(t)
  )
)

procedure(cnV2RestoreNoteBindKeys()
  prog((pfx cur cleaned k defCmd)
    unless(isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      return(nil)
    )
    pfx = cnV2NoteBindKeyPrefix()
    foreach(entry cnV2NoteBindKeyDefaults()
      k = car(entry)
      defCmd = cadr(entry)
      cur = car(errset(hiGetBindKey("Schematics" k)))
      when(stringp(cur) && index(cur pfx)
        cleaned = cnV2StripSubstr(cur pfx)
        when(strlen(cleaned) == 0
          cleaned = if(stringp(cnV2SavedBindKeys[k]) then cnV2SavedBindKeys[k] else defCmd)
        )
        errset(hiSetBindKey("Schematics" k cleaned))
      )
      when(tablep(cnV2SavedBindKeys)
        remove(k cnV2SavedBindKeys)
      )
    )
    return(t)
  )
)


;; ----------------------------------------------------------------------------
;; Native <Key>q Edit Interception (Shared avsRegisterQHandler + Standalone)
;; ----------------------------------------------------------------------------

procedure(cnV2QBindKeyApps()
  let((raw valid apps)
    if(isCallable('hiGetBindKeyPrefixList) then
      raw = car(errset(hiGetBindKeyPrefixList()))
      valid = setof(p raw stringp(p))
      apps = setof(c list("Schematics" "Schematics XL" "Schematics_XL") member(c valid))
      if(dtpr(apps) then apps else list("Schematics"))
    else
      list("Schematics")
    )
  )
)

procedure(cnV2HandleQ()
  prog((sel lbl)
    unless((!boundp('cnV2Active) || cnV2Active) &&
           (!boundp('cnV2QHookEnabled) || cnV2QHookEnabled)
      return(nil)
    )
    unless(isCallable('geGetSelSet)
      return(nil)
    )
    sel = car(errset(geGetSelSet()))
    when(dtpr(sel) && length(sel) == 1
      lbl = cnV2ResolveNoteLabel(car(sel))
      when(lbl
        cnV2OpenForm(lbl)
        return(t)
      )
    )
    return(nil)
  )
)

procedure(cnV2StandaloneQDispatch()
  prog((origCmd app)
    when(cnV2HandleQ()
      return(t)
    )
    origCmd = nil
    when(tablep(cnV2SavedQBindKeys)
      foreach(app cnV2QBindKeyApps()
        when(null(origCmd) && stringp(cnV2SavedQBindKeys[app]) && strlen(cnV2SavedQBindKeys[app]) > 0
          origCmd = cnV2SavedQBindKeys[app]
        )
      )
    )
    unless(stringp(origCmd) && strlen(origCmd) > 0 && origCmd != "cnV2StandaloneQDispatch()"
      origCmd = "schHiObjectProperty()"
    )
    return(car(errset(evalstring(origCmd))))
  )
)

procedure(cnV2InstallQHook()
  prog((app cur)
    unless((!boundp('cnV2Active) || cnV2Active) &&
           (!boundp('cnV2QHookEnabled) || cnV2QHookEnabled)
      return(nil)
    )
    ;; Preferred path: share <Key>q cleanly through AwesomeVirtuosoSkills loader.il
    if(boundp('avsUnifiedMenuActive) && avsUnifiedMenuActive && isCallable('avsRegisterQHandler) then
      errset(avsRegisterQHandler("cn_note" 'cnV2HandleQ 20))
      cnV2QHookInstalled = 'avs
      return(t)
    )
    ;; Standalone fallback: safely chain-wrap <Key>q without clobbering other skills
    unless(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) &&
           isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      return(nil)
    )
    foreach(app cnV2QBindKeyApps()
      cur = car(errset(hiGetBindKey(app "<Key>q")))
      when(stringp(cur) && strlen(cur) > 0 && cur != "cnV2StandaloneQDispatch()"
        unless(stringp(cnV2SavedQBindKeys[app])
          cnV2SavedQBindKeys[app] = cur
        )
        errset(hiSetBindKey(app "<Key>q" "cnV2StandaloneQDispatch()"))
      )
      when((!stringp(cur) || strlen(cur) == 0) && app == "Schematics"
        unless(stringp(cnV2SavedQBindKeys[app])
          cnV2SavedQBindKeys[app] = "schHiObjectProperty()"
        )
        errset(hiSetBindKey(app "<Key>q" "cnV2StandaloneQDispatch()"))
      )
    )
    cnV2QHookInstalled = 'standalone
    return(t)
  )
)

procedure(cnV2UninstallQHook()
  prog((app cur orig)
    when(isCallable('avsUnregisterQHandler)
      errset(avsUnregisterQHandler("cn_note"))
    )
    when(tablep(cnV2SavedQBindKeys) && isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      foreach(app copy(cnV2SavedQBindKeys->?)
        orig = cnV2SavedQBindKeys[app]
        cur = car(errset(hiGetBindKey(app "<Key>q")))
        when(cur == "cnV2StandaloneQDispatch()" && stringp(orig) && strlen(orig) > 0
          errset(hiSetBindKey(app "<Key>q" orig))
        )
        remove(app cnV2SavedQBindKeys)
      )
    )
    cnV2QHookInstalled = nil
    return(t)
  )
)

procedure(cnV2ToggleQHook()
  cnV2QHookEnabled = !cnV2QHookEnabled
  if(cnV2QHookEnabled then
    cnV2InstallQHook()
    printf("[cnfont_v2] Native 'q' edit interception is now ON.\n")
  else
    cnV2UninstallQHook()
    printf("[cnfont_v2] Native 'q' edit interception is now OFF.\n")
  )
  when(isCallable('avsSetMenuItemText)
    errset(avsSetMenuItemText('cnV2AvsToggleQ
      sprintf(nil "Toggle 'q' Edit Interception [%s]" if(cnV2QHookEnabled then "ON" else "OFF"))))
  )
  cnV2QHookEnabled
)

;; ----------------------------------------------------------------------------
;; AwesomeVirtuosoSkills Unified Loader Integration & Native Help Text
;; ----------------------------------------------------------------------------

procedure(cnV2CycleRenderEngine()
  let((cur nxt eff lbl)
    cur = cnV2UiEngineToSym(if(boundp('cnV2RenderEngine) then cnV2RenderEngine else 'auto))
    nxt = cond(
      (cur == 'auto    'native)
      (cur == 'native  'overlay)
      (t               'auto)
    )
    cnV2RenderEngine = nxt
    when((nxt == 'native || nxt == 'auto) && isCallable('cnV2NativeAutoInit) &&
         (!isCallable('cnV2NativeIsReady) || !car(errset(cnV2NativeIsReady())))
      car(errset(cnV2NativeAutoInit()))
    )
    eff = cnV2UiResolveEffectiveEngine(nxt)
    ;; Live re-render all open schematics (including read-only cellViews, zero DB mutation)
    cond(
      (isCallable('cnV2RefreshAllOpenWindows)
        car(errset(cnV2RefreshAllOpenWindows()))
      )
      (isCallable('cnV2RefreshAllAction)
        car(errset(cnV2RefreshAllAction()))
      )
    )
    lbl = cnV2UiRenderModeMenuText()
    when(isCallable('avsSetMenuItemText)
      errset(avsSetMenuItemText('cnV2AvsEngine lbl))
    )
    printf("[cnfont_v2] %s (effective: %s).\n"
      lbl
      if(eff == 'native then "IC25.1+ Native TrueType" else "Pre-IC25.1 External TTF Vector Overlay"))
    nxt
  )
)

procedure(cnV2ShowNativeSetupGuide()
  let((guide)
    guide = if(isCallable('cnV2NativeInstallGuide) then
      car(errset(cnV2NativeInstallGuide()))
    else
      nil
    )
    unless(stringp(guide) && strlen(guide) > 0
      guide = buildString(list(
        "CN Note - IC25.1+ Native TrueType Setup Guide"
        ""
        "On Virtuoso IC25.1+, CN Note automatically detects Native TrueType"
        "support (graphic fontsOverrideEnable / fontsOverrideMapping) and"
        "applies a temporary variable-font filter when the session is clean."
        ""
        "If Virtuoso started with a variable CJK font active, CN Note safely"
        "falls back to Pre-IC25.1 External TTF Vector Overlay mode."
        "Install a static CJK font (such as Sarasa UI SC Regular / Bold) and"
        "restart Virtuoso with FONTCONFIG_FILE pointing to a reject-VF config"
        "to enable zero-overlay IC25.1+ Native TrueType labels automatically."
      ) "\n")
    )
    cnV2UiInfoBox("CN Note - Native TTF Setup Guide (IC25.1+)" guide 'cnV2NativeGuideBox)
  )
)

procedure(cnV2HelpText()
  buildString(list(
    "CN Note - Automatic Compatibility Layer for Chinese Schematic Notes"
    ""
    "Universal Portable Storage + Automatic Version Adaptation:"
    "  - Every note is stored in one portable OA format (invisible 2D hitbox +"
    "    fitted ASCII fallback notice, zero border when unselected, crisp native"
    "    selection highlight when clicked, schCheck -> 0 errors, 0 warnings)."
    "  - On IC25.1+ (when ready): renders multi-font anti-aliased Native TrueType"
    "    across up to 8 configurable OA font slots (Manage Native TTF Slots),"
    "    auto-falling back per-note to Vector Overlay for custom mid-session TTFs."
    "  - Live borderless yellow cursor-following placement preview during click."
    "  - On IC6.1 / IC23.1 (or fallback): automatically renders the exact same"
    "    notes as External TTF Vector Overlays (zero DB edits)."
    "  - Live toggle anytime: Settings -> Render Mode switches all open"
    "    schematics instantaneously between Auto, Native TTF, and Overlay."
    "  - Without SKILL loaded: shows clean ASCII fallback notices."
    ""
    "Daily Native Cadence Workflow:"
    "  Place  : Press Shift+N, N, or Shift+L, then click 'CN Note v2 (Chinese)...'"
    "           inside the native Virtuoso Note form (or run cnV2PlaceInteractive())."
    "  Edit   : Click or box-select a note (tight bbox), then press 'q'."
    "  Move   : Press 'm' (stretch/move) or 'Shift+M' (move) on the selected note."
    "  Copy   : Press 'c' on the selected note (overlays sync automatically)."
    "  Delete : Press 'Del' or 'BackSpace' (0 orphans; 'u' undoes cleanly)."
    ""
    "Custom Fonts:"
    "  - Plug in any TTF/OTF/TTC font via cnV2RegisterFont(key path)."
  ) "\n")
)

procedure(cnV2BuildLoaderItems()
  let((prevLbl engLbl btnLbl qLbl)
    prevLbl = sprintf(nil "Toggle Fallback Preview (No-SKILL View) [%s]"
                if(cnV2PreviewFallback then "ON" else "OFF"))
    engLbl  = cnV2UiRenderModeMenuText()
    btnLbl  = sprintf(nil "Toggle Native N / Shift+N Button [%s]"
                if(cnV2NoteButtonEnabled then "ON" else "OFF"))
    qLbl    = sprintf(nil "Toggle 'q' Edit Interception [%s]"
                if(cnV2QHookEnabled then "ON" else "OFF"))
    list(
      list('cnV2AvsRefresh "Refresh Chinese Overlays" "cnV2RefreshActiveWindow()")
      list('cnV2AvsPreview prevLbl "cnV2TogglePreviewAction()")
      'sep
      list('submenu 'cnV2SettingsSub "Settings"
        list(
          list('cnV2AvsEngine    engLbl "cnV2CycleRenderEngine()")
          list('cnV2AvsSlots     "Manage Native TTF Slots (8)..." "cnV2OpenSlotManager()")
          list('cnV2AvsToggleBtn btnLbl "cnV2ToggleNoteButton()")
          list('cnV2AvsToggleQ   qLbl   "cnV2ToggleQHook()")
          list('cnV2AvsNativeFrm "Native Virtuoso Form (Fallback)..." "cnV2OpenNativeForm(nil)")
          list('cnV2AvsStatus    "Status / External Fonts..." "cnV2ShowStatus()")
          list('cnV2AvsGuide     "Native TTF Setup Guide (IC25.1+)..." "cnV2ShowNativeSetupGuide()")
          'sep
          list('cnV2AvsDisable   "Disable This Skill" "avsDefer(\"avsDisableSkill('cn_note)\")")
        )
      )
    )
  )
)

procedure(cnV2RegisterWithLoader()
  when(boundp('avsUnifiedMenuActive) && avsUnifiedMenuActive && isCallable('avsRegisterSkill)
    avsRegisterSkill(list(nil
      'id          'cn_note
      'label       "CN Note"
      'version     "2.2"
      'description "Unified IC25.1+ Native TrueType / Pre-IC25.1 External TTF Chinese notes"
      'itemsFn     'cnV2BuildLoaderItems
      'enableFn    'cnV2EnablePlugin
      'disableFn   'cnV2Uninstall
      'helpText    cnV2HelpText()
      'viewTypes   list("schematic" "schematicSymbol")
      'enabled     (cnV2Active != nil)
    ))
  )
)
