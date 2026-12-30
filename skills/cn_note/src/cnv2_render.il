;;; ============================================================================
;;; cnv2_render.il — Pre-IC25.1 Pure-SKILL Highlight Renderer & Fallback Toggle
;;; ============================================================================
;;; 100% Pre-IC25.1 SKILL compatible (IC6.1 / IC23.1+); ZERO IC25.1 APIs.
;;; Renders external TTF vector glyphs ("stroke" M5 Skeleton & "solid" M1 Poly)
;;; via geCreateHilightSet on both editable ("a") and read-only ("r") schematics
;;; without dirtying OA cellViews (cv~>modifiedButNotSaved stays nil).
;;;
;;; Public API:
;;;   cnV2SetFallbackVisible(cv visible)
;;;   cnV2TogglePreview(@optional win)
;;;   cnV2RenderCellView(cv @optional allowIpc)
;;;   cnV2ClearCellView(cv)
;;;   cnV2RestoreAllFallbackVisibility()
;;; ============================================================================

;; ----------------------------------------------------------------------------
;; 1. Global State (reload-safe)
;; ----------------------------------------------------------------------------

unless(boundp('cnV2FallbackLpp) && dtpr(cnV2FallbackLpp)
  cnV2FallbackLpp = list("text" "drawing1")
)

unless(boundp('cnV2FallbackLppAlt) && dtpr(cnV2FallbackLppAlt)
  cnV2FallbackLppAlt = list("annotate" "drawing6")
)

unless(boundp('cnV2PreviewFallback)
  cnV2PreviewFallback = nil
)

unless(boundp('cnV2HilightSets) && tablep(cnV2HilightSets)
  cnV2HilightSets = makeTable('cnV2HilightSets nil)
)

unless(boundp('cnV2BBoxTable) && tablep(cnV2BBoxTable)
  cnV2BBoxTable = makeTable('cnV2BBoxTable nil)
)

unless(boundp('cnV2HiddenTechLPs) && tablep(cnV2HiddenTechLPs)
  cnV2HiddenTechLPs = makeTable('cnV2HiddenTechLPs nil)
)

;; ----------------------------------------------------------------------------
;; 2. Fallback Visibility (Zero DB Dirty, Zero DRM Popup, Read-Only Safe)
;; ----------------------------------------------------------------------------

procedure(cnV2RenderFallbackLpp(cv)
  if(isCallable('cnV2ResolveFallbackLpp) then
    cnV2ResolveFallbackLpp(cv)
  else
    let((tf)
      tf = when(cv && isCallable('techGetTechFile) car(errset(techGetTechFile(cv))))
      cond(
        (tf && isCallable('techGetLP) && car(errset(techGetLP(tf cnV2FallbackLpp)))
          cnV2FallbackLpp
        )
        (tf && isCallable('techGetLP) && car(errset(techGetLP(tf cnV2FallbackLppAlt)))
          cnV2FallbackLppAlt
        )
        (t
          list("text" "drawing")
        )
      )
    )
  )
)

; Show or hide ONLY the dedicated fallback LPP (never hides stock text/drawing).
procedure(cnV2SetFallbackVisible(cv visible)
  prog((tf lpp lp key)
    unless(cv && isCallable('techGetTechFile) && isCallable('techGetLP)
      return(nil)
    )
    tf = car(errset(techGetTechFile(cv)))
    unless(tf
      return(nil)
    )
    lpp = cnV2RenderFallbackLpp(cv)
    ; Never hide stock schematic text/drawing!
    when(lpp == list("text" "drawing")
      return(nil)
    )
    lp = car(errset(techGetLP(tf lpp)))
    unless(lp
      return(nil)
    )
    key = sprintf(nil "%L:%s:%s" tf car(lpp) cadr(lpp))
    cnV2HiddenTechLPs[key] = list(tf lpp)
    errset(lp~>visible = (if visible then t else nil))
    return(t)
  )
)

procedure(cnV2RedrawGraphicWindows()
  when(isCallable('hiGraphicMode) && hiGraphicMode() &&
       isCallable('hiGetWindowList) && isCallable('hiRedraw)
    let((w wtype)
      foreach(w hiGetWindowList()
        wtype = when(isCallable('hiGetWidgetType) car(errset(hiGetWidgetType(w))))
        when(wtype == "graphics" || (!isCallable('hiGetWidgetType) && w != car(errset(hiGetCIWindow())))
          errset(hiRedraw(w))
        )
      )
    )
  )
  t
)

procedure(cnV2RestoreAllFallbackVisibility()
  let((k entry tf lpp lp)
    when(tablep(cnV2HiddenTechLPs)
      foreach(k cnV2HiddenTechLPs->?
        entry = cnV2HiddenTechLPs[k]
        when(dtpr(entry) && isCallable('techGetLP)
          tf = car(entry)
          lpp = cadr(entry)
          lp = car(errset(techGetLP(tf lpp)))
          when(lp
            errset(lp~>visible = t)
          )
        )
      )
      cnV2HiddenTechLPs = makeTable('cnV2HiddenTechLPs nil)
    )
    cnV2RedrawGraphicWindows()
    t
  )
)

procedure(cnV2WindowCellView(w)
  let((cv ciw wtype isGfx)
    when(w
      ciw = when(isCallable('hiGetCIWindow) car(errset(hiGetCIWindow())))
      wtype = when(isCallable('hiGetWidgetType) car(errset(hiGetWidgetType(w))))
      isGfx = (w != ciw) && (!isCallable('hiGetWidgetType) || wtype == "graphics")
      when(isGfx
        when(isCallable('geGetWindowCellView)
          cv = car(errset(geGetWindowCellView(w)))
        )
        when(null(cv) && isCallable('geGetEditCellView)
          cv = car(errset(geGetEditCellView(w)))
        )
      )
    )
    cv
  )
)

procedure(cnV2TogglePreview(@optional (win nil))
  let((wins w cv seenCvs)
    cnV2PreviewFallback = !cnV2PreviewFallback
    wins = when(isCallable('hiGetWindowList) car(errset(hiGetWindowList())))
    when(win && !member(win wins)
      wins = cons(win wins)
    )
    seenCvs = makeTable('cnV2SeenCvs nil)
    foreach(w wins
      cv = cnV2WindowCellView(w)
      when(cv && null(seenCvs[cv])
        seenCvs[cv] = t
        errset(cnV2RenderCellView(cv))
      )
      when(cv && isCallable('hiRedraw)
        errset(hiRedraw(w))
      )
    )
    if(cnV2PreviewFallback then
      printf("[cnfont_v2] Fallback Preview ON (showing stock no-SKILL fallback labels).\n")
    else
      printf("[cnfont_v2] Fallback Preview OFF (showing Chinese external-font overlays).\n")
    )
    cnV2PreviewFallback
  )
)

;; Re-render all open schematic/symbol windows immediately (even read-only!) without dirtying DB.
procedure(cnV2RefreshAllOpenWindows(@optional (allowIpc t))
  let((wins w cv seenCvs cnt)
    cnt = 0
    wins = when(isCallable('hiGetWindowList) car(errset(hiGetWindowList())))
    seenCvs = makeTable('cnV2RefSeenCvs nil)
    foreach(w wins
      cv = cnV2WindowCellView(w)
      when(cv
        when(null(seenCvs[cv])
          seenCvs[cv] = t
          if(isCallable('cnV2SyncCellView) then
            errset(cnV2SyncCellView(cv t allowIpc))
          else
            errset(cnV2RenderCellView(cv allowIpc))
          )
        )
        when(isCallable('hiRedraw)
          errset(hiRedraw(w))
        )
        cnt = cnt + 1
      )
    )
    cnt
  )
)

;; ----------------------------------------------------------------------------
;; 3. Color, Justification, Orientation & Transform Helpers
;; ----------------------------------------------------------------------------

procedure(cnV2NormalizeColor(color)
  let((s)
    cond(
      (null(color) s = "white")
      (symbolp(color) s = lowerCase(symbolToString(color)))
      (stringp(color) s = lowerCase(color))
      (t s = "white")
    )
    cond(
      (strncmp(s "green" 5) == 0  "green")
      (strncmp(s "yellow" 6) == 0 "yellow")
      (strncmp(s "cyan" 4) == 0   "cyan")
      (strncmp(s "red" 3) == 0    "red")
      (t                          "white")
    )
  )
)

; Resolve color + style to a valid techfile LPP, returning list(lpp isSolidPacket).
procedure(cnV2ResolveColorLpp(cv style color)
  let((normStyle normColor candidates tf chosen fb lp pkt dr isSolid)
    normStyle = cnV2NormalizeStyle(style)
    normColor = cnV2NormalizeColor(color)
    candidates = case(normColor
      ("green"
        list(list("device" "drawing1") list("annotate" "drawing9") list("hilite" "drawing5"))
      )
      ("yellow"
        list(list("device" "annotate") list("annotate" "drawing4") list("y0" "drawing") list("annotate" "drawing"))
      )
      ("cyan"
        list(list("annotate" "drawing3") list("hilite" "drawing3") list("y1" "drawing"))
      )
      ("red"
        list(list("annotate" "drawing7") list("marker" "error") list("hilite" "drawing1"))
      )
      (t
        if(normStyle == "solid" then
          list(list("text" "drawing2") list("hilite" "drawing") list("device" "drawing1"))
        else
          list(list("hilite" "drawing") list("text" "drawing") list("text" "drawing2"))
        )
      )
    )

    tf = when(cv && isCallable('techGetTechFile) car(errset(techGetTechFile(cv))))
    chosen = nil
    isSolid = nil

    when(tf && isCallable('techGetLP)
      foreach(fb candidates
        when(null(chosen)
          lp = car(errset(techGetLP(tf fb)))
          when(lp
            chosen = fb
            when(isCallable('techGetLPPacketName) && isCallable('drGetPacket)
              pkt = car(errset(techGetLPPacketName(lp)))
              dr = when(stringp(pkt) car(errset(drGetPacket("display" pkt))))
              when(dtpr(dr) && length(dr) >= 7 && nth(6 dr) == "solid"
                isSolid = t
              )
            )
          )
        )
      )
    )

    unless(chosen
      chosen = car(candidates)
      when(chosen == list("text" "drawing2") || chosen == list("device" "drawing1")
        isSolid = t
      )
    )
    list(chosen isSolid)
  )
)

procedure(cnV2NormalizeJustify(justify)
  let((j valid)
    j = justify
    when(symbolp(j) j = get_pname(j))
    valid = list(
      "lowerLeft" "centerLeft" "upperLeft"
      "lowerCenter" "centerCenter" "upperCenter"
      "lowerRight" "centerRight" "upperRight"
    )
    if(stringp(j) && member(j valid) then j else "lowerLeft")
  )
)

procedure(cnV2NormalizeOrient(orient)
  let((o valid)
    o = orient
    when(symbolp(o) o = get_pname(o))
    valid = list("R0" "R90" "R180" "R270" "MX" "MY" "MXR90" "MYR90")
    if(stringp(o) && member(o valid) then o else "R0")
  )
)

procedure(cnV2TransformPt(x y orient)
  case(orient
    ("R0"    list(x y))
    ("R90"   list(-y x))
    ("R180"  list(-x -y))
    ("R270"  list(y -x))
    ("MX"    list(x -y))
    ("MY"    list(-x y))
    ("MXR90" list(y x))
    ("MYR90" list(-y -x))
    (t       list(x y))
  )
)

procedure(cnV2SplitLines(cps)
  let((lines cur cp)
    lines = nil
    cur = nil
    foreach(cp cps
      cond(
        (cp == 13 nil)
        (cp == 10
          lines = cons(reverse(cur) lines)
          cur = nil
        )
        (t
          cur = cons(cp cur)
        )
      )
    )
    lines = cons(reverse(cur) lines)
    reverse(lines)
  )
)

procedure(cnV2DecodeUtf8Safe(input)
  cond(
    (null(input) nil)
    (dtpr(input) input)
    (stringp(input)
      if(isCallable('cnV2Utf8ToCodepoints) then
        cnV2Utf8ToCodepoints(input)
      else
        ; Minimal standalone UTF-8 fallback
        let((len i b1 b2 b3 b4 cp cps)
          len = strlen(input)
          i = 1
          cps = nil
          while(i <= len
            b1 = charToInt(getchar(input i))
            when(b1 < 0 b1 = b1 + 256)
            cond(
              (b1 < 128
                cps = cons(b1 cps)
                i = i + 1
              )
              (b1 >= 194 && b1 <= 223 && i + 1 <= len
                b2 = charToInt(getchar(input i + 1))
                when(b2 < 0 b2 = b2 + 256)
                if(b2 >= 128 && b2 <= 191 then
                  cps = cons(leftshift(band(b1 31) 6) + band(b2 63) cps)
                  i = i + 2
                else
                  cps = cons(65533 cps)
                  i = i + 1
                )
              )
              (b1 >= 224 && b1 <= 239 && i + 2 <= len
                b2 = charToInt(getchar(input i + 1))
                b3 = charToInt(getchar(input i + 2))
                when(b2 < 0 b2 = b2 + 256)
                when(b3 < 0 b3 = b3 + 256)
                if(b2 >= 128 && b2 <= 191 && b3 >= 128 && b3 <= 191 then
                  cp = leftshift(band(b1 15) 12) + leftshift(band(b2 63) 6) + band(b3 63)
                  if(cp >= 2048 && (cp < 55296 || cp > 57343) then
                    cps = cons(cp cps)
                    i = i + 3
                  else
                    cps = cons(65533 cps)
                    i = i + 1
                  )
                else
                  cps = cons(65533 cps)
                  i = i + 1
                )
              )
              (b1 >= 240 && b1 <= 244 && i + 3 <= len
                b2 = charToInt(getchar(input i + 1))
                b3 = charToInt(getchar(input i + 2))
                b4 = charToInt(getchar(input i + 3))
                when(b2 < 0 b2 = b2 + 256)
                when(b3 < 0 b3 = b3 + 256)
                when(b4 < 0 b4 = b4 + 256)
                if(b2 >= 128 && b2 <= 191 && b3 >= 128 && b3 <= 191 && b4 >= 128 && b4 <= 191 then
                  cp = leftshift(band(b1 7) 18) + leftshift(band(b2 63) 12) +
                       leftshift(band(b3 63) 6) + band(b4 63)
                  if(cp >= 65536 && cp <= 1114111 then
                    cps = cons(cp cps)
                    i = i + 4
                  else
                    cps = cons(65533 cps)
                    i = i + 1
                  )
                else
                  cps = cons(65533 cps)
                  i = i + 1
                )
              )
              (t
                cps = cons(65533 cps)
                i = i + 1
              )
            )
          )
          reverse(cps)
        )
      )
    )
    (t nil)
  )
)

;; ----------------------------------------------------------------------------
;; 4. Pure Layout Engine (Stroke Polylines & Solid Boxes -> World Coordinates)
;; ----------------------------------------------------------------------------

; Compute world-space geometry and exact bounding box for one note.
; Returns list(worldBBox primitives) where:
;   - worldBBox: ((minX minY) (maxX maxY))
;   - primitives:
;       for "stroke": list of world polylines (((x0 y0) (x1 y1) ...) ...)
;       for "solid":  list of normalized world boxes ((nx0 ny0 nx1 ny1) ...)
procedure(cnV2LayoutNote(fontKey style cps origin height justify orient lineSpacing @optional (dbu 160.0))
  prog((normStyle meta upm ascent descent lineHeight spaceAdv ckey gtab spGlyph
        ls lineStep scale lines numLines lineIdx lineLayouts lineW lineItems
        penX baseY cp gInfo adv geom pl pt bx0 by0 bx1 by1
        maxLineW minY maxY hasGeom normJust normOrient hAlign shiftX shiftY
        ox oy corners c lx ly tp wx wy bMinX bMinY bMaxX bMaxY
        prims entry lineOffsetX dx dy worldPts p0 p1 nx0 ny0 nx1 ny1 minStep)
    unless(dtpr(cps) && dtpr(origin) && numberp(car(origin)) && numberp(cadr(origin)) &&
           numberp(height) && height > 0
      return(nil)
    )

    normStyle = cnV2NormalizeStyle(style)
    meta = cnV2GetFontMeta(fontKey normStyle)
    upm = float(meta->upm)
    when(upm <= 0.0 upm = 1000.0)
    ascent = float(meta->ascent)
    descent = float(meta->descent)
    lineHeight = float(meta->lineHeight)
    when(lineHeight <= 0.0 lineHeight = upm)
    spaceAdv = float(meta->spaceAdv)
    when(spaceAdv <= 0.0 spaceAdv = upm * 0.5)

    ckey = cnV2CacheKey(fontKey normStyle)
    gtab = cnV2GlyphCache[ckey]
    spGlyph = when(tablep(gtab) gtab[32])
    when(dtpr(spGlyph) && numberp(car(spGlyph)) && car(spGlyph) > 0
      spaceAdv = float(car(spGlyph))
    )

    ls = if(numberp(lineSpacing) && lineSpacing > 0 then float(lineSpacing) else 1.25)
    lineStep = lineHeight * ls
    scale = float(height) / upm

    lines = cnV2SplitLines(cps)
    numLines = length(lines)
    when(numLines == 0
      return(nil)
    )

    maxLineW = 0.0
    minY = -(numLines - 1) * lineStep + descent
    maxY = ascent
    hasGeom = nil
    lineLayouts = nil
    lineIdx = 0

    ; Pass 1: lay out each line in em-space and compute exact overall bbox.
    foreach(lineCps lines
      penX = 0.0
      baseY = -lineIdx * lineStep
      lineW = 0.0
      lineItems = nil

      foreach(cp lineCps
        cond(
          (cp == 32
            penX = penX + spaceAdv
            when(penX > lineW lineW = penX)
          )
          (cp == 9
            penX = penX + 4.0 * spaceAdv
            when(penX > lineW lineW = penX)
          )
          (t
            gInfo = cnV2GetGlyph(fontKey normStyle cp)
            adv = float(car(gInfo))
            geom = cadr(gInfo)
            when(dtpr(geom)
              hasGeom = t
              lineItems = cons(list(penX baseY geom) lineItems)
              if(normStyle == "solid" then
                foreach(bx geom
                  when(dtpr(bx) && length(bx) >= 4
                    bx1 = penX + float(nth(2 bx))
                    by0 = baseY + float(nth(1 bx))
                    by1 = baseY + float(nth(3 bx))
                    when(bx1 > lineW lineW = bx1)
                    when(by0 < minY minY = by0)
                    when(by1 > maxY maxY = by1)
                  )
                )
              else
                foreach(pl geom
                  foreach(pt pl
                    when(dtpr(pt)
                      bx1 = penX + float(car(pt))
                      by0 = baseY + float(cadr(pt))
                      when(bx1 > lineW lineW = bx1)
                      when(by0 < minY minY = by0)
                      when(by0 > maxY maxY = by0)
                    )
                  )
                )
              )
            )
            penX = penX + adv
            when(penX > lineW lineW = penX)
          )
        )
      )

      when(lineW > maxLineW
        maxLineW = lineW
      )
      lineLayouts = cons(list(lineW reverse(lineItems)) lineLayouts)
      lineIdx = lineIdx + 1
    )

    unless(hasGeom
      return(nil)
    )
    lineLayouts = reverse(lineLayouts)

    ; Justification offsets in em-space from overall bbox (0, minY)..(maxLineW, maxY).
    normJust = cnV2NormalizeJustify(justify)
    normOrient = cnV2NormalizeOrient(orient)

    case(normJust
      (("lowerLeft" "centerLeft" "upperLeft")
        hAlign = 'left
        shiftX = 0.0
      )
      (("lowerCenter" "centerCenter" "upperCenter")
        hAlign = 'center
        shiftX = -maxLineW / 2.0
      )
      (("lowerRight" "centerRight" "upperRight")
        hAlign = 'right
        shiftX = -maxLineW
      )
      (t
        hAlign = 'left
        shiftX = 0.0
      )
    )

    case(normJust
      (("lowerLeft" "lowerCenter" "lowerRight")
        shiftY = -minY
      )
      (("centerLeft" "centerCenter" "centerRight")
        shiftY = -(minY + maxY) / 2.0
      )
      (("upperLeft" "upperCenter" "upperRight")
        shiftY = -maxY
      )
      (t
        shiftY = -minY
      )
    )

    ox = float(car(origin))
    oy = float(cadr(origin))

    ; Transform 4 corners of overall bbox -> world-space bounding box for hit-testing.
    corners = list(
      list(shiftX            minY + shiftY)
      list(shiftX + maxLineW minY + shiftY)
      list(shiftX + maxLineW maxY + shiftY)
      list(shiftX            maxY + shiftY)
    )
    bMinX = nil bMinY = nil bMaxX = nil bMaxY = nil
    foreach(c corners
      tp = cnV2TransformPt(car(c) * scale cadr(c) * scale normOrient)
      wx = ox + car(tp)
      wy = oy + cadr(tp)
      if(null(bMinX) then
        bMinX = wx bMaxX = wx bMinY = wy bMaxY = wy
      else
        when(wx < bMinX bMinX = wx)
        when(wx > bMaxX bMaxX = wx)
        when(wy < bMinY bMinY = wy)
        when(wy > bMaxY bMaxY = wy)
      )
    )

    minStep = if(numberp(dbu) && dbu > 0 then 1.0 / float(dbu) else 0.00625)
    prims = nil

    ; Pass 2: transform glyph primitives into world space.
    foreach(entry lineLayouts
      lineW = car(entry)
      lineItems = cadr(entry)
      lineOffsetX = case(hAlign
        ('center (maxLineW - lineW) / 2.0)
        ('right  maxLineW - lineW)
        (t       0.0)
      )
      foreach(item lineItems
        dx = nth(0 item) + lineOffsetX + shiftX
        dy = nth(1 item) + shiftY
        geom = nth(2 item)
        if(normStyle == "solid" then
          foreach(bx geom
            when(dtpr(bx) && length(bx) >= 4
              p0 = cnV2TransformPt((float(nth(0 bx)) + dx) * scale (float(nth(1 bx)) + dy) * scale normOrient)
              p1 = cnV2TransformPt((float(nth(2 bx)) + dx) * scale (float(nth(3 bx)) + dy) * scale normOrient)
              nx0 = ox + min(car(p0) car(p1))
              ny0 = oy + min(cadr(p0) cadr(p1))
              nx1 = ox + max(car(p0) car(p1))
              ny1 = oy + max(cadr(p0) cadr(p1))
              ; Guard 1-DBU minimum width/height so thin solid strokes never vanish at low height
              when(abs(nx1 - nx0) < minStep
                nx1 = nx0 + minStep
              )
              when(abs(ny1 - ny0) < minStep
                ny1 = ny0 + minStep
              )
              prims = cons(list(nx0 ny0 nx1 ny1) prims)
            )
          )
        else
          foreach(pl geom
            worldPts = nil
            foreach(pt pl
              when(dtpr(pt)
                tp = cnV2TransformPt((float(car(pt)) + dx) * scale (float(cadr(pt)) + dy) * scale normOrient)
                worldPts = cons(list(ox + car(tp) oy + cadr(tp)) worldPts)
              )
            )
            worldPts = reverse(worldPts)
            when(length(worldPts) >= 2
              prims = cons(worldPts prims)
            )
          )
        )
      )
    )

    return(list(list(list(bMinX bMinY) list(bMaxX bMaxY)) reverse(prims)))
  )
)

;; ----------------------------------------------------------------------------
;; 5. CellView Hilight Rendering & Cleanup
;; ----------------------------------------------------------------------------

procedure(cnV2IsV2LabelSafe(obj)
  if(isCallable('cnV2IsV2Label) then
    cnV2IsV2Label(obj)
  else
    let((p)
      when(obj && isCallable('dbobjectp) && dbobjectp(obj) &&
           car(errset(obj~>objType)) == "label" && isCallable('dbGetPropByName)
        p = car(errset(dbGetPropByName(obj "cnV2Magic")))
        p && p~>value == "cnfont_v2"
      )
    )
  )
)

;; Compute tight DBU-snapped padded bounding box ((minX minY) (maxX maxY)) for a note
;; using exact cnV2LayoutNote geometry + padding max(0.20*height, 2.0/dbu).
procedure(cnV2ResolveNativeSlot(fontKey style)
  if(isCallable('cnV2NativeFontSlotForKey) then
    car(errset(cnV2NativeFontSlotForKey(fontKey style)))
  else
    if(cnV2NormalizeStyle(style) == "solid" then "roman" else "stick")
  )
)

procedure(cnV2MeasureNativeLabelBBox(target props @optional (oaSlot nil))
  prog((cv oldTxt oldFont oldH oldOver oldXy oldJust oldOrient oaFont bb p0 p1 w h)
    unless(target && dtpr(props) && stringp(props->text) && strlen(props->text) > 0
      return(nil)
    )
    cv = car(errset(target~>cellView))
    when(cv && car(errset(cv~>mode)) == "r"
      return(nil)
    )
    oaFont = if(stringp(oaSlot) && strlen(oaSlot) > 0 then
               oaSlot
             else
               cnV2ResolveNativeSlot(props->font props->style)
             )
    unless(stringp(oaFont) && strlen(oaFont) > 0
      return(nil)
    )
    oldTxt = car(errset(target~>theLabel))
    oldFont = car(errset(target~>font))
    oldH = car(errset(target~>height))
    oldOver = car(errset(target~>isOverbar))
    oldXy = car(errset(target~>xy))
    oldJust = car(errset(target~>justify))
    oldOrient = car(errset(target~>orient))
    when(dtpr(props->xy) errset(target~>xy = props->xy))
    when(stringp(props->justify) errset(target~>justify = cnV2NormalizeJustify(props->justify)))
    when(stringp(props->orient) errset(target~>orient = cnV2NormalizeOrient(props->orient)))
    errset(target~>theLabel = props->text)
    errset(target~>font = oaFont)
    errset(target~>height = float(props->height))
    errset(target~>isOverbar = nil)
    bb = car(errset(target~>bBox))
    ; Restore original fallback label attributes cleanly
    when(dtpr(oldXy) errset(target~>xy = oldXy))
    when(stringp(oldJust) errset(target~>justify = oldJust))
    when(stringp(oldOrient) errset(target~>orient = oldOrient))
    when(stringp(oldTxt) errset(target~>theLabel = oldTxt))
    when(stringp(oldFont) errset(target~>font = oldFont))
    when(numberp(oldH) && oldH > 0.0 errset(target~>height = oldH))
    errset(target~>isOverbar = oldOver)
    when(dtpr(bb) && length(bb) == 2 && dtpr(car(bb)) && dtpr(cadr(bb))
      p0 = car(bb) p1 = cadr(bb)
      w = abs(float(car(p1)) - float(car(p0)))
      h = abs(float(cadr(p1)) - float(cadr(p0)))
      when(w > 1e-4 && h > 1e-4
        return(list(
          list(min(float(car(p0)) float(car(p1))) min(float(cadr(p0)) float(cadr(p1))))
          list(max(float(car(p0)) float(car(p1))) max(float(cadr(p0)) float(cadr(p1))))
        ))
      )
    )
    return(nil)
  )
)

procedure(cnV2ComputeNoteBBox(cv lbl @optional (allowIpc t))
  prog((target props dbu height fontKey style cps layout wb p0 p1 pad x0 y0 x1 y1 ox oy eff oaSlot)
    target = if(isCallable('cnV2ResolveNoteLabel) then cnV2ResolveNoteLabel(lbl) else lbl)
    unless(target
      return(nil)
    )
    props = cnV2ReadNotePropsSafe(target)
    unless(props && dtpr(props->xy)
      return(nil)
    )
    dbu = when(cv car(errset(cv~>DBUPerUU)))
    unless(numberp(dbu) && dbu > 0 dbu = 160.0)
    dbu = float(dbu)
    height = if(numberp(props->height) && props->height > 0 then float(props->height) else 0.1)
    pad = max(0.20 * height 2.0 / dbu)

    eff = if(isCallable('cnV2ResolveEngine) then cnV2ResolveEngine(cnV2RenderEngine) else 'overlay)
    wb = nil
    ; On IC25.1+ Native TrueType mode, measure exact per-font FreeType bbox directly in ~0.05ms
    ; when the note's font resolves to a mapped OA slot (else fall back to vector bbox for hybrid fonts!).
    when(eff == 'native
      oaSlot = cnV2ResolveNativeSlot(props->font props->style)
      when(stringp(oaSlot)
        wb = cnV2MeasureNativeLabelBBox(target props oaSlot)
      )
    )
    unless(dtpr(wb)
      when(null(cnV2ListFonts())
        cnV2InitDefaultFonts()
      )
      fontKey = cnV2ResolveRegisteredFont(props->font)
      style = cnV2NormalizeStyle(props->style)
      cps = cnV2DecodeUtf8Safe(props->text)
      when(dtpr(cps)
        cnV2FetchGlyphs(fontKey style cps allowIpc)
        layout = cnV2LayoutNote(fontKey style cps props->xy height props->justify props->orient props->lineSpacing dbu)
        when(dtpr(layout) && dtpr(car(layout))
          wb = car(layout)
        )
      )
    )

    if(dtpr(wb) then
      p0 = car(wb)
      p1 = cadr(wb)
      x0 = round((float(car(p0)) - pad) * dbu) / dbu
      y0 = round((float(cadr(p0)) - pad) * dbu) / dbu
      x1 = round((float(car(p1)) + pad) * dbu) / dbu
      y1 = round((float(cadr(p1)) + pad) * dbu) / dbu
    else
      ox = float(car(props->xy))
      oy = float(cadr(props->xy))
      x0 = round((ox - pad) * dbu) / dbu
      y0 = round((oy - pad) * dbu) / dbu
      x1 = round((ox + height + pad) * dbu) / dbu
      y1 = round((oy + height + pad) * dbu) / dbu
    )
    when(x1 <= x0 x1 = x0 + 2.0 / dbu)
    when(y1 <= y0 y1 = y0 + 2.0 / dbu)
    return(list(list(x0 y0) list(x1 y1)))
  )
)

procedure(cnV2ReadNotePropsSafe(lbl)
  if(isCallable('cnV2ReadNoteProps) then
    cnV2ReadNoteProps(lbl)
  else
    let((gp)
      gp = lambda((nm def)
        let((p)
          p = when(isCallable('dbGetPropByName) car(errset(dbGetPropByName(lbl nm))))
          if(p then p~>value else def)
        )
      )
      list(nil
        'isV2 t
        'text funcall(gp "cnV2Text" "")
        'font funcall(gp "cnV2Font" "sarasa-regular")
        'style funcall(gp "cnV2Style" "stroke")
        'color funcall(gp "cnV2Color" "white")
        'backend funcall(gp "cnV2Backend" "overlay")
        'height let((ph) ph = funcall(gp "cnV2Height" nil) if(numberp(ph) && ph > 0.0 then float(ph) else if(numberp(lbl~>height) && lbl~>height > 0.0 then float(lbl~>height) else 0.1)))
        'justify (if stringp(lbl~>justify) then lbl~>justify else funcall(gp "cnV2Justify" "lowerLeft"))
        'orient (if stringp(lbl~>orient) then lbl~>orient else funcall(gp "cnV2Orient" "R0"))
        'lineSpacing funcall(gp "cnV2LineSpacing" 1.25)
        'xy lbl~>xy
      )
    )
  )
)

procedure(cnV2ResolveRegisteredFont(fontKey)
  let((avail)
    cond(
      (stringp(fontKey) && cnV2Fonts[fontKey] fontKey)
      (cnV2Fonts["sarasa-regular"] "sarasa-regular")
      (t
        avail = cnV2ListFonts()
        if(dtpr(avail) then car(avail) else "sarasa-regular")
      )
    )
  )
)

procedure(cnV2ClearCellView(cv)
  let((sets hs isValid)
    when(cv && tablep(cnV2HilightSets)
      sets = cnV2HilightSets[cv]
      foreach(hs sets
        when(hs && isCallable('geDeleteHilightSet)
          isValid = if(isCallable('geIsValidHilightSet) then
                      car(errset(geIsValidHilightSet(hs)))
                    else
                      car(errset(hs~>cellView))
                    )
          when(isValid
            errset(geDeleteHilightSet(hs))
          )
        )
      )
      remove(cv cnV2HilightSets)
    )
    when(cv && tablep(cnV2BBoxTable)
      remove(cv cnV2BBoxTable)
    )
    t
  )
)

procedure(cnV2EmitPrimitives(hs style isSolidPkt dbu prims)
  let((pl bx nx0 ny0 nx1 ny1 step y)
    if(style == "solid" then
      step = if(numberp(dbu) && dbu > 0 then 1.0 / float(dbu) else 0.00625)
      foreach(bx prims
        nx0 = nth(0 bx) ny0 = nth(1 bx) nx1 = nth(2 bx) ny1 = nth(3 bx)
        errset(geAddHilightPolygon(hs list(
          list(nx0 ny0) list(nx1 ny0) list(nx1 ny1) list(nx0 ny1)
        )))
        ; If color packet is outline-only (e.g. yellow/cyan/red), add interior 1-DBU
        ; horizontal fill lines so solid style renders visually solid without DRM edits.
        when(!isSolidPkt && (ny1 - ny0) > step * 1.5 && isCallable('geAddHilightLine)
          y = ny0 + step
          while(y < ny1 - step * 0.25
            errset(geAddHilightLine(hs list(list(nx0 y) list(nx1 y))))
            y = y + step
          )
        )
      )
    else
      foreach(pl prims
        errset(geAddHilightPath(hs pl 0))
      )
    )
  )
)

; Unified Automatic Compatibility Layer Renderer:
; Scans cv~>shapes for cnV2 notes, syncs fallback LPP visibility, and automatically
; draws every note via:
;   - IC25.1+ Native TrueType: geAddHilightLabel(hs xy text just orient oaFont h nil nil)
;   - Pre-IC25.1 Vector Overlay: geAddHilightPath (stroke) / geAddHilightPolygon (solid)
; Works identically on both editable ("a") and read-only ("r") schematics with ZERO DB mutation!
procedure(cnV2RenderCellView(cv @optional (allowIpc t))
  prog((dbu effEngine notes overlayNotes s props fontKey style color cps
        batchTable bkey entry batchMeta
        hsByKey hsList bboxes rendered
        resLpp lpp isSolidPkt hsKey hs layout wb prims
        oaSlot normJust normOrient hVal boxRect isLegacyNative)
    unless(cv && isCallable('dbobjectp) && dbobjectp(cv)
      return(0)
    )

    ; Always clear stale hilights first and sync fallback LPP visibility.
    cnV2ClearCellView(cv)
    cnV2SetFallbackVisible(cv cnV2PreviewFallback)

    ; Scan cv~>shapes for v2 labels (one per note, avoiding double-counting bboxRects).
    notes = nil
    foreach(s car(errset(cv~>shapes))
      when(cnV2IsV2LabelSafe(s)
        props = cnV2ReadNotePropsSafe(s)
        when(props
          notes = cons(list(s props) notes)
        )
      )
    )
    notes = reverse(notes)
    unless(notes
      return(0)
    )

    ; In Fallback Preview mode: keep overlays off, still populate bboxes for hit-testing.
    when(cnV2PreviewFallback
      bboxes = nil
      foreach(entry notes
        s = car(entry)
        boxRect = when(isCallable('cnV2ResolveNoteBoxRect) cnV2ResolveNoteBoxRect(s))
        wb = if(boxRect then car(errset(boxRect~>bBox)) else car(errset(s~>bBox)))
        when(dtpr(wb)
          bboxes = cons(list(s wb) bboxes)
        )
      )
      cnV2BBoxTable[cv] = reverse(bboxes)
      return(0)
    )

    unless(isCallable('geCreateHilightSet)
      return(0)
    )

    effEngine = if(isCallable('cnV2ResolveEngine) then cnV2ResolveEngine(cnV2RenderEngine) else 'overlay)
    hsByKey = makeTable('cnV2HsByKey nil)
    hsList = nil
    bboxes = nil
    rendered = 0
    overlayNotes = nil

    ;; ------------------------------------------------------------------------
    ;; PATH A: IC25.1+ Native Anti-Aliased TrueType via geAddHilightLabel
    ;;         (multi-slot per-font OA mapping, zero DB mutation, RO-safe;
    ;;          any unmapped custom .ttf seamlessly queues for per-note hybrid
    ;;          Vector Overlay below!)
    ;; ------------------------------------------------------------------------
    if(effEngine == 'native && isCallable('geAddHilightLabel) then
      foreach(entry notes
        s = car(entry)
        props = cadr(entry)
        boxRect = when(isCallable('cnV2ResolveNoteBoxRect) cnV2ResolveNoteBoxRect(s))
        isLegacyNative = and(null(boxRect) props->backend == "native" car(errset(s~>lpp)) == list("text" "drawing"))
        if(isLegacyNative then
          ; Older standalone OA native label on text/drawing already renders natively.
          wb = car(errset(s~>bBox))
          when(dtpr(wb)
            bboxes = cons(list(s wb) bboxes)
          )
        else
          oaSlot = cnV2ResolveNativeSlot(props->font props->style)
          if(stringp(oaSlot) && strlen(oaSlot) > 0 then
            when(stringp(props->text) && strlen(props->text) > 0 && dtpr(props->xy)
              color = cnV2NormalizeColor(props->color)
              normJust = cnV2NormalizeJustify(props->justify)
              normOrient = cnV2NormalizeOrient(props->orient)
              hVal = if(numberp(props->height) && props->height > 0 then float(props->height) else 0.1)

              ; Use outline/hilite color LPP for crisp text labels (white=hilite/drawing, yellow=device/annotate, etc.)
              resLpp = cnV2ResolveColorLpp(cv "stroke" color)
              lpp = car(resLpp)
              hsKey = sprintf(nil "%s:%s" car(lpp) cadr(lpp))
              hs = hsByKey[hsKey]
              unless(hs
                hs = car(errset(geCreateHilightSet(cv lpp nil)))
                when(hs
                  hs~>enable = t
                  hsByKey[hsKey] = hs
                  hsList = cons(hs hsList)
                )
              )
              when(hs
                ; Exact 9-arg signature: 8th g_draftingP=nil (all orientations), 9th g_overBar=nil (literal '_')
                errset(geAddHilightLabel(hs props->xy props->text normJust normOrient oaSlot hVal nil nil))
                wb = if(boxRect then car(errset(boxRect~>bBox)) else car(errset(s~>bBox)))
                when(dtpr(wb)
                  bboxes = cons(list(s wb) bboxes)
                )
                rendered = rendered + 1
              )
            )
          else
            ; Unmapped custom .ttf -> seamless per-note Vector Overlay hybrid fallback!
            overlayNotes = cons(entry overlayNotes)
          )
        )
      )
      overlayNotes = reverse(overlayNotes)
    else
      overlayNotes = notes
    )

    ;; ------------------------------------------------------------------------
    ;; PATH B: Pre-IC25.1 External TTF Vector Overlay (or per-note hybrid fallback)
    ;; ------------------------------------------------------------------------
    when(dtpr(overlayNotes)
      when(null(cnV2ListFonts())
        cnV2InitDefaultFonts()
      )
      dbu = car(errset(cv~>DBUPerUU))
      unless(numberp(dbu) && dbu > 0 dbu = 160.0)

      ; Pass A: batch all codepoints across overlayNotes per (fontKey, style)
      batchTable = makeTable('cnV2BatchCps nil)
      batchMeta = makeTable('cnV2BatchMeta nil)
      foreach(entry overlayNotes
        props = cadr(entry)
        fontKey = cnV2ResolveRegisteredFont(props->font)
        style = cnV2NormalizeStyle(props->style)
        cps = cnV2DecodeUtf8Safe(props->text)
        bkey = sprintf(nil "%s|%s" fontKey style)
        batchMeta[bkey] = list(fontKey style)
        foreach(cp cps
          unless(cp == 10 || cp == 13 || cp == 32 || cp == 9
            batchTable[bkey] = cons(cp batchTable[bkey])
          )
        )
      )
      foreach(bkey batchTable->?
        when(dtpr(batchTable[bkey]) && dtpr(batchMeta[bkey])
          cnV2FetchGlyphs(car(batchMeta[bkey]) cadr(batchMeta[bkey]) batchTable[bkey] allowIpc)
        )
      )

      ; Pass B: layout & emit hilight primitives per note, reusing hilight sets by color/style LPP
      foreach(entry overlayNotes
        s = car(entry)
        props = cadr(entry)
        fontKey = cnV2ResolveRegisteredFont(props->font)
        style = cnV2NormalizeStyle(props->style)
        color = cnV2NormalizeColor(props->color)
        cps = cnV2DecodeUtf8Safe(props->text)
        when(dtpr(cps) && dtpr(props->xy)
          layout = cnV2LayoutNote(fontKey style cps props->xy props->height props->justify props->orient props->lineSpacing dbu)
          when(dtpr(layout)
            wb = car(layout)
            prims = cadr(layout)
            resLpp = cnV2ResolveColorLpp(cv style color)
            lpp = car(resLpp)
            isSolidPkt = cadr(resLpp)
            hsKey = sprintf(nil "%s:%s" car(lpp) cadr(lpp))
            hs = hsByKey[hsKey]
            unless(hs
              hs = car(errset(geCreateHilightSet(cv lpp nil)))
              when(hs
                hs~>enable = t
                hsByKey[hsKey] = hs
                hsList = cons(hs hsList)
              )
            )
            when(hs
              cnV2EmitPrimitives(hs style isSolidPkt dbu prims)
              when(dtpr(wb)
                bboxes = cons(list(s wb) bboxes)
              )
              rendered = rendered + 1
            )
          )
        )
      )
    )

    cnV2HilightSets[cv] = reverse(hsList)
    cnV2BBoxTable[cv] = reverse(bboxes)
    return(rendered)
  )
)

;; ----------------------------------------------------------------------------
;; 6. Live Yellow Placement Ghost Preview Helpers (Zero DB Mutation, O(1) Tick)
;; ----------------------------------------------------------------------------

; Precompute placement preview data ONCE before enterPoint starts so every
; 100ms cursor-move tick is pure O(1) translation with zero IPC and zero DB edits.
procedure(cnV2PrepareGhostData(cv spec)
  prog((txt fontKey style hVal normJust normOrient ls dbu eff oaSlot
        cps layout prims mode)
    unless(dtpr(spec)
      return(nil)
    )
    txt = if(stringp(spec->text) then spec->text else "")
    unless(strlen(txt) > 0
      return(nil)
    )
    fontKey = if(stringp(spec->font) && strlen(spec->font) > 0 then spec->font else "sarasa-regular")
    style = cnV2NormalizeStyle(spec->style)
    hVal = if(numberp(spec->height) && spec->height > 0 then float(spec->height) else 0.1)
    normJust = cnV2NormalizeJustify(spec->justify)
    normOrient = cnV2NormalizeOrient(spec->orient)
    ls = if(numberp(spec->lineSpacing) && spec->lineSpacing > 0 then float(spec->lineSpacing) else 1.25)

    dbu = when(cv car(errset(cv~>DBUPerUU)))
    unless(numberp(dbu) && dbu > 0 dbu = 160.0)
    dbu = float(dbu)

    eff = if(isCallable('cnV2ResolveEngine) then cnV2ResolveEngine(cnV2RenderEngine) else 'overlay)
    oaSlot = when(eff == 'native && isCallable('geAddHilightLabel)
               cnV2ResolveNativeSlot(fontKey style)
             )

    if(stringp(oaSlot) && strlen(oaSlot) > 0 then
      mode = 'native
      prims = nil
    else
      mode = 'overlay
      when(null(cnV2ListFonts())
        cnV2InitDefaultFonts()
      )
      fontKey = cnV2ResolveRegisteredFont(fontKey)
      cps = cnV2DecodeUtf8Safe(txt)
      prims = nil
      when(dtpr(cps)
        cnV2FetchGlyphs(fontKey style cps t)
        layout = cnV2LayoutNote(fontKey style cps list(0.0 0.0) hVal normJust normOrient ls dbu)
        when(dtpr(layout)
          prims = cadr(layout)
        )
      )
    )

    return(list(nil
      'mode mode
      'text txt
      'font fontKey
      'style style
      'height hVal
      'justify normJust
      'orient normOrient
      'oaSlot oaSlot
      'dbu dbu
      'prims prims
      'lastObjs nil
    ))
  )
)

; Draw ONLY crisp yellow Chinese text preview at pt on hs (NO rectangle border!).
; Deletes any previously drawn ghost objects first; returns list of newly created hilight objects.
procedure(cnV2RenderGhostAt(hs cv ghostData pt @optional (prevObjs nil))
  prog((toDel o dbu px py newObjs obj bx x0 y0 x1 y1 pl spts p)
    unless(hs && dtpr(ghostData) && dtpr(pt) && numberp(car(pt)) && numberp(cadr(pt))
      return(nil)
    )
    when(isCallable('geIsValidHilightSet) && !car(errset(geIsValidHilightSet(hs)))
      return(nil)
    )

    ; Clean previous ghost objects from hs (accepts explicit prevObjs or internally tracked lastObjs)
    toDel = if(dtpr(prevObjs) then prevObjs else ghostData->lastObjs)
    when(dtpr(toDel) && isCallable('geDeleteHilightObject)
      foreach(o toDel
        when(o
          errset(geDeleteHilightObject(o))
        )
      )
    )
    putprop(ghostData nil 'lastObjs)

    dbu = if(numberp(ghostData->dbu) && ghostData->dbu > 0 then float(ghostData->dbu) else 160.0)
    px = round(float(car(pt)) * dbu) / dbu
    py = round(float(cadr(pt)) * dbu) / dbu
    newObjs = nil

    if(ghostData->mode == 'native && isCallable('geAddHilightLabel) && stringp(ghostData->oaSlot) then
      obj = car(errset(geAddHilightLabel(
        hs
        list(px py)
        ghostData->text
        ghostData->justify
        ghostData->orient
        ghostData->oaSlot
        ghostData->height
        nil
        nil
      )))
      when(obj
        newObjs = cons(obj newObjs)
      )
    else
      if(ghostData->style == "solid" then
        foreach(bx ghostData->prims
          x0 = px + nth(0 bx)
          y0 = py + nth(1 bx)
          x1 = px + nth(2 bx)
          y1 = py + nth(3 bx)
          obj = car(errset(geAddHilightPolygon(hs list(
            list(x0 y0) list(x1 y0) list(x1 y1) list(x0 y1)
          ))))
          when(obj
            newObjs = cons(obj newObjs)
          )
        )
      else
        foreach(pl ghostData->prims
          spts = nil
          foreach(p pl
            spts = cons(list(px + car(p) py + cadr(p)) spts)
          )
          spts = reverse(spts)
          when(length(spts) >= 2
            obj = car(errset(geAddHilightPath(hs spts 0)))
            when(obj
              newObjs = cons(obj newObjs)
            )
          )
        )
      )
    )

    newObjs = reverse(newObjs)
    putprop(ghostData newObjs 'lastObjs)
    return(newObjs)
  )
)
