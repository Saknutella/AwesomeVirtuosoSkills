;;; ============================================================================
;;; cnv2_core.il - Core utilities, lossless UTF-8 / \uXXXX codec, OA fallback
;;;                label CRUD, hit-testing, and status reporting for cnfont_v2.
;;;                100% Pre-IC25.1 compatible (IC6.1 / IC23.1+); ZERO IC25.1 APIs.
;;; ============================================================================

unless(boundp('cnV2RootDir) && stringp(cnV2RootDir)
  cnV2RootDir = "."
)

unless(boundp('cnV2FallbackLpp) && listp(cnV2FallbackLpp)
  cnV2FallbackLpp = list("text" "drawing1")
)

unless(boundp('cnV2FallbackLppAlt) && listp(cnV2FallbackLppAlt)
  cnV2FallbackLppAlt = list("annotate" "drawing6")
)

unless(boundp('cnV2BoxLpp) && listp(cnV2BoxLpp)
  cnV2BoxLpp = list("annotate" "drawing8")
)

unless(boundp('cnV2BoxLppAlt) && listp(cnV2BoxLppAlt)
  cnV2BoxLppAlt = list("text" "drawing")
)

unless(boundp('cnV2FigGroupSeq) && fixp(cnV2FigGroupSeq)
  cnV2FigGroupSeq = 0
)

unless(boundp('cnV2DefaultFallback) && stringp(cnV2DefaultFallback)
  cnV2DefaultFallback = "[CNNote] Install cnfont_v2 SKILL to view"
)

unless(boundp('cnV2BBoxTable) && tablep(cnV2BBoxTable)
  cnV2BBoxTable = makeTable('cnV2BBoxTable nil)
)

unless(boundp('cnV2PreviewFallback)
  cnV2PreviewFallback = nil
)

unless(boundp('cnV2RenderEngine)
  cnV2RenderEngine = 'auto
)

unless(boundp('cnV2NativeFallbackWarned)
  cnV2NativeFallbackWarned = nil
)

;; ----------------------------------------------------------------------------
;; Pure-SKILL UTF-8 <-> Unicode Codepoint Codec
;; ----------------------------------------------------------------------------

procedure(cnV2Utf8ByteAt(s idx)
  let((c b)
    c = getchar(s idx)
    if(c then
      b = charToInt(c)
      when(b < 0
        b = b + 256
      )
      b
    else
      0
    )
  )
)

procedure(cnV2ByteToStr(b)
  let((ch)
    ch = car(errset(intToChar(b)))
    if(ch then symbolToString(ch) else "?")
  )
)

procedure(cnV2Utf8ToCodepoints(input)
  let((n i out b0 b1 b2 b3 cp)
    cond(
      (null(input) nil)
      (listp(input) input)
      (!stringp(input) nil)
      (t
        n = strlen(input)
        i = 1
        out = nil
        while(i <= n
          b0 = cnV2Utf8ByteAt(input i)
          cond(
            ;; 1-byte ASCII: 0x00..0x7F
            (b0 < 128
              cp = b0
              i = i + 1
            )
            ;; 2-byte UTF-8: 0xC2..0xDF
            (b0 >= 194 && b0 <= 223
              if(i + 1 <= n then
                b1 = cnV2Utf8ByteAt(input i + 1)
                if(b1 >= 128 && b1 <= 191 then
                  cp = (b0 - 192) * 64 + (b1 - 128)
                  i = i + 2
                else
                  cp = 65533
                  i = i + 1
                )
              else
                cp = 65533
                i = i + 1
              )
            )
            ;; 3-byte UTF-8: 0xE0..0xEF (all BMP CJK)
            (b0 >= 224 && b0 <= 239
              if(i + 2 <= n then
                b1 = cnV2Utf8ByteAt(input i + 1)
                b2 = cnV2Utf8ByteAt(input i + 2)
                if(b1 >= 128 && b1 <= 191 && b2 >= 128 && b2 <= 191 then
                  cp = (b0 - 224) * 4096 + (b1 - 128) * 64 + (b2 - 128)
                  if(cp >= 2048 && (cp < 55296 || cp > 57343) then
                    i = i + 3
                  else
                    cp = 65533
                    i = i + 1
                  )
                else
                  cp = 65533
                  i = i + 1
                )
              else
                cp = 65533
                i = i + 1
              )
            )
            ;; 4-byte UTF-8: 0xF0..0xF4
            (b0 >= 240 && b0 <= 244
              if(i + 3 <= n then
                b1 = cnV2Utf8ByteAt(input i + 1)
                b2 = cnV2Utf8ByteAt(input i + 2)
                b3 = cnV2Utf8ByteAt(input i + 3)
                if(b1 >= 128 && b1 <= 191 && b2 >= 128 && b2 <= 191 && b3 >= 128 && b3 <= 191 then
                  cp = (b0 - 240) * 262144 + (b1 - 128) * 4096 + (b2 - 128) * 64 + (b3 - 128)
                  if(cp >= 65536 && cp <= 1114111 then
                    i = i + 4
                  else
                    cp = 65533
                    i = i + 1
                  )
                else
                  cp = 65533
                  i = i + 1
                )
              else
                cp = 65533
                i = i + 1
              )
            )
            ;; Invalid byte
            (t
              cp = 65533
              i = i + 1
            )
          )
          out = cons(cp out)
        )
        reverse(out)
      )
    )
  )
)

procedure(cnV2CodepointsToUtf8(input)
  let((parts b0 b1 b2 b3)
    cond(
      (stringp(input) input)
      (!listp(input) "")
      (t
        parts = nil
        foreach(cp input
          when(fixp(cp)
            cond(
              (cp >= 0 && cp < 128
                parts = cons(cnV2ByteToStr(cp) parts)
              )
              (cp >= 128 && cp < 2048
                b0 = 192 + cp / 64
                b1 = 128 + mod(cp 64)
                parts = cons(strcat(cnV2ByteToStr(b0) cnV2ByteToStr(b1)) parts)
              )
              (cp >= 2048 && cp < 65536
                b0 = 224 + cp / 4096
                b1 = 128 + mod(cp / 64 64)
                b2 = 128 + mod(cp 64)
                parts = cons(strcat(cnV2ByteToStr(b0) cnV2ByteToStr(b1) cnV2ByteToStr(b2)) parts)
              )
              (cp >= 65536 && cp <= 1114111
                b0 = 240 + cp / 262144
                b1 = 128 + mod(cp / 4096 64)
                b2 = 128 + mod(cp / 64 64)
                b3 = 128 + mod(cp 64)
                parts = cons(strcat(cnV2ByteToStr(b0) cnV2ByteToStr(b1) cnV2ByteToStr(b2) cnV2ByteToStr(b3)) parts)
              )
              (t
                parts = cons("?" parts)
              )
            )
          )
        )
        buildString(reverse(parts) "")
      )
    )
  )
)

;; ----------------------------------------------------------------------------
;; Bijective ASCII-Safe \uXXXX / \UXXXXXXXX Escape Codec (Virtuoso LANG=C Safe)
;; ----------------------------------------------------------------------------

procedure(cnV2HexDigitVal(b)
  cond(
    (b >= 48 && b <= 57  b - 48)
    (b >= 65 && b <= 70  b - 55)
    (b >= 97 && b <= 102 b - 87)
    (t nil)
  )
)

procedure(cnV2ParseHexAt(s startIdx count)
  prog((n k val d)
    n = strlen(s)
    when(startIdx + count - 1 > n
      return(nil)
    )
    val = 0
    for(k 0 count - 1
      d = cnV2HexDigitVal(cnV2Utf8ByteAt(s startIdx + k))
      unless(d return(nil))
      val = val * 16 + d
    )
    return(val)
  )
)

procedure(cnV2CpsHaveHexCount(rem count)
  prog((k cur)
    cur = rem
    for(k 1 count
      unless(cur && cnV2HexDigitVal(car(cur))
        return(nil)
      )
      cur = cdr(cur)
    )
    return(t)
  )
)

procedure(cnV2Utf8ToAsciiEscapes(input)
  let((cps cur cp parts k j)
    cps = cnV2Utf8ToCodepoints(input)
    cur = cps
    parts = nil
    while(cur
      cp = car(cur)
      cond(
        (cp == 92
          k = 0
          while(cur && car(cur) == 92
            k = k + 1
            cur = cdr(cur)
          )
          when(cur && (
                 (car(cur) == 117 && cnV2CpsHaveHexCount(cdr(cur) 4)) ||
                 (car(cur) == 85 && cnV2CpsHaveHexCount(cdr(cur) 8))
               )
            k = k + 1
          )
          for(j 1 k
            parts = cons("\\" parts)
          )
        )
        ((cp >= 32 && cp <= 126) || cp == 10
          parts = cons(cnV2ByteToStr(cp) parts)
          cur = cdr(cur)
        )
        (cp >= 0 && cp <= 65535
          parts = cons(strcat("\\u" upperCase(sprintf(nil "%04x" cp))) parts)
          cur = cdr(cur)
        )
        (cp >= 65536 && cp <= 1114111
          parts = cons(strcat("\\U" upperCase(sprintf(nil "%08x" cp))) parts)
          cur = cdr(cur)
        )
        (t
          parts = cons("\\uFFFD" parts)
          cur = cdr(cur)
        )
      )
    )
    buildString(reverse(parts) "")
  )
)

procedure(cnV2AsciiEscapesToUtf8(input)
  let((n i parts b k j nxt cp cp2 m)
    cond(
      (null(input) "")
      (listp(input) cnV2CodepointsToUtf8(input))
      (!stringp(input) "")
      (t
        n = strlen(input)
        i = 1
        parts = nil
        while(i <= n
          b = cnV2Utf8ByteAt(input i)
          if(b == 92 then
            k = 0
            while(i + k <= n && cnV2Utf8ByteAt(input i + k) == 92
              k = k + 1
            )
            j = i + k
            nxt = if(j <= n then cnV2Utf8ByteAt(input j) else 0)
            cond(
              (nxt == 117 && (cp = cnV2ParseHexAt(input j + 1 4)) != nil
                if(k == 1 then
                  if(cp >= 55296 && cp <= 56319 && j + 10 <= n &&
                     cnV2Utf8ByteAt(input j + 5) == 92 &&
                     cnV2Utf8ByteAt(input j + 6) == 117 &&
                     (cp2 = cnV2ParseHexAt(input j + 7 4)) != nil &&
                     cp2 >= 56320 && cp2 <= 57343 then
                    cp = 65536 + (cp - 55296) * 1024 + (cp2 - 56320)
                    parts = cons(cnV2CodepointsToUtf8(list(cp)) parts)
                    i = j + 11
                  else
                    when(cp >= 55296 && cp <= 57343
                      cp = 65533
                    )
                    parts = cons(cnV2CodepointsToUtf8(list(cp)) parts)
                    i = j + 5
                  )
                else
                  for(m 1 k - 1
                    parts = cons("\\" parts)
                  )
                  parts = cons(substring(input j 5) parts)
                  i = j + 5
                )
              )
              (nxt == 85 && (cp = cnV2ParseHexAt(input j + 1 8)) != nil && cp <= 1114111
                if(k == 1 then
                  when(cp >= 55296 && cp <= 57343
                    cp = 65533
                  )
                  parts = cons(cnV2CodepointsToUtf8(list(cp)) parts)
                  i = j + 9
                else
                  for(m 1 k - 1
                    parts = cons("\\" parts)
                  )
                  parts = cons(substring(input j 9) parts)
                  i = j + 9
                )
              )
              (t
                for(m 1 k
                  parts = cons("\\" parts)
                )
                i = j
              )
            )
          else
            parts = cons(cnV2ByteToStr(b) parts)
            i = i + 1
          )
        )
        buildString(reverse(parts) "")
      )
    )
  )
)

;; ----------------------------------------------------------------------------
;; Virtuoso Version Info (informational only; v2 uses ZERO IC25.1 APIs)
;; ----------------------------------------------------------------------------

procedure(cnV2GetVersionString()
  let((v)
    v = car(errset(getVersion(t)))
    unless(stringp(v) && strlen(v) > 0
      v = car(errset(getVersion()))
    )
    if(stringp(v) then v else "unknown")
  )
)

;; ----------------------------------------------------------------------------
;; OA Fallback Label Schema, Properties & Safe Redraw Helpers
;; ----------------------------------------------------------------------------

procedure(cnV2GetPropVal(obj propName @optional (defaultVal nil))
  let((p)
    if(obj && isCallable('dbobjectp) && dbobjectp(obj) && stringp(propName) then
      p = car(errset(dbGetPropByName(obj propName)))
      if(p then p~>value else defaultVal)
    else
      defaultVal
    )
  )
)

procedure(cnV2ResolveFallbackLpp(cv)
  prog((tf lp)
    when(cv && isCallable('dbobjectp) && dbobjectp(cv) && isCallable('techGetTechFile) && isCallable('techGetLP)
      tf = car(errset(techGetTechFile(cv)))
      when(tf
        ;; Note: in cdsDefTechLib ("text" "drawing1") has valid=nil yet exists,
        ;; supports dbCreateLabel, schCheck (0 0), and lp~>visible=nil cleanly.
        lp = car(errset(techGetLP(tf cnV2FallbackLpp)))
        when(lp return(cnV2FallbackLpp))
        lp = car(errset(techGetLP(tf cnV2FallbackLppAlt)))
        when(lp return(cnV2FallbackLppAlt))
      )
    )
    return(list("text" "drawing"))
  )
)

procedure(cnV2ResolveBoxLpp(cv)
  prog((tf lp)
    when(cv && isCallable('dbobjectp) && dbobjectp(cv) && isCallable('techGetTechFile) && isCallable('techGetLP)
      tf = car(errset(techGetTechFile(cv)))
      when(tf
        lp = car(errset(techGetLP(tf cnV2BoxLpp)))
        when(lp return(cnV2BoxLpp))
        lp = car(errset(techGetLP(tf cnV2BoxLppAlt)))
        when(lp return(cnV2BoxLppAlt))
      )
    )
    return(list("text" "drawing"))
  )
)

procedure(cnV2UniqueFigGroupName(cv @optional (prefix "cnV2Note"))
  let((pfx nm tries found)
    pfx = if(stringp(prefix) && strlen(prefix) > 0 then prefix else "cnV2Note")
    tries = 0
    nm = nil
    found = t
    while(found && tries < 1000000
      cnV2FigGroupSeq = cnV2FigGroupSeq + 1
      nm = sprintf(nil "%s_%d" pfx cnV2FigGroupSeq)
      if(cv && isCallable('dbobjectp) && dbobjectp(cv) && isCallable('dbGetFigGroupByName) then
        found = car(errset(dbGetFigGroupByName(cv nm)))
      else
        found = nil
      )
      tries = tries + 1
    )
    nm
  )
)

;; True ONLY for the underlying OA fallback label (single source of truth).
;; Use cnV2IsV2Label in cv~>shapes loops so figGroup bboxRects are never double-counted.
procedure(cnV2IsV2Label(obj)
  and(
    obj
    isCallable('dbobjectp)
    dbobjectp(obj)
    car(errset(obj~>objType)) == "label"
    cnV2GetPropVal(obj "cnV2Magic") == "cnfont_v2"
    cnV2GetPropVal(obj "cnV2Role") != "hitbox"
  )
)

;; Property-based resolution: accepts ANY of (figGroup | bboxRect | fallbackLabel)
;; and returns the underlying fallbackLabel (works even after schHiCopy renames fg to "FG__1").
procedure(cnV2ResolveNoteLabel(obj)
  prog((otype fg f)
    unless(obj && isCallable('dbobjectp) && dbobjectp(obj)
      return(nil)
    )
    when(cnV2IsV2Label(obj)
      return(obj)
    )
    otype = car(errset(obj~>objType))
    when(otype == "figGroup"
      foreach(f car(errset(obj~>figs))
        when(cnV2IsV2Label(f)
          return(f)
        )
      )
      return(nil)
    )
    fg = car(errset(obj~>figGroup))
    when(fg && isCallable('dbobjectp) && dbobjectp(fg)
      foreach(f car(errset(fg~>figs))
        when(cnV2IsV2Label(f)
          return(f)
        )
      )
    )
    return(nil)
  )
)

;; Resolve enclosing figGroup for any (figGroup | bboxRect | fallbackLabel), or nil for legacy notes.
procedure(cnV2ResolveNoteGroup(obj)
  prog((otype lbl fg)
    unless(obj && isCallable('dbobjectp) && dbobjectp(obj)
      return(nil)
    )
    otype = car(errset(obj~>objType))
    when(otype == "figGroup"
      return(if(cnV2ResolveNoteLabel(obj) then obj else nil))
    )
    lbl = cnV2ResolveNoteLabel(obj)
    unless(lbl
      return(nil)
    )
    fg = car(errset(lbl~>figGroup))
    if(fg && isCallable('dbobjectp) && dbobjectp(fg) && car(errset(fg~>objType)) == "figGroup" then
      return(fg)
    else
      return(nil)
    )
  )
)

;; Resolve the selectable bboxRect inside the note's figGroup (or nil for legacy label-only notes).
procedure(cnV2ResolveNoteHitbox(obj)
  prog((fg legacyRect f otype role)
    fg = cnV2ResolveNoteGroup(obj)
    unless(fg
      return(nil)
    )
    legacyRect = nil
    foreach(f car(errset(fg~>figs))
      otype = car(errset(f~>objType))
      role = cnV2GetPropVal(f "cnV2Role")
      when(otype == "label" && role == "hitbox"
        return(f)
      )
      when(otype == "rect"
        when(role == "bbox"
          legacyRect = f
        )
        unless(legacyRect
          legacyRect = f
        )
      )
    )
    return(legacyRect)
  )
)

procedure(cnV2ResolveNoteBoxRect(obj)
  cnV2ResolveNoteHitbox(obj)
)

;; True for ANY component of a cnfont_v2 note (figGroup, bboxRect, or fallbackLabel).
procedure(cnV2IsV2Note(obj)
  cnV2ResolveNoteLabel(obj) != nil
)

procedure(cnV2CoreNormalizeStyle(style)
  let((s)
    s = cond(
      (stringp(style) lowerCase(style))
      (symbolp(style) lowerCase(symbolToString(style)))
      (t "stroke")
    )
    if(strncmp(s "solid" 5) == 0 then "solid" else "stroke")
  )
)

procedure(cnV2CoreNormalizeColor(color)
  let((c)
    c = cond(
      (stringp(color) lowerCase(color))
      (symbolp(color) lowerCase(symbolToString(color)))
      (t "white")
    )
    if(member(c list("white" "green" "yellow" "cyan" "red")) then c else "white")
  )
)

procedure(cnV2NormalizeEngine(engine)
  let((e)
    e = cond(
      (null(engine) "auto")
      (symbolp(engine) lowerCase(symbolToString(engine)))
      (stringp(engine) lowerCase(engine))
      (t "auto")
    )
    cond(
      (strncmp(e "native" 6) == 0  'native)
      (strncmp(e "overlay" 7) == 0 'overlay)
      (t                           'auto)
    )
  )
)

;; Resolve effective rendering engine: 'native (IC25.1+ Native TrueType) or 'overlay (Pre-IC25.1 Vector).
;; Never returns 'native if IC25.1+ Native TrueType is not ready (warns gently once and falls back to 'overlay).
procedure(cnV2ResolveEngine(@optional (requested nil))
  let((req natReady)
    req = if(requested != nil then cnV2NormalizeEngine(requested) else cnV2NormalizeEngine(cnV2RenderEngine))
    natReady = and(
      isCallable('cnV2VersionAtLeast)
      car(errset(cnV2VersionAtLeast(25 1)))
      isCallable('cnV2NativeIsReady)
      car(errset(cnV2NativeIsReady()))
    )
    when(natReady
      cnV2NativeFallbackWarned = nil
    )
    cond(
      (req == 'overlay
        'overlay
      )
      (req == 'native
        if(natReady then
          'native
        else
          unless(cnV2NativeFallbackWarned
            cnV2NativeFallbackWarned = t
            warn("[cnfont_v2] Native TrueType is not ready in this session; falling back to Pre-IC25.1 Vector Overlay.\n")
          )
          'overlay
        )
      )
      (t
        if(natReady then 'native else 'overlay)
      )
    )
  )
)

procedure(cnV2CompatModeLabel()
  let((isIc25 req eff)
    isIc25 = and(isCallable('cnV2VersionAtLeast) car(errset(cnV2VersionAtLeast(25 1))))
    req = cnV2NormalizeEngine(cnV2RenderEngine)
    eff = cnV2ResolveEngine(req)
    cond(
      (!isIc25
        "Pre-IC25.1 Vector Overlay"
      )
      (req == 'auto && eff == 'native
        "Auto [Native TrueType]"
      )
      (req == 'auto
        "Auto [Pre-IC25.1 Vector Overlay]"
      )
      (req == 'native && eff == 'native
        "Native TrueType"
      )
      (t
        "Pre-IC25.1 Vector Overlay"
      )
    )
  )
)

procedure(cnV2WrapAsciiNotice(text maxCols maxLines)
  let((words lines cur w nextCand)
    if(!stringp(text) || strlen(text) <= maxCols || maxLines <= 1 then
      if(stringp(text) && strlen(text) > maxCols then substring(text 1 maxCols) else (if stringp(text) then text else "[CN]"))
    else
      words = parseString(text " \t\n\r")
      lines = nil
      cur = ""
      foreach(w words
        when(length(lines) < maxLines
          if(strlen(cur) == 0 then
            cur = if(strlen(w) > maxCols then substring(w 1 maxCols) else w)
          else
            nextCand = strcat(cur " " w)
            if(strlen(nextCand) <= maxCols then
              cur = nextCand
            else
              lines = cons(cur lines)
              if(length(lines) < maxLines then
                cur = if(strlen(w) > maxCols then substring(w 1 maxCols) else w)
              else
                cur = ""
              )
            )
          )
        )
      )
      when(strlen(cur) > 0 && length(lines) < maxLines
        lines = cons(cur lines)
      )
      if(dtpr(lines) then buildString(reverse(lines) "\n") else "[CN]")
    )
  )
)

;; Fit hidden fallbackLabel strictly inside boxBBox so figGroup~>bBox == bboxRect~>bBox
;; with ZERO overhang across all 9 justifications & 6 orientations, while keeping
;; lbl~>height >= 1 DBU (never 0.0!) so stock no-SKILL Virtuoso still displays it!
procedure(cnV2FitFallbackLabelInBox(lbl boxBBox)
  prog((cv dbu minH bx0 by0 bx1 by1 boxW boxH xy ox oy
        i lbb lx0 ly0 lx1 ly1 curH ratio availL availR availD availU
        needL needR needD needU lw lh newH newDbu
        ori rot90 spanW spanH maxCols maxLines fb cand)
    unless(lbl && isCallable('dbobjectp) && dbobjectp(lbl) && dtpr(boxBBox) && length(boxBBox) == 2
      return(nil)
    )
    cv = car(errset(lbl~>cellView))
    dbu = when(cv car(errset(cv~>DBUPerUU)))
    unless(numberp(dbu) && dbu > 0 dbu = 160.0)
    dbu = float(dbu)
    minH = 1.0 / dbu

    bx0 = float(min(caar(boxBBox) caadr(boxBBox)))
    bx1 = float(max(caar(boxBBox) caadr(boxBBox)))
    by0 = float(min(cadar(boxBBox) cadadr(boxBBox)))
    by1 = float(max(cadar(boxBBox) cadadr(boxBBox)))
    boxW = max(minH bx1 - bx0)
    boxH = max(minH by1 - by0)

    xy = car(errset(lbl~>xy))
    unless(dtpr(xy) && numberp(car(xy)) && numberp(cadr(xy))
      return(nil)
    )
    ox = float(car(xy))
    oy = float(cadr(xy))

    ;; Step 1: Shrink lbl~>height proportionally (clamped to >= 1 DBU so never 0.0!)
    for(i 1 4
      lbb = car(errset(lbl~>bBox))
      when(dtpr(lbb) && length(lbb) == 2
        lx0 = float(min(caar(lbb) caadr(lbb)))
        lx1 = float(max(caar(lbb) caadr(lbb)))
        ly0 = float(min(cadar(lbb) cadadr(lbb)))
        ly1 = float(max(cadar(lbb) cadadr(lbb)))
        when(lx0 >= bx0 - 1e-6 && ly0 >= by0 - 1e-6 && lx1 <= bx1 + 1e-6 && ly1 <= by1 + 1e-6
          return(t)
        )
        curH = car(errset(lbl~>height))
        unless(numberp(curH) && curH > 0.0 curH = minH)
        availL = max(1e-6 ox - bx0)
        availR = max(1e-6 bx1 - ox)
        availD = max(1e-6 oy - by0)
        availU = max(1e-6 by1 - oy)
        needL = ox - lx0
        needR = lx1 - ox
        needD = oy - ly0
        needU = ly1 - oy
        ratio = 1.0
        when(needL > 1e-6 ratio = min(ratio availL / needL))
        when(needR > 1e-6 ratio = min(ratio availR / needR))
        when(needD > 1e-6 ratio = min(ratio availD / needD))
        when(needU > 1e-6 ratio = min(ratio availU / needU))
        lw = lx1 - lx0
        lh = ly1 - ly0
        when(lw > 1e-6 ratio = min(ratio boxW / lw))
        when(lh > 1e-6 ratio = min(ratio boxH / lh))
        when(ratio >= 0.99 ratio = 0.5)
        newDbu = max(1 fix(curH * ratio * 0.88 * dbu))
        newH = float(newDbu) / dbu
        when(abs(newH - curH) < 1e-7
          ;; Already at 1 DBU floor — break to Step 2 compact notice wrap
          i = 4
        )
        errset(lbl~>height = newH)
      )
    )

    ;; Check if 1-DBU height already fits strictly inside boxBBox
    lbb = car(errset(lbl~>bBox))
    when(dtpr(lbb) && length(lbb) == 2
      lx0 = float(min(caar(lbb) caadr(lbb)))
      lx1 = float(max(caar(lbb) caadr(lbb)))
      ly0 = float(min(cadar(lbb) cadadr(lbb)))
      ly1 = float(max(cadar(lbb) cadadr(lbb)))
      when(lx0 >= bx0 - 1e-6 && ly0 >= by0 - 1e-6 && lx1 <= bx1 + 1e-6 && ly1 <= by1 + 1e-6
        return(t)
      )
    )

    ;; Step 2: For ultra-short notes (e.g. 1-2 chars at h=0.0625/0.1), wrap/compact displayed
    ;; fallback text at 1 DBU so it fits 100% strictly inside boxBBox while staying readable!
    ;; (Full fallback string remains preserved in cnV2Fallback property.)
    errset(lbl~>height = minH)
    ori = car(errset(lbl~>orient))
    rot90 = or(ori == "R90" ori == "R270" ori == "MXR90" ori == "MYR90")
    spanW = if(rot90 then boxH else boxW)
    spanH = if(rot90 then boxW else boxH)
    maxCols = max(4 fix((spanW * 0.85) / (0.80 * minH)))
    maxLines = max(1 fix((spanH * 0.85) / (1.50 * minH)))
    fb = car(errset(lbl~>theLabel))
    cand = cnV2WrapAsciiNotice(fb maxCols maxLines)
    errset(lbl~>theLabel = cand)

    ;; Final verification; if still overhanging (extreme tiny box), fall back to concise "[CN]" / "."
    foreach(shortStr list("[CNNote]" "[CN]" ".")
      lbb = car(errset(lbl~>bBox))
      when(dtpr(lbb) && length(lbb) == 2
        lx0 = float(min(caar(lbb) caadr(lbb)))
        lx1 = float(max(caar(lbb) caadr(lbb)))
        ly0 = float(min(cadar(lbb) cadadr(lbb)))
        ly1 = float(max(cadar(lbb) cadadr(lbb)))
        when(lx0 >= bx0 - 1e-6 && ly0 >= by0 - 1e-6 && lx1 <= bx1 + 1e-6 && ly1 <= by1 + 1e-6
          return(t)
        )
        errset(lbl~>theLabel = shortStr)
      )
    )
    return(t)
  )
)

procedure(cnV2WriteNoteProps(lbl @key text font style color height justify orient lineSpacing fallback backend engine)
  prog((textStr styleStr colorStr)
    unless(lbl && isCallable('dbobjectp) && dbobjectp(lbl)
      return(nil)
    )
    errset(dbReplaceProp(lbl "cnV2Magic" "string" "cnfont_v2"))
    errset(dbReplaceProp(lbl "cnV2Version" "string" "2.1"))
    when(backend != nil
      errset(dbReplaceProp(lbl "cnV2Backend" "string"
        if(symbolp(backend) then symbolToString(backend) else backend)))
    )
    when(engine != nil
      errset(dbReplaceProp(lbl "cnV2Engine" "string"
        symbolToString(cnV2NormalizeEngine(engine))))
    )
    when(text != nil
      textStr = if(stringp(text) then text else cnV2CodepointsToUtf8(text))
      errset(dbReplaceProp(lbl "cnV2Text" "string" textStr))
    )
    when(stringp(font) && strlen(font) > 0
      errset(dbReplaceProp(lbl "cnV2Font" "string" font))
    )
    when(style != nil
      styleStr = cnV2CoreNormalizeStyle(style)
      errset(dbReplaceProp(lbl "cnV2Style" "string" styleStr))
    )
    when(color != nil
      colorStr = cnV2CoreNormalizeColor(color)
      errset(dbReplaceProp(lbl "cnV2Color" "string" colorStr))
    )
    when(numberp(height) && height > 0.0
      errset(dbReplaceProp(lbl "cnV2Height" "float" float(height)))
    )
    when(stringp(justify) && strlen(justify) > 0
      errset(dbReplaceProp(lbl "cnV2Justify" "string" justify))
    )
    when(stringp(orient) && strlen(orient) > 0
      errset(dbReplaceProp(lbl "cnV2Orient" "string" orient))
    )
    when(numberp(lineSpacing) && lineSpacing > 0.0
      errset(dbReplaceProp(lbl "cnV2LineSpacing" "float" float(lineSpacing)))
    )
    when(stringp(fallback) && strlen(fallback) > 0
      errset(dbReplaceProp(lbl "cnV2Fallback" "string" fallback))
    )
    return(lbl)
  )
)

procedure(cnV2ReadNoteProps(obj)
  prog((lbl text font style color height pH justify orient lineSpacing fallback
        backend engine xy oaH oaJ oaO oaLbl)
    lbl = cnV2ResolveNoteLabel(obj)
    unless(lbl
      return(nil)
    )
    backend = cnV2GetPropVal(lbl "cnV2Backend" nil)
    unless(stringp(backend) && member(backend list("universal" "native" "overlay"))
      backend = "universal"
    )
    engine = cnV2GetPropVal(lbl "cnV2Engine" nil)
    unless(stringp(engine) && member(engine list("auto" "native" "overlay"))
      engine = backend
    )

    text = cnV2GetPropVal(lbl "cnV2Text" nil)
    unless(stringp(text)
      oaLbl = car(errset(lbl~>theLabel))
      text = if(backend == "native" && stringp(oaLbl) then oaLbl else "")
    )
    font = cnV2GetPropVal(lbl "cnV2Font" "sarasa-regular")
    unless(stringp(font) && strlen(font) > 0 font = "sarasa-regular")
    style = cnV2CoreNormalizeStyle(cnV2GetPropVal(lbl "cnV2Style" "stroke"))
    color = cnV2CoreNormalizeColor(cnV2GetPropVal(lbl "cnV2Color" "white"))

    ;; CRITICAL: Prefer cnV2Height property (NOT shrunk overlay fallback lbl~>height!),
    ;; while reading live OA xy / justify / orient so native m/Shift+M/c/r stay synced.
    xy = car(errset(lbl~>xy))
    pH = cnV2GetPropVal(lbl "cnV2Height" nil)
    oaH = car(errset(lbl~>height))
    height = cond(
      (numberp(pH) && pH > 0.0 float(pH))
      (numberp(oaH) && oaH > 0.0 float(oaH))
      (t 0.1)
    )
    oaJ = car(errset(lbl~>justify))
    justify = if(stringp(oaJ) && strlen(oaJ) > 0 then oaJ else cnV2GetPropVal(lbl "cnV2Justify" "lowerLeft"))
    oaO = car(errset(lbl~>orient))
    orient = if(stringp(oaO) && strlen(oaO) > 0 then oaO else cnV2GetPropVal(lbl "cnV2Orient" "R0"))

    lineSpacing = cnV2GetPropVal(lbl "cnV2LineSpacing" 1.25)
    unless(numberp(lineSpacing) && lineSpacing > 0.0 lineSpacing = 1.25)

    fallback = cnV2GetPropVal(lbl "cnV2Fallback" nil)
    unless(stringp(fallback) && strlen(fallback) > 0
      oaLbl = car(errset(lbl~>theLabel))
      fallback = if(backend != "native" && stringp(oaLbl) && strlen(oaLbl) > 0 then oaLbl else cnV2DefaultFallback)
    )

    return(list(nil
      'isV2 t
      'backend backend
      'engine engine
      'text text
      'font font
      'style style
      'color color
      'height height
      'justify justify
      'orient orient
      'lineSpacing float(lineSpacing)
      'fallback fallback
      'xy xy
    ))
  )
)

procedure(cnV2RedrawCellViewWindows(cv)
  let((wins ciw wcv)
    when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) &&
         isCallable('hiGetWindowList) && isCallable('hiRedraw)
      ciw = if(isCallable('hiGetCIWindow) then car(errset(hiGetCIWindow())) else nil)
      wins = car(errset(hiGetWindowList()))
      foreach(w wins
        when(w && w != ciw
          wcv = if(isCallable('geGetWindowCellView) then car(errset(geGetWindowCellView(w))) else nil)
          when(null(cv) || wcv == cv
            errset(hiRedraw(w))
          )
        )
      )
    )
    t
  )
)

procedure(cnV2RefreshAfterMutation(cv @optional (allowIpc t))
  when(cv && isCallable('dbobjectp) && dbobjectp(cv)
    if(isCallable('cnV2SyncCellView) then
      car(errset(cnV2SyncCellView(cv t allowIpc)))
    else
      when(isCallable('cnV2RenderCellView)
        car(errset(cnV2RenderCellView(cv allowIpc)))
      )
      cnV2RedrawCellViewWindows(cv)
    )
  )
  t
)

;; ----------------------------------------------------------------------------
;; Public OA Fallback Note CRUD API
;; ----------------------------------------------------------------------------

procedure(cnV2FallbackBBox(pt height)
  let((ox oy h)
    ox = float(car(pt))
    oy = float(cadr(pt))
    h = if(numberp(height) && height > 0.0 then float(height) else 0.1)
    list(list(ox - 0.2 * h oy - 0.2 * h) list(ox + 1.2 * h oy + 1.2 * h))
  )
)

;; Universal Portable OA Note Creation (Unified Automatic Compatibility Layer).
;; ALWAYS stores ONE portable figGroup (tight bboxRect + fitted hidden ASCII fallbackLabel)
;; so the exact same saved schematic:
;;   - Shows clean ASCII fallback when opened WITHOUT SKILL (schCheck => (0 0))
;;   - Auto-renders crisp IC25.1+ Native TrueType via geAddHilightLabel on IC25.1+
;;   - Auto-renders Pre-IC25.1 External TTF Vector Overlay on IC6.1/IC23.1 (or when toggled)
procedure(cnV2CountTextLines(str)
  let((cnt i n)
    cnt = 1
    n = if(stringp(str) then strlen(str) else 0)
    for(i 1 n
      when(substring(str i 1) == "\n"
        cnt = cnt + 1
      )
    )
    cnt
  )
)

procedure(cnV2MakeSpaceGrid(nCols nLines)
  let((cols lns row i rows)
    cols = max(1 min(400 fix(nCols)))
    lns = max(1 min(100 fix(nLines)))
    row = ""
    for(i 1 cols
      row = strcat(row " ")
    )
    rows = nil
    for(i 1 lns
      rows = cons(row rows)
    )
    buildString(rows "\n")
  )
)

;; 1-step exact width calibration (~0.05ms) for an invisible space-only OA hitbox label
;; on ("text" "drawing"): zero visible pixels when unselected, natively clickable inside
;; the text region, and triggers Cadence's exact native white selection box when selected!
procedure(cnV2CalibrateHitboxLabel(hbLbl textStr height font styleStr justify orient targetBB)
  prog((dbu cv pad boxW boxH rot90 spanX spanY oaFont
        bb10 h10 newH bb2 w2 nCols bb3 w3)
    unless(hbLbl && isCallable('dbobjectp) && dbobjectp(hbLbl)
      return(nil)
    )
    cv = car(errset(hbLbl~>cellView))
    dbu = when(cv car(errset(cv~>DBUPerUU)))
    unless(numberp(dbu) && dbu > 0 dbu = 160.0)
    dbu = float(dbu)
    height = if(numberp(height) && height > 0.0 then float(height) else 0.1)
    pad = max(0.20 * height 2.0 / dbu)

    rot90 = or(orient == "R90" orient == "R270" orient == "MXR90" orient == "MYR90")
    if(dtpr(targetBB) && length(targetBB) == 2 && dtpr(car(targetBB)) && dtpr(cadr(targetBB)) then
      boxW = abs(float(caadr(targetBB)) - float(caar(targetBB)))
      boxH = abs(float(cadadr(targetBB)) - float(cadar(targetBB)))
      spanX = max(height * 0.70 ((if rot90 then boxH else boxW) - 1.8 * pad))
      spanY = max(height * 0.90 ((if rot90 then boxW else boxH) - 1.8 * pad))
    else
      spanX = max(height * 0.80 float(strlen(or(textStr " "))) * height * 0.6)
      spanY = max(height * 1.10 float(cnV2CountTextLines(textStr)) * height * 1.35)
    )

    oaFont = if(isCallable('cnV2ResolveNativeSlot) then
               or(car(errset(cnV2ResolveNativeSlot(font styleStr))) "stick")
             else
               if(styleStr == "solid" then "roman" else "stick")
             )

    ; Always use 2 lines of spaces ("   \n   ") so even 1-line notes have full 2D height
    ; (FreeType space glyph has 0 vertical ascent on a 1-line label, whereas a 2-line space
    ; grid produces an exact full-height clickable rectangle with 0 visible pixels!).
    errset(hbLbl~>font = oaFont)
    errset(hbLbl~>height = height)
    errset(hbLbl~>justify = justify)
    errset(hbLbl~>orient = "R0")
    errset(hbLbl~>isOverbar = nil)
    errset(hbLbl~>isDrafted = nil)
    errset(hbLbl~>theLabel = cnV2MakeSpaceGrid(10 2))

    ; Step 1: Calibrate label height so 2-line vertical span matches exact spanY
    bb10 = car(errset(hbLbl~>bBox))
    h10 = when(dtpr(bb10) && length(bb10) == 2
            abs(float(cadadr(bb10)) - float(cadar(bb10)))
          )
    when(numberp(h10) && h10 > 1e-5
      newH = max(2.0 / dbu float(round((height * spanY / h10) * dbu)) / dbu)
      errset(hbLbl~>height = newH)
    )

    ; Step 2: Calibrate space column count so horizontal span matches exact spanX (with 1-step refinement)
    bb2 = car(errset(hbLbl~>bBox))
    w2 = when(dtpr(bb2) && length(bb2) == 2
           abs(float(caadr(bb2)) - float(caar(bb2)))
         )
    nCols = if(numberp(w2) && w2 > 1e-5 then
              max(1 min(400 round(10.0 * spanX / w2)))
            else
              max(1 min(400 round(spanX / max(0.01 height * 0.5))))
            )
    errset(hbLbl~>theLabel = cnV2MakeSpaceGrid(nCols 2))
    bb3 = car(errset(hbLbl~>bBox))
    w3 = when(dtpr(bb3) && length(bb3) == 2
           abs(float(caadr(bb3)) - float(caar(bb3)))
         )
    when(numberp(w3) && w3 > 1e-5 && abs(w3 - spanX) > 2.0 / dbu
      nCols = max(1 min(400 round(float(nCols) * spanX / w3)))
      errset(hbLbl~>theLabel = cnV2MakeSpaceGrid(nCols 2))
    )

    errset(hbLbl~>orient = orient)
    return(car(errset(hbLbl~>bBox)))
  )
)

procedure(cnV2CreateHitboxLabel(cv pt textStr height font styleStr justify orient targetBB)
  prog((hbLbl oaFont)
    unless(cv && isCallable('dbCreateLabel)
      return(nil)
    )
    oaFont = if(isCallable('cnV2ResolveNativeSlot) then
               or(car(errset(cnV2ResolveNativeSlot(font styleStr))) "stick")
             else
               if(styleStr == "solid" then "roman" else "stick")
             )
    hbLbl = car(errset(dbCreateLabel(
      cv
      list("text" "drawing")
      list(float(car(pt)) float(cadr(pt)))
      " "
      justify
      "R0"
      oaFont
      float(height)
    )))
    unless(hbLbl
      return(nil)
    )
    errset(dbReplaceProp(hbLbl "cnV2Magic" "string" "cnfont_v2"))
    errset(dbReplaceProp(hbLbl "cnV2Role" "string" "hitbox"))
    cnV2CalibrateHitboxLabel(hbLbl textStr height font styleStr justify orient targetBB)
    return(hbLbl)
  )
)

procedure(cnV2CreateNote(cv pt text
                         @key (height 0.1) (font "sarasa-regular")
                              (style "stroke") (color "white")
                              (justify "lowerLeft") (orient "R0")
                              (lineSpacing 1.25) (fallback nil)
                              (engine nil) (allowIpc t))
  prog((lpp boxLpp noticeText textStr styleStr colorStr lbl paddedBB rect fg fgName)
    unless(cv && isCallable('dbobjectp) && dbobjectp(cv)
      warn("cnV2CreateNote: invalid or nil cellView\n")
      return(nil)
    )
    unless(listp(pt) && length(pt) == 2 && numberp(car(pt)) && numberp(cadr(pt))
      warn("cnV2CreateNote: pt must be a 2-number coordinate pair (x:y)\n")
      return(nil)
    )
    unless(stringp(text) || listp(text)
      warn("cnV2CreateNote: text must be a UTF-8 string or codepoint list\n")
      return(nil)
    )
    unless(numberp(height) && height > 0.0
      height = 0.1
    )
    unless(stringp(font) && strlen(font) > 0
      font = "sarasa-regular"
    )
    styleStr = cnV2CoreNormalizeStyle(style)
    colorStr = cnV2CoreNormalizeColor(color)
    unless(stringp(justify) && strlen(justify) > 0 justify = "lowerLeft")
    unless(stringp(orient) && strlen(orient) > 0 orient = "R0")
    unless(numberp(lineSpacing) && lineSpacing > 0.0 lineSpacing = 1.25)

    textStr = if(stringp(text) then text else cnV2CodepointsToUtf8(text))
    noticeText = if(stringp(fallback) && strlen(fallback) > 0 then fallback else cnV2DefaultFallback)

    lpp = cnV2ResolveFallbackLpp(cv)
    lbl = car(errset(dbCreateLabel(cv lpp pt noticeText justify orient "stick" float(height))))
    unless(lbl
      warn("cnV2CreateNote: dbCreateLabel failed on lpp=%L\n" lpp)
      return(nil)
    )
    errset(lbl~>isOverbar = nil)

    cnV2WriteNoteProps(lbl
      ?text textStr
      ?font font
      ?style styleStr
      ?color colorStr
      ?height float(height)
      ?justify justify
      ?orient orient
      ?lineSpacing float(lineSpacing)
      ?fallback noticeText
      ?backend "universal"
      ?engine (if engine != nil then cnV2NormalizeEngine(engine) else 'auto))

    paddedBB = if(isCallable('cnV2ComputeNoteBBox) then
                 car(errset(cnV2ComputeNoteBBox(cv lbl allowIpc)))
               else
                 nil
               )
    unless(dtpr(paddedBB)
      paddedBB = cnV2FallbackBBox(pt height)
    )

    fg = nil
    when(isCallable('dbCreateFigGroup) && isCallable('dbAddFigToFigGroup)
      rect = cnV2CreateHitboxLabel(cv pt textStr height font styleStr justify orient paddedBB)
      if(rect then
        ;; Fit hidden fallbackLabel strictly inside invisible hitboxLbl~>bBox so
        ;; fg~>bBox == hitboxLbl~>bBox (ZERO visible border when unselected, native
        ;; Cadence white selection highlight box when clicked/selected!).
        let((hbBox)
          hbBox = car(errset(rect~>bBox))
          cnV2FitFallbackLabelInBox(lbl (if dtpr(hbBox) then hbBox else paddedBB))
        )
      else
        ;; Ultimate fallback if hitbox label could not be created
        cnV2FitFallbackLabelInBox(lbl paddedBB)
        when(isCallable('dbCreateRect)
          boxLpp = cnV2ResolveBoxLpp(cv)
          rect = car(errset(dbCreateRect(cv boxLpp paddedBB)))
          when(rect
            errset(dbReplaceProp(rect "cnV2Magic" "string" "cnfont_v2"))
            errset(dbReplaceProp(rect "cnV2Role" "string" "bbox"))
          )
        )
      )
      when(rect
        fgName = cnV2UniqueFigGroupName(cv "cnV2Note")
        fg = car(errset(dbCreateFigGroup(cv fgName t list(float(car(pt)) float(cadr(pt))) "R0")))
        if(fg then
          errset(dbReplaceProp(fg "cnV2Magic" "string" "cnfont_v2"))
          errset(dbReplaceProp(fg "cnV2Role" "string" "group"))
          errset(dbAddFigToFigGroup(fg lbl))
          errset(dbAddFigToFigGroup(fg rect))
        else
          errset(dbDeleteObject(rect))
        )
      )
    )
    unless(fg
      cnV2FitFallbackLabelInBox(lbl paddedBB)
    )

    cnV2RefreshAfterMutation(cv allowIpc)
    return(if(fg then fg else lbl))
  )
)

procedure(cnV2EditNote(obj
                       @key text height font style color justify orient
                            lineSpacing fallback engine (allowIpc t))
  prog((lbl fg rect props cv newText newH newFont newStyle newColor newJust newOrient newLS newFb
        isLegacyNative oaFont newBB)
    lbl = cnV2ResolveNoteLabel(obj)
    unless(lbl
      warn("cnV2EditNote: object is not a cnfont_v2 note\n")
      return(nil)
    )
    fg = cnV2ResolveNoteGroup(obj)
    rect = cnV2ResolveNoteBoxRect(obj)
    props = cnV2ReadNoteProps(lbl)
    unless(props
      warn("cnV2EditNote: failed to read note properties\n")
      return(nil)
    )
    cv = car(errset(lbl~>cellView))
    newText = if(text != nil then (if stringp(text) then text else cnV2CodepointsToUtf8(text)) else props->text)
    newH = if(numberp(height) && height > 0.0 then float(height) else props->height)
    newFont = if(stringp(font) && strlen(font) > 0 then font else props->font)
    newStyle = if(style != nil then cnV2CoreNormalizeStyle(style) else props->style)
    newColor = if(color != nil then cnV2CoreNormalizeColor(color) else props->color)
    newJust = if(stringp(justify) && strlen(justify) > 0 then justify else props->justify)
    newOrient = if(stringp(orient) && strlen(orient) > 0 then orient else props->orient)
    newLS = if(numberp(lineSpacing) && lineSpacing > 0.0 then float(lineSpacing) else props->lineSpacing)
    newFb = if(stringp(fallback) && strlen(fallback) > 0 then fallback else props->fallback)

    ;; Backward-compatible in-place edit for older standalone OA native labels (on text/drawing, no figGroup)
    isLegacyNative = and(null(fg) props->backend == "native" car(errset(lbl~>lpp)) == list("text" "drawing"))
    when(isLegacyNative
      oaFont = if(newStyle == "solid" then "roman" else "stick")
      errset(lbl~>theLabel = newText)
      errset(lbl~>height = newH)
      errset(lbl~>justify = newJust)
      errset(lbl~>orient = newOrient)
      errset(lbl~>font = oaFont)
      errset(lbl~>isOverbar = nil)
      cnV2WriteNoteProps(lbl
        ?text newText
        ?font newFont
        ?style newStyle
        ?color newColor
        ?height newH
        ?justify newJust
        ?orient newOrient
        ?lineSpacing newLS
        ?fallback newFb
        ?backend "native"
        ?engine 'auto)
      cnV2RefreshAfterMutation(cv allowIpc)
      return(lbl)
    )

    ;; Standard universal figGroup note update (recomputes tight bboxRect & re-fits fallbackLabel!)
    errset(lbl~>theLabel = newFb)
    errset(lbl~>height = newH)
    errset(lbl~>justify = newJust)
    errset(lbl~>orient = newOrient)
    errset(lbl~>isOverbar = nil)

    cnV2WriteNoteProps(lbl
      ?text newText
      ?font newFont
      ?style newStyle
      ?color newColor
      ?height newH
      ?justify newJust
      ?orient newOrient
      ?lineSpacing newLS
      ?fallback newFb
      ?backend "universal"
      ?engine 'auto)

    when(isCallable('cnV2ComputeNoteBBox)
      newBB = car(errset(cnV2ComputeNoteBBox(cv lbl allowIpc)))
      when(dtpr(newBB)
        let((hbBox ptCur)
          hbBox = newBB
          ptCur = car(errset(lbl~>xy))
          cond(
            (rect && car(errset(rect~>objType)) == "label"
              when(dtpr(ptCur) errset(rect~>xy = ptCur))
              hbBox = or(cnV2CalibrateHitboxLabel(rect newText newH newFont newStyle newJust newOrient newBB) newBB)
            )
            (rect && car(errset(rect~>objType)) == "rect" && fg && dtpr(ptCur)
              ; Seamlessly upgrade legacy warm-tan bbox rect -> invisible space-only hitbox label!
              let((newHb)
                newHb = cnV2CreateHitboxLabel(cv ptCur newText newH newFont newStyle newJust newOrient newBB)
                if(newHb then
                  errset(dbAddFigToFigGroup(fg newHb))
                  errset(dbDeleteObject(rect))
                  hbBox = or(car(errset(newHb~>bBox)) newBB)
                else
                  errset(rect~>bBox = newBB)
                )
              )
            )
            (rect
              errset(rect~>bBox = newBB)
            )
          )
          cnV2FitFallbackLabelInBox(lbl hbBox)
        )
      )
    )

    cnV2RefreshAfterMutation(cv allowIpc)
    return(if(fg then fg else lbl))
  )
)

procedure(cnV2MoveNote(obj newPt @optional (allowIpc t))
  prog((lbl fg cv oldPt dx dy)
    lbl = cnV2ResolveNoteLabel(obj)
    unless(lbl
      warn("cnV2MoveNote: object is not a cnfont_v2 note\n")
      return(nil)
    )
    unless(listp(newPt) && length(newPt) == 2 && numberp(car(newPt)) && numberp(cadr(newPt))
      warn("cnV2MoveNote: newPt must be a 2-number coordinate pair\n")
      return(nil)
    )
    fg = cnV2ResolveNoteGroup(obj)
    cv = car(errset(lbl~>cellView))
    if(fg && isCallable('dbMoveFig) then
      oldPt = car(errset(lbl~>xy))
      if(dtpr(oldPt) && numberp(car(oldPt)) && numberp(cadr(oldPt)) then
        dx = float(car(newPt)) - float(car(oldPt))
        dy = float(cadr(newPt)) - float(cadr(oldPt))
        errset(dbMoveFig(fg cv list(list(dx dy) "R0")))
      else
        errset(lbl~>xy = list(float(car(newPt)) float(cadr(newPt))))
      )
    else
      errset(lbl~>xy = list(float(car(newPt)) float(cadr(newPt))))
    )
    cnV2RefreshAfterMutation(cv allowIpc)
    return(if(fg then fg else lbl))
  )
)

procedure(cnV2DeleteNote(obj)
  prog((lbl fg cv members m)
    lbl = cnV2ResolveNoteLabel(obj)
    unless(lbl
      return(nil)
    )
    fg = cnV2ResolveNoteGroup(obj)
    cv = car(errset(lbl~>cellView))
    if(fg then
      members = car(errset(copy(fg~>figs)))
      foreach(m members
        when(m && isCallable('dbobjectp) && dbobjectp(m)
          errset(dbDeleteObject(m))
        )
      )
      errset(dbDeleteObject(fg))
    else
      car(errset(dbDeleteObject(lbl)))
    )
    cnV2RefreshAfterMutation(cv nil)
    return(t)
  )
)

;; ----------------------------------------------------------------------------
;; Rendered BBox Hit-Test (enables clicking notes even when fallback LPP hidden)
;; ----------------------------------------------------------------------------

procedure(cnV2BBoxDistSq(px py bb tol)
  prog((p0 p1 x0 y0 x1 y1 minX maxX minY maxY dx dy area cx cy)
    unless(listp(bb) && length(bb) == 2
      return(nil)
    )
    p0 = car(bb)
    p1 = cadr(bb)
    unless(listp(p0) && listp(p1) && length(p0) == 2 && length(p1) == 2
      return(nil)
    )
    x0 = float(car(p0))
    y0 = float(cadr(p0))
    x1 = float(car(p1))
    y1 = float(cadr(p1))
    minX = if(x0 <= x1 then x0 else x1)
    maxX = if(x0 <= x1 then x1 else x0)
    minY = if(y0 <= y1 then y0 else y1)
    maxY = if(y0 <= y1 then y1 else y0)

    when(px < minX - tol || px > maxX + tol || py < minY - tol || py > maxY + tol
      return(nil)
    )
    dx = cond(
      (px < minX minX - px)
      (px > maxX px - maxX)
      (t 0.0)
    )
    dy = cond(
      (py < minY minY - py)
      (py > maxY py - maxY)
      (t 0.0)
    )
    cx = 0.5 * (minX + maxX)
    cy = 0.5 * (minY + maxY)
    area = (maxX - minX) * (maxY - minY)
    ;; Return (edgeDistSq centerDistSq area)
    return(list(dx * dx + dy * dy (px - cx) * (px - cx) + (py - cy) * (py - cy) area))
  )
)

procedure(cnV2HitTest(cv pt @optional (tol 0.04))
  prog((px py tolF entries seen bestLbl bestEdge bestCenter score lbl bb)
    unless(cv && isCallable('dbobjectp) && dbobjectp(cv) && listp(pt) && length(pt) == 2
      return(nil)
    )
    px = float(car(pt))
    py = float(cadr(pt))
    tolF = if(numberp(tol) && tol >= 0.0 then float(tol) else 0.04)
    seen = makeTable('cnV2HitSeen nil)
    bestLbl = nil
    bestEdge = nil
    bestCenter = nil

    ;; 1) Search rendered overlay bboxes first
    when(boundp('cnV2BBoxTable) && tablep(cnV2BBoxTable)
      entries = cnV2BBoxTable[cv]
      foreach(e entries
        when(listp(e) && length(e) == 2
          lbl = cnV2ResolveNoteLabel(car(e))
          bb = cadr(e)
          when(lbl
            seen[lbl] = t
            score = cnV2BBoxDistSq(px py bb tolF)
            when(score
              when(null(bestLbl) ||
                   car(score) < bestEdge - 1e-12 ||
                   (abs(car(score) - bestEdge) <= 1e-12 && cadr(score) < bestCenter)
                bestLbl = lbl
                bestEdge = car(score)
                bestCenter = cadr(score)
              )
            )
          )
        )
      )
    )

    ;; 2) Fallback: check OA label bBox for any v2 note not currently in overlay table
    foreach(s car(errset(cv~>shapes))
      when(cnV2IsV2Label(s) && !seen[s]
        bb = car(errset(s~>bBox))
        score = cnV2BBoxDistSq(px py bb tolF)
        when(score
          when(null(bestLbl) ||
               car(score) < bestEdge - 1e-12 ||
               (abs(car(score) - bestEdge) <= 1e-12 && cadr(score) < bestCenter)
            bestLbl = s
            bestEdge = car(score)
            bestCenter = cadr(score)
          )
        )
      )
    )

    return(bestLbl)
  )
)

;; ----------------------------------------------------------------------------
;; Status Summary
;; ----------------------------------------------------------------------------

procedure(cnV2CountNotesInCv(cv)
  let((cnt)
    cnt = 0
    when(cv && isCallable('dbobjectp) && dbobjectp(cv)
      foreach(s car(errset(cv~>shapes))
        when(cnV2IsV2Label(s)
          cnt = cnt + 1
        )
      )
    )
    cnt
  )
)

procedure(cnV2Status(@optional (silent nil))
  let((ver previewStr fStat fontsList fontLine ipcAvail pyExe cv noteCnt cvDesc
       reqEng effEng natDiag natLine lines msg)
    ver = cnV2GetVersionString()
    reqEng = cnV2NormalizeEngine(cnV2RenderEngine)
    effEng = cnV2ResolveEngine(reqEng)
    natDiag = if(isCallable('cnV2NativeDiagnose) then car(errset(cnV2NativeDiagnose())) else nil)
    natLine = if(natDiag then
                sprintf(nil "supported=%L vfSafe=%L ready=%L (%s)"
                  natDiag->supported natDiag->vfSafe natDiag->ready natDiag->reason)
              else
                "(cnv2_native.il not loaded)"
              )
    previewStr = if(cnV2PreviewFallback then "ON (showing stock fallback labels)" else "OFF (showing external TTF overlays)")
    fontsList = if(isCallable('cnV2ListFonts) then car(errset(cnV2ListFonts())) else nil)
    fontLine = if(fontsList then buildString(fontsList ", ") else "(none registered)")
    fStat = if(isCallable('cnV2FontStatus) then car(errset(cnV2FontStatus())) else nil)
    ipcAvail = if(fStat then fStat->ipcAvailable else nil)
    pyExe = if(fStat && stringp(fStat->pythonExe) then fStat->pythonExe else "(none)")

    cv = nil
    when(isCallable('hiGetCurrentWindow) && isCallable('geGetWindowCellView)
      let((w)
        w = car(errset(hiGetCurrentWindow()))
        when(w cv = car(errset(geGetWindowCellView(w))))
      )
    )
    noteCnt = cnV2CountNotesInCv(cv)
    cvDesc = if(cv then
      sprintf(nil "%s/%s/%s (mode=%s, notes=%d)"
        or(car(errset(cv~>libName)) "?")
        or(car(errset(cv~>cellName)) "?")
        or(car(errset(cv~>viewName)) "?")
        or(car(errset(cv~>mode)) "?")
        noteCnt)
    else
      "(no active schematic window)"
    )

    let((slotSum)
      slotSum = if(isCallable('cnV2NativeSlotSummary) then car(errset(cnV2NativeSlotSummary())) else nil)
      lines = list(
        "=== CN Note Status (Unified IC25.1+ Native TTF / Pre-IC25.1 Vector Overlay) ==="
        sprintf(nil "Root Dir         : %s" cnV2RootDir)
        sprintf(nil "Virtuoso         : %s" ver)
        sprintf(nil "Render Engine    : %s -> %s" symbolToString(reqEng) symbolToString(effEng))
        sprintf(nil "Native TTF Engine: %s" natLine)
      )
      when(stringp(slotSum) && strlen(slotSum) > 0
        lines = append(lines list(sprintf(nil "Native Font Slots: %s" slotSum)))
      )
      lines = append(lines list(
        sprintf(nil "Fallback LPP     : %L (alt: %L)" cnV2FallbackLpp cnV2FallbackLppAlt)
        sprintf(nil "Select Box LPP   : %L (alt: %L)" cnV2BoxLpp cnV2BoxLppAlt)
        sprintf(nil "Fallback Preview : %s" previewStr)
        sprintf(nil "Registered Fonts : %s" fontLine)
        sprintf(nil "IPC Vectorizer   : available=%L python=%s" ipcAvail pyExe)
        sprintf(nil "Active CellView  : %s" cvDesc)
      ))
    )

    msg = buildString(lines "\n")
    unless(silent
      printf("%s\n" msg)
    )
    msg
  )
)
