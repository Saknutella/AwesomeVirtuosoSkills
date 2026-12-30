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
procedure(cnV2ResolveNoteBoxRect(obj)
  prog((fg fallbackRect f otype)
    fg = cnV2ResolveNoteGroup(obj)
    unless(fg
      return(nil)
    )
    fallbackRect = nil
    foreach(f car(errset(fg~>figs))
      otype = car(errset(f~>objType))
      when(otype == "rect"
        when(cnV2GetPropVal(f "cnV2Role") == "bbox"
          return(f)
        )
        unless(fallbackRect
          fallbackRect = f
        )
      )
    )
    return(fallbackRect)
  )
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

procedure(cnV2WriteNoteProps(lbl @key text font style color height justify orient lineSpacing fallback)
  prog((textStr styleStr colorStr)
    unless(lbl && isCallable('dbobjectp) && dbobjectp(lbl)
      return(nil)
    )
    errset(dbReplaceProp(lbl "cnV2Magic" "string" "cnfont_v2"))
    errset(dbReplaceProp(lbl "cnV2Version" "string" "2.0"))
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
  prog((lbl text font style color height justify orient lineSpacing fallback xy oaH oaJ oaO oaLbl)
    lbl = cnV2ResolveNoteLabel(obj)
    unless(lbl
      return(nil)
    )
    text = cnV2GetPropVal(lbl "cnV2Text" "")
    unless(stringp(text) text = "")
    font = cnV2GetPropVal(lbl "cnV2Font" "sarasa-regular")
    unless(stringp(font) && strlen(font) > 0 font = "sarasa-regular")
    style = cnV2CoreNormalizeStyle(cnV2GetPropVal(lbl "cnV2Style" "stroke"))
    color = cnV2CoreNormalizeColor(cnV2GetPropVal(lbl "cnV2Color" "white"))

    ;; Prefer live OA attributes for xy / height / justify / orient so native Move/Rotate stays synced
    xy = car(errset(lbl~>xy))
    oaH = car(errset(lbl~>height))
    height = if(numberp(oaH) && oaH > 0.0 then float(oaH) else float(cnV2GetPropVal(lbl "cnV2Height" 0.1)))
    oaJ = car(errset(lbl~>justify))
    justify = if(stringp(oaJ) && strlen(oaJ) > 0 then oaJ else cnV2GetPropVal(lbl "cnV2Justify" "lowerLeft"))
    oaO = car(errset(lbl~>orient))
    orient = if(stringp(oaO) && strlen(oaO) > 0 then oaO else cnV2GetPropVal(lbl "cnV2Orient" "R0"))

    lineSpacing = cnV2GetPropVal(lbl "cnV2LineSpacing" 1.25)
    unless(numberp(lineSpacing) && lineSpacing > 0.0 lineSpacing = 1.25)

    fallback = cnV2GetPropVal(lbl "cnV2Fallback" nil)
    unless(stringp(fallback) && strlen(fallback) > 0
      oaLbl = car(errset(lbl~>theLabel))
      fallback = if(stringp(oaLbl) && strlen(oaLbl) > 0 then oaLbl else cnV2DefaultFallback)
    )

    return(list(nil
      'isV2 t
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

procedure(cnV2CreateNote(cv pt text
                         @key (height 0.1) (font "sarasa-regular")
                              (style "stroke") (color "white")
                              (justify "lowerLeft") (orient "R0")
                              (lineSpacing 1.25) (fallback nil) (allowIpc t))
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
      ?fallback noticeText)

    ;; Compute tight DBU-snapped padded bbox and wrap (fallbackLabel + bboxRect) in a figGroup
    ;; so native click/box-select, m/Shift+M move, c copy, Del delete, and u undo work seamlessly!
    paddedBB = if(isCallable('cnV2ComputeNoteBBox) then
                 car(errset(cnV2ComputeNoteBBox(cv lbl allowIpc)))
               else
                 nil
               )
    unless(dtpr(paddedBB)
      paddedBB = cnV2FallbackBBox(pt height)
    )

    fg = nil
    when(isCallable('dbCreateRect) && isCallable('dbCreateFigGroup) && isCallable('dbAddFigToFigGroup)
      boxLpp = cnV2ResolveBoxLpp(cv)
      rect = car(errset(dbCreateRect(cv boxLpp paddedBB)))
      when(rect
        errset(dbReplaceProp(rect "cnV2Magic" "string" "cnfont_v2"))
        errset(dbReplaceProp(rect "cnV2Role" "string" "bbox"))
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

    cnV2RefreshAfterMutation(cv allowIpc)
    return(if(fg then fg else lbl))
  )
)

procedure(cnV2EditNote(obj
                       @key text height font style color justify orient
                            lineSpacing fallback (allowIpc t))
  prog((lbl fg rect props cv newText newH newFont newStyle newColor newJust newOrient newLS newFb newBB)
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
      ?fallback newFb)

    ;; Recompute & update selectable bboxRect in place if present
    when(rect && isCallable('cnV2ComputeNoteBBox)
      newBB = car(errset(cnV2ComputeNoteBBox(cv lbl allowIpc)))
      when(dtpr(newBB)
        errset(rect~>bBox = newBB)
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
  let((ver previewStr fStat fontsList fontLine ipcAvail pyExe cv noteCnt cvDesc lines msg)
    ver = cnV2GetVersionString()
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

    lines = list(
      "=== CNFont v2 Status (Pre-IC25.1 Pure-SKILL External-Font Plugin) ==="
      sprintf(nil "Root Dir         : %s" cnV2RootDir)
      sprintf(nil "Virtuoso         : %s" ver)
      "API Compatibility: Pre-IC25.1 (IC6.1 / IC23.1+, ZERO IC25.1 APIs)"
      sprintf(nil "Fallback LPP     : %L (alt: %L)" cnV2FallbackLpp cnV2FallbackLppAlt)
      sprintf(nil "Select Box LPP   : %L (alt: %L)" cnV2BoxLpp cnV2BoxLppAlt)
      sprintf(nil "Fallback Preview : %s" previewStr)
      sprintf(nil "Registered Fonts : %s" fontLine)
      sprintf(nil "IPC Vectorizer   : available=%L python=%s" ipcAvail pyExe)
      sprintf(nil "Active CellView  : %s" cvDesc)
    )

    msg = buildString(lines "\n")
    unless(silent
      printf("%s\n" msg)
    )
    msg
  )
)
