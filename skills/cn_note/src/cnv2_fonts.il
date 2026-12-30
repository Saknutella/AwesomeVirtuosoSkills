;;; ============================================================================
;;; cnv2_fonts.il — External TTF Font Registry, .vdat Cache & IPC Loader (v2)
;;; ============================================================================
;;; 100% Pre-IC25.1 SKILL compatible (IC6.1 / IC23.1+); ZERO IC25.1 APIs.
;;;
;;; .vdat Cache Contract (read lazily via infile + lineread + close):
;;;   ((meta (fontKey "sarasa-regular") (style "stroke"|"solid")
;;;          (upm 1000) (ascent 880) (descent -120) (lineHeight 1000)
;;;          (spaceAdv 500) (source "/path/to/font.ttf"))
;;;    (glyphs
;;;      (cp adv geom) ...))
;;;   - stroke geom: (((x0 y0) (x1 y1) ...) ...) or nil
;;;   - solid  geom: ((x0 y0 x1 y1) ...)         or nil
;;;
;;; --ipc-render CLI Contract:
;;;   <python> <cnV2RootDir>/tools/ttf_vectorize.py --ipc-render \
;;;     --font <path> --ttc-index <idx> --style <stroke|solid> --cps <cp1,cp2,...>
;;;   -> stdout: ((meta ...) (glyphs (cp adv geom) ...))
;;;
;;; Public API:
;;;   cnV2RegisterFont(fontKey ttfPath @key ttcIndex strokeCache solidCache)
;;;   cnV2InitDefaultFonts()
;;;   cnV2ListFonts()
;;;   cnV2GetFontInfo(fontKey)
;;;   cnV2EnsureFontCache(fontKey style)
;;;   cnV2GetFontMeta(fontKey style)
;;;   cnV2FetchGlyphs(fontKey style codepoints @optional allowIpc)
;;;   cnV2GetGlyph(fontKey style cp)
;;;   cnV2ClearFontCache()
;;;   cnV2FontStatus()
;;; ============================================================================

;; ----------------------------------------------------------------------------
;; 1. Global State (reload-safe; never use 'unbound as a SKILL sentinel!)
;; ----------------------------------------------------------------------------

unless(boundp('cnV2RootDir) && stringp(cnV2RootDir) && strlen(cnV2RootDir) > 0
  cnV2RootDir = "."
)

unless(boundp('cnV2ToolsDir)
  cnV2ToolsDir = nil
)

unless(boundp('cnV2CacheDir)
  cnV2CacheDir = nil
)

unless(boundp('cnV2RealpathCache) && tablep(cnV2RealpathCache)
  cnV2RealpathCache = makeTable('cnV2RealpathCache nil)
)

procedure(cnV2GetToolsDir()
  if(boundp('cnV2ToolsDir) && stringp(cnV2ToolsDir) && strlen(cnV2ToolsDir) > 0 then
    cnV2ToolsDir
  else
    strcat(cnV2RootDir "/tools")
  )
)

procedure(cnV2GetCacheDir()
  if(boundp('cnV2CacheDir) && stringp(cnV2CacheDir) && strlen(cnV2CacheDir) > 0 then
    cnV2CacheDir
  else
    strcat(cnV2RootDir "/cache")
  )
)

unless(boundp('cnV2Fonts) && tablep(cnV2Fonts)
  cnV2Fonts = makeTable('cnV2Fonts nil)
)

unless(boundp('cnV2FontOrder) && listp(cnV2FontOrder)
  cnV2FontOrder = nil
)

unless(boundp('cnV2GlyphCache) && tablep(cnV2GlyphCache)
  cnV2GlyphCache = makeTable('cnV2GlyphCache nil)
)

unless(boundp('cnV2MetaCache) && tablep(cnV2MetaCache)
  cnV2MetaCache = makeTable('cnV2MetaCache nil)
)

unless(boundp('cnV2CacheLoaded) && tablep(cnV2CacheLoaded)
  cnV2CacheLoaded = makeTable('cnV2CacheLoaded nil)
)

unless(boundp('cnV2PythonExe)
  cnV2PythonExe = nil
)

unless(boundp('cnV2PythonDetected)
  cnV2PythonDetected = 'cnV2Unset
)

;; ----------------------------------------------------------------------------
;; 2. Style, Metadata & Cache Key Helpers
;; ----------------------------------------------------------------------------

procedure(cnV2NormalizeStyle(style)
  let((s)
    cond(
      (null(style) s = "stroke")
      (symbolp(style) s = lowerCase(symbolToString(style)))
      (stringp(style) s = lowerCase(style))
      (t s = "stroke")
    )
    if(strncmp(s "solid" 5) == 0 then "solid" else "stroke")
  )
)

procedure(cnV2CacheKey(fontKey style)
  sprintf(nil "%s:%s" fontKey cnV2NormalizeStyle(style))
)

procedure(cnV2DefaultMeta()
  list(nil
    'upm 1000
    'ascent 880
    'descent -120
    'lineHeight 1000
    'spaceAdv 500
    'source nil
  )
)

procedure(cnV2ParseMetaAlist(metaAlist)
  let((getVal upm asc desc lh sp src)
    getVal = lambda((k def)
      let((e)
        e = when(dtpr(metaAlist) assoc(k metaAlist))
        if(dtpr(e) && cadr(e) != nil then cadr(e) else def)
      )
    )
    upm = funcall(getVal 'upm 1000)
    unless(numberp(upm) && upm > 0 upm = 1000)
    asc = funcall(getVal 'ascent round(upm * 0.88))
    unless(numberp(asc) asc = round(upm * 0.88))
    desc = funcall(getVal 'descent asc - upm)
    unless(numberp(desc) desc = asc - upm)
    lh = funcall(getVal 'lineHeight asc - desc)
    unless(numberp(lh) && lh > 0 lh = upm)
    sp = funcall(getVal 'spaceAdv max(1 round(upm * 0.5)))
    unless(numberp(sp) && sp > 0 sp = max(1 round(upm * 0.5)))
    src = funcall(getVal 'source nil)
    list(nil
      'upm upm
      'ascent asc
      'descent desc
      'lineHeight lh
      'spaceAdv sp
      'source src
    )
  )
)

;; ----------------------------------------------------------------------------
;; 3. External Font Registry
;; ----------------------------------------------------------------------------

procedure(cnV2RunReadlink(target)
  prog((cmd cid chunks chunk done tries out line)
    unless(stringp(target) && strlen(target) > 0 &&
           isCallable('ipcBeginProcess) && isCallable('ipcWaitForProcess) &&
           isCallable('ipcReadProcess) && isCallable('ipcKillProcess)
      return(nil)
    )
    cmd = sprintf(nil "readlink -f '%s' 2>/dev/null" target)
    cid = car(errset(ipcBeginProcess(cmd)))
    unless(cid return(nil))
    errset(ipcWaitForProcess(cid))
    chunks = nil
    done = nil
    tries = 0
    while(!done && tries < 5
      chunk = car(errset(ipcReadProcess(cid 1)))
      cond(
        (stringp(chunk) && strlen(chunk) > 0 chunks = cons(chunk chunks))
        (null(chunk) done = t)
        (t when(!isCallable('ipcIsAliveProcess) || !car(errset(ipcIsAliveProcess(cid))) done = t))
      )
      tries = tries + 1
    )
    errset(ipcKillProcess(cid))
    out = buildString(reverse(chunks) "")
    when(stringp(out) && strlen(out) > 0
      line = car(parseString(out "\r\n"))
      when(stringp(line) && strlen(line) > 0
        return(line)
      )
    )
    return(nil)
  )
)

procedure(cnV2ResolveSymlinkPath(path)
  prog((cached slashPos dirPart basePart dirReal resolved)
    unless(stringp(path) && strlen(path) > 0
      return(path)
    )
    cached = cnV2RealpathCache[path]
    when(stringp(cached)
      return(cached)
    )
    unless(isFile(path) || isDir(path) || (isCallable('isLink) && car(errset(isLink(path))))
      return(path)
    )
    ; If file itself is a symlink, resolve directly; otherwise cache parent dir realpath once!
    if(isCallable('isLink) && car(errset(isLink(path))) then
      resolved = cnV2RunReadlink(path)
    else
      slashPos = rindex(path "/")
      if(slashPos && strlen(path) > strlen(slashPos) then
        dirPart = substring(path 1 strlen(path) - strlen(slashPos))
        basePart = substring(slashPos 2 strlen(slashPos) - 1)
        dirReal = cnV2RealpathCache[dirPart]
        unless(stringp(dirReal)
          dirReal = or(cnV2RunReadlink(dirPart) dirPart)
          cnV2RealpathCache[dirPart] = dirReal
        )
        resolved = strcat(dirReal "/" basePart)
      else
        resolved = or(cnV2RunReadlink(path) path)
      )
    )
    unless(stringp(resolved) && strlen(resolved) > 0
      resolved = path
    )
    cnV2RealpathCache[path] = resolved
    return(resolved)
  )
)

procedure(cnV2CanonicalFontPath(path)
  let((p)
    if(stringp(path) && strlen(path) > 0 then
      p = if(isCallable('simplifyFilename) then car(errset(simplifyFilename(path))) else path)
      unless(stringp(p) && strlen(p) > 0 p = path)
      cnV2ResolveSymlinkPath(p)
    else
      ""
    )
  )
)

; Find an already-registered fontKey matching canonical (ttfPath, ttcIndex), or nil.
procedure(cnV2FindRegisteredFontByPath(ttfPath @optional (ttcIndex 0))
  prog((targetCanon idx k cfg cfgIdx)
    unless(stringp(ttfPath) && strlen(ttfPath) > 0
      return(nil)
    )
    targetCanon = cnV2CanonicalFontPath(ttfPath)
    idx = if(fixp(ttcIndex) && ttcIndex >= 0 then ttcIndex else 0)
    foreach(k cnV2FontOrder
      cfg = cnV2Fonts[k]
      when(dtpr(cfg) && stringp(cfg->ttfPath)
        cfgIdx = if(fixp(cfg->ttcIndex) && cfg->ttcIndex >= 0 then cfg->ttcIndex else 0)
        when(cfgIdx == idx && cnV2CanonicalFontPath(cfg->ttfPath) == targetCanon
          return(k)
        )
      )
    )
    return(nil)
  )
)

; Canonical built-in font keys prioritized during registry deduplication.
procedure(cnV2BuiltinFontKeys()
  list("sarasa-regular" "sarasa-bold" "sarasa-semibold" "noto-sc" "noto-serif-sc" "chill-bitmap")
)

; Purge stale duplicate font keys sharing the same canonical (path, ttcIndex),
; preferring built-in keys -> currently OA-slot-mapped keys -> first registered key,
; and transparently remapping cnV2DefaultFont and Native OA slot tables!
procedure(cnV2DeduplicateFontRegistry()
  prog((builtins allKeys k cfg groups sig canon idx gKeys winner bestRank rank
        dupKey dupCfg winCfg kStroke kSolid newOrder removedCnt)
    builtins = cnV2BuiltinFontKeys()
    allKeys = nil
    foreach(k cnV2FontOrder
      when(stringp(k) && cnV2Fonts[k] && !member(k allKeys)
        allKeys = cons(k allKeys)
      )
    )
    foreach(k cnV2Fonts->?
      when(stringp(k) && cnV2Fonts[k] && !member(k allKeys)
        allKeys = cons(k allKeys)
      )
    )
    allKeys = reverse(allKeys)

    groups = makeTable('cnV2DedupGroups nil)
    foreach(k allKeys
      cfg = cnV2Fonts[k]
      when(dtpr(cfg) && stringp(cfg->ttfPath) && strlen(cfg->ttfPath) > 0
        canon = cnV2CanonicalFontPath(cfg->ttfPath)
        idx = if(fixp(cfg->ttcIndex) && cfg->ttcIndex >= 0 then cfg->ttcIndex else 0)
        sig = sprintf(nil "%s|%d" canon idx)
        groups[sig] = append(groups[sig] list(k))
      )
    )

    removedCnt = 0
    foreach(sig groups->?
      gKeys = groups[sig]
      when(dtpr(gKeys) && length(gKeys) > 1
        winner = nil
        bestRank = 999999
        foreach(k gKeys
          cond(
            (member(k builtins)
              ; Lower index in builtins = higher priority (0..5)
              rank = length(builtins) - length(member(k builtins))
            )
            (boundp('cnV2NativeSlotMap) && tablep(cnV2NativeSlotMap) && stringp(cnV2NativeSlotMap[k])
              rank = 100
            )
            (t
              rank = 200
            )
          )
          when(rank < bestRank
            bestRank = rank
            winner = k
          )
        )
        unless(stringp(winner)
          winner = car(gKeys)
        )
        winCfg = cnV2Fonts[winner]

        foreach(dupKey gKeys
          when(dupKey != winner
            dupCfg = cnV2Fonts[dupKey]
            when(dtpr(dupCfg) && dtpr(winCfg) && stringp(dupCfg->psName) && null(winCfg->psName)
              putprop(winCfg dupCfg->psName 'psName)
            )
            remove(dupKey cnV2Fonts)
            kStroke = cnV2CacheKey(dupKey "stroke")
            kSolid = cnV2CacheKey(dupKey "solid")
            remove(kStroke cnV2GlyphCache)
            remove(kSolid cnV2GlyphCache)
            remove(kStroke cnV2MetaCache)
            remove(kSolid cnV2MetaCache)
            remove(kStroke cnV2CacheLoaded)
            remove(kSolid cnV2CacheLoaded)
            when(boundp('cnV2DefaultFont) && cnV2DefaultFont == dupKey
              cnV2DefaultFont = winner
            )
            when(isCallable('cnV2NativeRemapFontKey)
              errset(cnV2NativeRemapFontKey(dupKey winner))
            )
            removedCnt = removedCnt + 1
          )
        )
      )
    )

    ; Rebuild cnV2FontOrder cleanly with only surviving unique keys
    newOrder = nil
    foreach(k allKeys
      when(cnV2Fonts[k] && !member(k newOrder)
        newOrder = cons(k newOrder)
      )
    )
    cnV2FontOrder = reverse(newOrder)
    return(removedCnt)
  )
)

; Register an external font (deduplicating by canonical path + ttcIndex).
; Returns the canonical fontKey string (existing key if deduplicated, or fontKey if new).
procedure(cnV2RegisterFont(fontKey ttfPath @key (ttcIndex 0) (strokeCache nil) (solidCache nil) (psName nil) (preferNewKey nil))
  prog((idx canonPath existingKey existingCfg builtins sCache fCache psStr entry kStroke kSolid)
    unless(stringp(fontKey) && strlen(fontKey) > 0
      warn("cnV2RegisterFont: fontKey must be a non-empty string: %L\n" fontKey)
      return(nil)
    )
    unless(stringp(ttfPath) && strlen(ttfPath) > 0
      warn("cnV2RegisterFont: ttfPath must be a non-empty string: %L\n" ttfPath)
      return(nil)
    )
    idx = if(fixp(ttcIndex) && ttcIndex >= 0 then ttcIndex else 0)
    canonPath = cnV2CanonicalFontPath(ttfPath)
    psStr = if(stringp(psName) && strlen(psName) > 0 then psName else nil)

    ; Deduplicate by canonical path + ttcIndex so picking an already-registered file
    ; returns the existing fontKey (e.g. "chill-bitmap") instead of creating duplicates!
    ; If preferNewKey=t (built-in discovery upgrading an older non-builtin duplicate key),
    ; allow registering the canonical built-in key so cnV2DeduplicateFontRegistry() cleanly
    ; remaps & purges the stale duplicate.
    existingKey = cnV2FindRegisteredFontByPath(canonPath idx)
    builtins = cnV2BuiltinFontKeys()
    when(stringp(existingKey) && (!preferNewKey || existingKey == fontKey || member(existingKey builtins))
      existingCfg = cnV2Fonts[existingKey]
      when(dtpr(existingCfg) && stringp(psStr) && null(existingCfg->psName)
        putprop(existingCfg psStr 'psName)
      )
      return(existingKey)
    )

    sCache = if(stringp(strokeCache) && strlen(strokeCache) > 0 then
               strokeCache
             else
               sprintf(nil "%s/%s_stroke.vdat" cnV2GetCacheDir() fontKey)
             )
    fCache = if(stringp(solidCache) && strlen(solidCache) > 0 then
               solidCache
             else
               sprintf(nil "%s/%s_solid.vdat" cnV2GetCacheDir() fontKey)
             )

    entry = list(nil
      'fontKey fontKey
      'ttfPath canonPath
      'ttcIndex idx
      'strokeCache sCache
      'solidCache fCache
      'psName psStr
    )
    cnV2Fonts[fontKey] = entry
    unless(member(fontKey cnV2FontOrder)
      cnV2FontOrder = append(cnV2FontOrder list(fontKey))
    )

    ; Reset in-memory cache for this fontKey so re-registration takes immediate effect.
    kStroke = cnV2CacheKey(fontKey "stroke")
    kSolid = cnV2CacheKey(fontKey "solid")
    remove(kStroke cnV2GlyphCache)
    remove(kSolid cnV2GlyphCache)
    remove(kStroke cnV2MetaCache)
    remove(kSolid cnV2MetaCache)
    remove(kStroke cnV2CacheLoaded)
    remove(kSolid cnV2CacheLoaded)

    when(isCallable('cnV2NativeOnFontRegistered)
      errset(cnV2NativeOnFontRegistered(fontKey))
    )

    return(fontKey)
  )
)

procedure(cnV2SetFontPsName(fontKey psName)
  let((cfg)
    cfg = when(stringp(fontKey) cnV2Fonts[fontKey])
    when(dtpr(cfg) && stringp(psName) && strlen(psName) > 0
      putprop(cfg psName 'psName)
      psName
    )
  )
)

procedure(cnV2FontSearchDirs()
  let((homeDir dirs)
    homeDir = car(errset(getShellEnvVar("HOME")))
    dirs = nil
    when(stringp(homeDir) && strlen(homeDir) > 0
      dirs = append(dirs list(
        strcat(homeDir "/.local/share/fonts")
        strcat(homeDir "/.fonts")
      ))
    )
    append(dirs list(
      "/usr/local/share/fonts"
      "/usr/share/fonts"
      "/usr/share/fonts/sarasa-gothic"
      "/usr/share/fonts/google-noto-cjk"
      "/usr/share/fonts/noto-cjk"
      "/usr/share/fonts/opentype/noto"
      "/usr/share/fonts/truetype/noto"
      "/usr/share/fonts/wqy-microhei"
      "/usr/share/fonts/wqy-zenhei"
      "/usr/share/fonts/truetype/wqy"
      "/usr/share/fonts/truetype/droid"
    ))
  )
)

procedure(cnV2FindFontFile(filenames)
  prog((dirs dir fn p)
    dirs = cnV2FontSearchDirs()
    foreach(fn filenames
      foreach(dir dirs
        p = strcat(dir "/" fn)
        when(isFile(p)
          return(p)
        )
      )
    )
    return(nil)
  )
)

; Optional fc-match discovery fallback when standard directories have no known CJK font.
procedure(cnV2FcMatchPath(pattern)
  prog((cmd cid chunks chunk done tries out line)
    unless(isCallable('ipcBeginProcess) && isCallable('ipcWaitForProcess) &&
           isCallable('ipcReadProcess) && isCallable('ipcKillProcess)
      return(nil)
    )
    cmd = sprintf(nil "fc-match -f '%%{file}\n' '%s' 2>/dev/null" pattern)
    cid = car(errset(ipcBeginProcess(cmd)))
    unless(cid return(nil))
    errset(ipcWaitForProcess(cid))
    chunks = nil
    done = nil
    tries = 0
    while(!done && tries < 5
      chunk = car(errset(ipcReadProcess(cid 1)))
      cond(
        (stringp(chunk) && strlen(chunk) > 0 chunks = cons(chunk chunks))
        (null(chunk) done = t)
        (t when(!isCallable('ipcIsAliveProcess) || !car(errset(ipcIsAliveProcess(cid))) done = t))
      )
      tries = tries + 1
    )
    errset(ipcKillProcess(cid))
    out = buildString(reverse(chunks) "")
    when(stringp(out) && strlen(out) > 0
      line = car(parseString(out "\r\n"))
      when(stringp(line) && strlen(line) > 0 && isFile(line)
        return(line)
      )
    )
    return(nil)
  )
)

; Discover best available CJK font on any user's Linux machine (zero personal paths).
; Returns list(ttfPath ttcIndex) or nil.
procedure(cnV2DiscoverFallbackCjkFont()
  prog((p)
    p = cnV2FindFontFile(list("SarasaUiSC-Regular.ttf" "SarasaGothicSC-Regular.ttf" "sarasa-ui-sc-regular.ttf"))
    when(p return(list(p 0)))
    p = cnV2FindFontFile(list("NotoSansCJK-Regular.ttc" "NotoSansCJKsc-Regular.otf" "NotoSansSC-Regular.otf"))
    when(p
      return(list(p if(index(lowerCase(p) ".ttc") then 2 else 0)))
    )
    p = cnV2FindFontFile(list("wqy-microhei.ttc" "wqy-zenhei.ttc" "DroidSansFallbackFull.ttf" "DroidSansFallback.ttf"))
    when(p return(list(p 0)))
    p = cnV2FcMatchPath(":lang=zh-cn")
    when(p
      return(list(p if(index(lowerCase(p) ".ttc") && index(lowerCase(p) "notosanscjk") then 2 else 0)))
    )
    return(nil)
  )
)

procedure(cnV2InitDefaultFonts()
  let((cacheDir regTtf regIdx boldTtf boldIdx semiTtf notoTtf serifTtf chillTtf fallbackInfo
       regStroke regSolid boldStroke boldSolid)
    cacheDir = cnV2GetCacheDir()
    regStroke = strcat(cacheDir "/sarasa-regular_stroke.vdat")
    regSolid = strcat(cacheDir "/sarasa-regular_solid.vdat")
    boldStroke = strcat(cacheDir "/sarasa-bold_stroke.vdat")
    boldSolid = strcat(cacheDir "/sarasa-bold_solid.vdat")

    regTtf = cnV2FindFontFile(list("SarasaUiSC-Regular.ttf" "SarasaGothicSC-Regular.ttf" "sarasa-ui-sc-regular.ttf"))
    regIdx = 0
    unless(regTtf
      fallbackInfo = cnV2DiscoverFallbackCjkFont()
      when(dtpr(fallbackInfo)
        regTtf = car(fallbackInfo)
        regIdx = cadr(fallbackInfo)
      )
    )
    unless(stringp(regTtf) && strlen(regTtf) > 0
      regTtf = "SarasaUiSC-Regular.ttf"
    )

    unless(cnV2Fonts["sarasa-regular"]
      cnV2RegisterFont("sarasa-regular" regTtf
        ?ttcIndex regIdx
        ?strokeCache regStroke
        ?solidCache regSolid
        ?preferNewKey t
      )
    )

    boldTtf = cnV2FindFontFile(list("SarasaUiSC-Bold.ttf" "SarasaGothicSC-Bold.ttf" "sarasa-ui-sc-bold.ttf"))
    boldIdx = 0
    unless(boldTtf
      boldTtf = cnV2FindFontFile(list("NotoSansCJK-Bold.ttc" "NotoSansCJKsc-Bold.otf"))
      when(boldTtf && index(lowerCase(boldTtf) ".ttc")
        boldIdx = 2
      )
    )
    when((boldTtf && isFile(boldTtf)) || isFile(boldStroke) || isFile(boldSolid)
      unless(cnV2Fonts["sarasa-bold"]
        cnV2RegisterFont("sarasa-bold" (if boldTtf then boldTtf else "SarasaUiSC-Bold.ttf")
          ?ttcIndex boldIdx
          ?strokeCache boldStroke
          ?solidCache boldSolid
          ?preferNewKey t
        )
      )
    )

    ; Sarasa SemiBold (distinct medium-heavy weight when installed)
    semiTtf = cnV2FindFontFile(list("SarasaUiSC-SemiBold.ttf" "SarasaGothicSC-SemiBold.ttf" "sarasa-ui-sc-semibold.ttf"))
    when(semiTtf && isFile(semiTtf) && semiTtf != regTtf && semiTtf != boldTtf && null(cnV2Fonts["sarasa-semibold"])
      cnV2RegisterFont("sarasa-semibold" semiTtf ?ttcIndex 0 ?preferNewKey t)
    )

    ; System Noto Sans CJK SC (backward-compatible key "noto-sc")
    notoTtf = cnV2FindFontFile(list("NotoSansCJK-Regular.ttc" "NotoSansCJKsc-Regular.otf" "NotoSansSC-Regular.otf"))
    unless(notoTtf
      let((cand)
        cand = cnV2FcMatchPath("Noto Sans CJK SC:style=Regular")
        when(stringp(cand) && isFile(cand) && index(lowerCase(cand) "notosans")
          notoTtf = cand
        )
      )
    )
    when(notoTtf && isFile(notoTtf) && notoTtf != regTtf && null(cnV2Fonts["noto-sc"])
      cnV2RegisterFont("noto-sc" notoTtf
        ?ttcIndex (if index(lowerCase(notoTtf) ".ttc") then 2 else 0)
        ?preferNewKey t
      )
    )

    ; System Noto Serif CJK SC (distinct Songti/Serif style!)
    serifTtf = cnV2FindFontFile(list("NotoSerifCJK-Regular.ttc" "NotoSerifCJKsc-Regular.otf" "NotoSerifSC-Regular.otf"))
    unless(serifTtf
      let((cand)
        cand = cnV2FcMatchPath("Noto Serif CJK SC:style=Regular")
        when(stringp(cand) && isFile(cand) && index(lowerCase(cand) "notoserif")
          serifTtf = cand
        )
      )
    )
    when(serifTtf && isFile(serifTtf) && null(cnV2Fonts["noto-serif-sc"])
      cnV2RegisterFont("noto-serif-sc" serifTtf
        ?ttcIndex (if index(lowerCase(serifTtf) ".ttc") then 2 else 0)
        ?preferNewKey t
      )
    )

    ; Optional ChillBitmap pixel CJK font when installed
    chillTtf = cnV2FindFontFile(list("ChillBitmap_16px.ttf" "ChillBitmap_7px.ttf"))
    when(chillTtf && isFile(chillTtf) && null(cnV2Fonts["chill-bitmap"])
      cnV2RegisterFont("chill-bitmap" chillTtf ?ttcIndex 0 ?preferNewKey t)
    )

    ; Purge any stale pre-existing duplicate font keys left over from earlier hot-reloads
    cnV2DeduplicateFontRegistry()
    cnV2ListFonts()
  )
)

procedure(cnV2DiscoverFonts()
  cnV2InitDefaultFonts()
)

procedure(cnV2ListFonts()
  let((out k)
    out = nil
    foreach(k cnV2FontOrder
      when(cnV2Fonts[k]
        out = cons(k out)
      )
    )
    reverse(out)
  )
)

procedure(cnV2ListFontKeys()
  cnV2ListFonts()
)

procedure(cnV2CountLoadedGlyphs(fontKey style)
  let((gtab cnt k)
    gtab = cnV2GlyphCache[cnV2CacheKey(fontKey style)]
    cnt = 0
    when(tablep(gtab)
      foreach(k gtab->?
        when(dtpr(gtab[k])
          cnt = cnt + 1
        )
      )
    )
    cnt
  )
)

procedure(cnV2GetFontInfo(fontKey)
  let((cfg sPath fPath)
    cfg = when(stringp(fontKey) cnV2Fonts[fontKey])
    when(cfg
      sPath = cfg->strokeCache
      fPath = cfg->solidCache
      list(nil
        'fontKey cfg->fontKey
        'ttfPath cfg->ttfPath
        'ttfExists (if stringp(cfg->ttfPath) && isFile(cfg->ttfPath) then t else nil)
        'ttcIndex cfg->ttcIndex
        'psName cfg->psName
        'strokeCache sPath
        'solidCache fPath
        'strokeCacheExists (if stringp(sPath) && isFile(sPath) then t else nil)
        'solidCacheExists (if stringp(fPath) && isFile(fPath) then t else nil)
        'strokeLoadedCount cnV2CountLoadedGlyphs(fontKey "stroke")
        'solidLoadedCount cnV2CountLoadedGlyphs(fontKey "solid")
      )
    )
  )
)

procedure(cnV2ClearFontCache()
  cnV2GlyphCache = makeTable('cnV2GlyphCache nil)
  cnV2MetaCache = makeTable('cnV2MetaCache nil)
  cnV2CacheLoaded = makeTable('cnV2CacheLoaded nil)
  cnV2PythonDetected = 'cnV2Unset
  t
)

;; ----------------------------------------------------------------------------
;; 4. Lazy .vdat Disk Cache Loading
;; ----------------------------------------------------------------------------

procedure(cnV2EnsureFontCache(fontKey style)
  prog((normStyle cfg ckey gtab cachePath port form expr ok
        metaEntry glyphsEntry g)
    normStyle = cnV2NormalizeStyle(style)
    cfg = when(stringp(fontKey) cnV2Fonts[fontKey])
    unless(cfg
      return(nil)
    )
    ckey = cnV2CacheKey(fontKey normStyle)
    when(cnV2CacheLoaded[ckey] && tablep(cnV2GlyphCache[ckey])
      return(t)
    )

    gtab = makeTable('cnV2GlyphTable nil)
    cnV2GlyphCache[ckey] = gtab
    cnV2MetaCache[ckey] = cnV2DefaultMeta()
    cnV2CacheLoaded[ckey] = t

    cachePath = if(normStyle == "solid" then cfg->solidCache else cfg->strokeCache)
    when(stringp(cachePath) && isFile(cachePath) && isReadable(cachePath)
      port = infile(cachePath)
      when(port
        expr = nil
        ok = errset(
          progn(
            while((form = lineread(port)) && form == t
              nil
            )
            when(dtpr(form)
              expr = car(form)
            )
          )
          t
        )
        close(port)

        if(ok && dtpr(expr) then
          metaEntry = assoc('meta expr)
          glyphsEntry = assoc('glyphs expr)
          when(dtpr(metaEntry)
            cnV2MetaCache[ckey] = cnV2ParseMetaAlist(cdr(metaEntry))
          )
          when(dtpr(glyphsEntry)
            foreach(g cdr(glyphsEntry)
              when(dtpr(g) && fixp(car(g)) && dtpr(cdr(g)) && numberp(cadr(g))
                ; Store (adv geom) keyed by integer Unicode codepoint
                gtab[car(g)] = cdr(g)
              )
            )
          )
          return(t)
        else
          warn("cnV2EnsureFontCache: failed to parse %s\n" cachePath)
        )
      )
    )

    ; Even without a prebuilt .vdat file, return t if the source TTF exists (IPC-capable).
    return(if(stringp(cfg->ttfPath) && isFile(cfg->ttfPath) then t else nil))
  )
)

procedure(cnV2GetFontMeta(fontKey style)
  let((normStyle ckey meta)
    normStyle = cnV2NormalizeStyle(style)
    when(stringp(fontKey)
      cnV2EnsureFontCache(fontKey normStyle)
      ckey = cnV2CacheKey(fontKey normStyle)
      meta = cnV2MetaCache[ckey]
    )
    if(meta then meta else cnV2DefaultMeta())
  )
)

;; ----------------------------------------------------------------------------
;; 5. Python Auto-Detection & Batched IPC Vectorizer Fallback
;; ----------------------------------------------------------------------------

procedure(cnV2FileExecutableP(path)
  when(stringp(path) && strlen(path) > 0 && isFile(path)
    if(isCallable('isExecutable) then
      isExecutable(path)
    else
      isReadable(path)
    )
  )
)

procedure(cnV2FindPython()
  prog((cdsHome candidates cand pathEnv dir p)
    when(boundp('cnV2PythonExe) && stringp(cnV2PythonExe) && strlen(cnV2PythonExe) > 0
      return(cnV2PythonExe)
    )
    when(cnV2PythonDetected != 'cnV2Unset
      return(cnV2PythonDetected)
    )

    candidates = nil
    cdsHome = getShellEnvVar("CDSHOME")
    when(stringp(cdsHome) && strlen(cdsHome) > 0
      candidates = cons(strcat(cdsHome "/tools/python/bin/python3") candidates)
    )
    candidates = cons("/opt/eda/cadence/IC251/tools/python/bin/python3" candidates)
    candidates = cons("/opt/eda/cadence/IC261/tools/python/bin/python3" candidates)
    candidates = reverse(candidates)

    foreach(cand candidates
      when(cnV2FileExecutableP(cand)
        cnV2PythonDetected = cand
        return(cand)
      )
    )

    pathEnv = getShellEnvVar("PATH")
    when(stringp(pathEnv) && strlen(pathEnv) > 0
      foreach(dir parseString(pathEnv ":")
        when(strlen(dir) > 0
          p = strcat(dir "/python3")
          when(cnV2FileExecutableP(p)
            cnV2PythonDetected = p
            return(p)
          )
        )
      )
    )

    cnV2PythonDetected = nil
    return(nil)
  )
)

procedure(cnV2IpcScriptPath()
  let((p)
    p = strcat(cnV2GetToolsDir() "/ttf_vectorize.py")
    when(!isFile(p) && isCallable('cnV2EnsureBundledTools)
      car(errset(cnV2EnsureBundledTools()))
      p = strcat(cnV2GetToolsDir() "/ttf_vectorize.py")
    )
    p
  )
)

procedure(cnV2IpcAvailable()
  if(isCallable('ipcBeginProcess) &&
     isCallable('ipcWaitForProcess) &&
     isCallable('ipcReadProcess) &&
     isCallable('ipcKillProcess) &&
     cnV2FindPython() &&
     isFile(cnV2IpcScriptPath()) then
    t
  else
    nil
  )
)

; Safely parse stdout from ttf_vectorize.py --ipc-render.
; Expected S-exp: ((meta ...) (glyphs (cp adv geom) ...))
; Returns list(ok metaAlist glyphList).
procedure(cnV2ParseIpcOutput(output)
  prog((res payload metaEntry glyphsEntry)
    unless(stringp(output) && strlen(output) > 0
      return(list(nil nil nil))
    )
    res = car(errset(linereadstring(output)))
    unless(dtpr(res)
      return(list(nil nil nil))
    )
    payload = car(res)
    when(null(payload)
      return(list(t nil nil))
    )
    unless(dtpr(payload)
      return(list(nil nil nil))
    )
    metaEntry = assoc('meta payload)
    glyphsEntry = assoc('glyphs payload)
    when(dtpr(metaEntry) || dtpr(glyphsEntry)
      return(list(t
        when(dtpr(metaEntry) cdr(metaEntry))
        when(dtpr(glyphsEntry) cdr(glyphsEntry))
      ))
    )
    return(list(nil nil nil))
  )
)

; Execute one IPC subprocess strictly following #5 IPC rule:
;   ipcWaitForProcess -> loop ipcReadProcess -> ipcKillProcess
;   (NEVER call ipcWait before reading stdout!).
procedure(cnV2RunIpcBatch(pyExe script ttfPath ttcIndex style batchCps)
  prog((cpStrs cpCsv cmd cid chunks done tries emptyStreak chunk output)
    cpStrs = mapcar(lambda((c) sprintf(nil "%d" c)) batchCps)
    cpCsv = buildString(cpStrs ",")
    cmd = sprintf(nil "\"%s\" \"%s\" --ipc-render --font \"%s\" --ttc-index %d --style %s --cps %s"
      pyExe script ttfPath ttcIndex style cpCsv)

    cid = car(errset(ipcBeginProcess(cmd)))
    unless(cid
      return(nil)
    )

    errset(ipcWaitForProcess(cid))
    chunks = nil
    done = nil
    tries = 0
    emptyStreak = 0

    while(!done && tries < 45
      chunk = car(errset(ipcReadProcess(cid 1)))
      cond(
        (stringp(chunk) && strlen(chunk) > 0
          chunks = cons(chunk chunks)
          emptyStreak = 0
        )
        (null(chunk)
          done = t
        )
        (t
          emptyStreak = emptyStreak + 1
          if(isCallable('ipcIsAliveProcess) then
            unless(car(errset(ipcIsAliveProcess(cid)))
              chunk = car(errset(ipcReadProcess(cid 0)))
              when(stringp(chunk) && strlen(chunk) > 0
                chunks = cons(chunk chunks)
              )
              done = t
            )
          else
            when((chunks && emptyStreak >= 2) || emptyStreak >= 5
              done = t
            )
          )
        )
      )
      tries = tries + 1
    )

    errset(ipcKillProcess(cid))
    output = buildString(reverse(chunks) "")
    return(output)
  )
)

; Batch-fetch any missing codepoints for (fontKey, style) into O(1) cache.
; Returns the glyph hash table (makeTable) for (fontKey, style), or nil.
procedure(cnV2FetchGlyphs(fontKey style codepoints @optional (allowIpc t))
  prog((normStyle cfg ckey gtab seen uniq cp pyExe script
        rest batch count maxBatch output parsed ok metaAlist entries g)
    normStyle = cnV2NormalizeStyle(style)
    cfg = when(stringp(fontKey) cnV2Fonts[fontKey])
    unless(cfg
      return(nil)
    )
    cnV2EnsureFontCache(fontKey normStyle)
    ckey = cnV2CacheKey(fontKey normStyle)
    gtab = cnV2GlyphCache[ckey]
    unless(tablep(gtab)
      return(nil)
    )
    unless(allowIpc && dtpr(codepoints)
      return(gtab)
    )

    ; Deduplicate and skip control/space or already-cached/'missing codepoints.
    seen = makeTable('cnV2Seen nil)
    uniq = nil
    foreach(cp codepoints
      when(fixp(cp) && cp > 0 &&
           cp != 9 && cp != 10 && cp != 13 && cp != 32 &&
           null(seen[cp]) && null(gtab[cp])
        seen[cp] = t
        uniq = cons(cp uniq)
      )
    )
    uniq = reverse(uniq)
    unless(uniq
      return(gtab)
    )
    unless(cnV2IpcAvailable() && stringp(cfg->ttfPath) && isFile(cfg->ttfPath)
      return(gtab)
    )

    pyExe = cnV2FindPython()
    script = cnV2IpcScriptPath()
    maxBatch = 150
    rest = uniq

    while(rest
      batch = nil
      count = 0
      while(rest && count < maxBatch
        batch = cons(car(rest) batch)
        rest = cdr(rest)
        count = count + 1
      )
      batch = reverse(batch)

      output = cnV2RunIpcBatch(pyExe script cfg->ttfPath cfg->ttcIndex normStyle batch)
      parsed = cnV2ParseIpcOutput(output)
      ok = car(parsed)
      metaAlist = cadr(parsed)
      entries = caddr(parsed)

      when(ok
        when(dtpr(metaAlist)
          cnV2MetaCache[ckey] = cnV2ParseMetaAlist(metaAlist)
        )
        foreach(g entries
          when(dtpr(g) && fixp(car(g)) && dtpr(cdr(g)) && numberp(cadr(g))
            gtab[car(g)] = cdr(g)
          )
        )
        foreach(cp batch
          when(null(gtab[cp])
            gtab[cp] = 'missing
          )
        )
      )
    )

    return(gtab)
  )
)

;; ----------------------------------------------------------------------------
;; 6. Glyph Lookup with Em-Space Tofu Fallback & Font Status
;; ----------------------------------------------------------------------------

procedure(cnV2TofuGlyph(fontKey style)
  let((normStyle meta upm asc desc m x0 x1 y0 y1 th)
    normStyle = cnV2NormalizeStyle(style)
    meta = cnV2GetFontMeta(fontKey normStyle)
    upm = meta->upm
    asc = meta->ascent
    desc = meta->descent
    m = max(40 round(upm * 0.08))
    x0 = m
    x1 = upm - m
    y0 = desc + m
    y1 = asc - m
    if(normStyle == "solid" then
      th = max(40 round(upm * 0.08))
      list(upm list(
        list(x0 y0 x1 y0 + th)             ; bottom bar
        list(x0 y1 - th x1 y1)             ; top bar
        list(x0 y0 + th x0 + th y1 - th)   ; left bar
        list(x1 - th y0 + th x1 y1 - th)   ; right bar
      ))
    else
      list(upm list(
        list(list(x0 y0) list(x1 y0) list(x1 y1) list(x0 y1) list(x0 y0))
      ))
    )
  )
)

; Return (adv geom) for codepoint cp in (fontKey, style); falls back cleanly to tofu.
procedure(cnV2GetGlyph(fontKey style cp)
  let((normStyle ckey gtab g adv geom meta)
    normStyle = cnV2NormalizeStyle(style)
    ckey = cnV2CacheKey(fontKey normStyle)
    gtab = cnV2GlyphCache[ckey]
    g = when(tablep(gtab) gtab[cp])
    if(dtpr(g) then
      adv = car(g)
      geom = cadr(g)
      unless(numberp(adv) && adv > 0
        meta = cnV2GetFontMeta(fontKey normStyle)
        adv = meta->upm
      )
      list(adv geom)
    else
      cnV2TofuGlyph(fontKey normStyle)
    )
  )
)

procedure(cnV2FontStatus()
  let((fonts loaded counts fk st ckey cnt)
    fonts = cnV2ListFonts()
    loaded = nil
    counts = nil
    foreach(fk fonts
      foreach(st list("stroke" "solid")
        ckey = cnV2CacheKey(fk st)
        when(tablep(cnV2GlyphCache[ckey])
          cnt = cnV2CountLoadedGlyphs(fk st)
          when(cnt > 0 || cnV2CacheLoaded[ckey]
            loaded = cons(ckey loaded)
            counts = cons(list(ckey cnt) counts)
          )
        )
      )
    )
    list(nil
      'registeredFonts fonts
      'loadedCaches reverse(loaded)
      'glyphCounts reverse(counts)
      'ipcAvailable cnV2IpcAvailable()
      'pythonExe cnV2FindPython()
    )
  )
)
