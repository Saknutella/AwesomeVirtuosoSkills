;; ============================================================================
;; Property+ - Seamless In-Place geQuerySelSet() Bridge for Virtuoso 'q'
;; ============================================================================
;; Embeds Cadence Virtuoso's hidden raw property editor (geQuerySelSet()) right
;; inside the standard Schematic / Symbol Edit Object Properties ('q') dialog
;; with one-click bidirectional in-place switching, unified state sync, and
;; homogeneous multi-select batch apply synced with Standard Q's 'Apply To'.
;;
;; Use cases:
;;   - Remap label / note / shape colors via layer-purpose pair (LPP) --
;;     individually or in batch across multiple selected objects of the same type
;;   - Edit hidden low-level attributes (orient, xy, mag, labelType, bBox,
;;     purpose, status, raw DB properties) on labels, instances, wires, pins,
;;     shapes, symbols, Edit-In-Place sub-cells, and CellViews (empty sel)
;;   - Switch freely between Standard Q and Property+ in-place with zero drift
;;
;; Compatible with Cadence Virtuoso IC6.1+ / IC23.1 / IC25.1+ / IC26.1.
;; Standalone-loadable OR unified under AwesomeVirtuosoSkills/loader.il.
;;
;; Load:      load("/path/to/property_plus.il")
;; Uninstall: propPlusUninstall()
;; ============================================================================

;; ----------------------------------------------------------------------------
;; 1. Reload-safe Configuration & Global State
;; ----------------------------------------------------------------------------

unless(boundp('propPlusAutoSync)
  propPlusAutoSync = t
)

unless(boundp('propPlusDefaultMode)
  ;; "standard" = 'q' opens regular Edit Object Properties with Property+ button
  ;; "property_plus" = 'q' opens Property+ (geQuerySelSet) directly with Standard Q button
  propPlusDefaultMode = "standard"
)

unless(boundp('propPlusAutoReflow)
  ;; t = dynamically stretch legacy 2D schObjPropForm fields/frames when widened
  propPlusAutoReflow = t
)

unless(boundp('propPlusState) && listp(propPlusState)
  propPlusState = list(nil
    'installed          nil
    'useAvsMenu         nil
    'useAvsQ            nil
    'switching          nil
    'schBtnMode         nil
    'schMapHooked       nil
    'origSchMapCB       nil
    'pendingToPe        nil
    'pendingToSch       nil
    'peMeta             nil
    'triggersSaved      nil
    'origMenuTrigs      nil
    'bindkeysSaved      nil
    'origBindKeys       nil
    'reflowTimerActive  nil
    'reflowLastFields   nil
    'reflowLastObjId    nil
    'reflowBaseW        nil
    'reflowBaseMap      nil
    'reflowFldMap       nil
    'reflowPlan         nil
    'reflowLastDelta    0
    'reflowSeenW        nil
    'reflowFastTicks    0
  )
)

unless(tablep(propPlusState->peMeta)
  propPlusState->peMeta = makeTable('propPlusPeMeta nil)
)

;; ----------------------------------------------------------------------------
;; 2. Pure SKILL Utilities (Headless-Safe, IC6.1+ Compatible)
;; ----------------------------------------------------------------------------

procedure(propPlusTrim(s)
  let((res len i j)
    if(!stringp(s) then
      ""
    else
      res = s
      len = strlen(res)
      i = 1
      while(i <= len && member(substring(res i 1) '(" " "\t" "\n" "\r"))
        i = i + 1
      )
      j = len
      while(j >= i && member(substring(res j 1) '(" " "\t" "\n" "\r"))
        j = j - 1
      )
      if(i > j then "" else substring(res i j - i + 1))
    )
  )
)

procedure(propPlusIdx(item lst)
  let((m)
    when((m = member(item lst))
      length(lst) - length(m)
    )
  )
)

procedure(propPlusUiReadyP()
  and(
    isCallable('hiGraphicMode)
    car(errset(hiGraphicMode()))
  )
)

procedure(propPlusValidPos(pos)
  when(listp(pos) && length(pos) >= 2 && numberp(car(pos)) && numberp(cadr(pos))
    list(fix(car(pos)) fix(cadr(pos)))
  )
)

procedure(propPlusIsSchematicWindow(win)
  let((ciw r vt app)
    ciw = if(isCallable('hiGetCIWindow) then car(errset(hiGetCIWindow())) else nil)
    if(!win || !windowp(win) || win == ciw then
      nil
    else
      r = if(isCallable('deGetViewType) then errset(deGetViewType(win)) else nil)
      vt = if(r then car(r) else nil)
      app = if(isCallable('hiGetAppType) then car(errset(hiGetAppType(win))) else nil)
      or(
        member(vt '("schematic" "schematicSymbol" "schematicXL"
                    "artist-schematic" "explorer-schematic" "maestro-schematic"))
        member(app '("Schematics" "Schematics XL" "Schematics_XL" "Symbol" "Symbol XL"))
      )
    )
  )
)

procedure(propPlusActiveWindow()
  let((win)
    win = if(isCallable('hiGetCurrentWindow) then car(errset(hiGetCurrentWindow())) else nil)
    when(win && windowp(win) win)
  )
)

procedure(propPlusIsReadOnlyP(obj cv)
  let((targetCv mode)
    targetCv = cond(
      (dbobjectp(obj) && obj~>objType == "cellView" obj)
      (dbobjectp(obj) && dbobjectp(obj~>cellView) obj~>cellView)
      (dbobjectp(cv) cv)
      (t nil)
    )
    mode = if(dbobjectp(targetCv) then targetCv~>mode else nil)
    mode == "r"
  )
)

procedure(propPlusAllPeFormSyms()
  let((vars syms)
    when(isCallable('listVariables)
      vars = car(errset(listVariables("^_peForm")))
      foreach(v vars
        when(symbolp(v) && boundp(v) && type(symeval(v)) == 'formStruct
          syms = cons(v syms)
        )
      )
    )
    syms
  )
)

procedure(propPlusDisplayedPeFormSyms()
  setof(sym propPlusAllPeFormSyms()
    car(errset(hiIsFormDisplayed(symeval(sym))))
  )
)

;; Normalize a field value into a stable comparable key (handles hiLayerField lists)
procedure(propPlusNormFieldVal(val)
  cond(
    (listp(val) && length(val) >= 4 && stringp(cadddr(val))
      cadddr(val)
    )
    (t val)
  )
)

;; ----------------------------------------------------------------------------
;; 3. Homogeneous Object Classification & Batch Diff Propagation
;; ----------------------------------------------------------------------------

;; Classify an OpenAccess object into a strict semantic kind so batch apply
;; ONLY activates when EVERY selected object is of the exact same kind.
;; Distinguishes: pin vs inst, wireLabel vs label, wire vs line, and each shape type.
procedure(propPlusObjectKind(obj)
  let((ot)
    when(dbobjectp(obj)
      ot = obj~>objType
      cond(
        (ot == "cellView" 'cellView)
        (ot == "inst"
          if(obj~>pin != nil then 'pin else 'inst)
        )
        (ot == "label"
          if(dbobjectp(obj~>net) || obj~>layerName == "wire" ||
             (dbobjectp(obj~>parent) && (dbobjectp(obj~>parent~>net) || obj~>parent~>layerName == "wire")) then
            'wireLabel
          else
            'label
          )
        )
        (ot == "line"
          if(dbobjectp(obj~>net) || obj~>layerName == "wire" then 'wire else 'line)
        )
        (stringp(ot) && strlen(ot) > 0
          stringToSymbol(ot)
        )
        (t nil)
      )
    )
  )
)

;; Return the list of selected objects ONLY when >= 2 objects are selected,
;; the cellview is writable, and EVERY object in the selection has the exact
;; same propPlusObjectKind as targetObj. Returns nil for single or mixed selections.
procedure(propPlusHomogeneousTargets(sel targetObj)
  prog((cv k0 uniq allSame)
    unless(dbobjectp(targetObj) && targetObj~>objType != "cellView" && listp(sel)
      return(nil)
    )
    cv = targetObj~>cellView
    when(!dbobjectp(cv) || cv~>mode == "r"
      return(nil)
    )
    k0 = propPlusObjectKind(targetObj)
    unless(k0 && k0 != 'cellView
      return(nil)
    )
    uniq = nil
    foreach(o sel
      when(dbobjectp(o) && o~>objType != "cellView" && o~>cellView == cv && !member(o uniq)
        uniq = cons(o uniq)
      )
    )
    unless(member(targetObj uniq)
      uniq = cons(targetObj uniq)
    )
    uniq = reverse(uniq)
    unless(cdr(uniq)
      return(nil)
    )
    allSame = t
    foreach(o uniq
      when(propPlusObjectKind(o) != k0
        allSame = nil
      )
    )
    if(allSame then return(uniq) else return(nil))
  )
)

procedure(propPlusScopeIsAllP(val)
  and(stringp(val) strlen(val) >= 12 substring(val 1 12) == "all selected")
)

procedure(propPlusBatchAttrNames(kind)
  case(kind
    ((label wireLabel)
      '(lpp theLabel height font orient justify labelType isDrafted isOverbar)
    )
    ((inst pin)
      '(orient mag purpose status)
    )
    ((textDisplay)
      '(lpp height font orient justify isDrafted isOverbar isNameVisible isValueVisible)
    )
    ((rect line wire polygon path ellipse arc donut)
      '(lpp)
    )
    (t
      '(lpp)
    )
  )
)

procedure(propPlusGetObjAttr(obj attr)
  case(attr
    (lpp            obj~>lpp)
    (theLabel       obj~>theLabel)
    (height         obj~>height)
    (font           obj~>font)
    (orient         obj~>orient)
    (justify        obj~>justify)
    (labelType      obj~>labelType)
    (isDrafted      obj~>isDrafted)
    (isOverbar      obj~>isOverbar)
    (mag            obj~>mag)
    (purpose        obj~>purpose)
    (status         obj~>status)
    (isNameVisible  obj~>isNameVisible)
    (isValueVisible obj~>isValueVisible)
    (t              nil)
  )
)

procedure(propPlusSetObjAttr(obj attr val)
  case(attr
    (lpp            errset(obj~>lpp = val))
    (theLabel       errset(obj~>theLabel = val))
    (height         errset(obj~>height = val))
    (font           errset(obj~>font = val))
    (orient         errset(obj~>orient = val))
    (justify        errset(obj~>justify = val))
    (labelType      errset(obj~>labelType = val))
    (isDrafted      errset(obj~>isDrafted = val))
    (isOverbar      errset(obj~>isOverbar = val))
    (mag
      ;; Only set mag on pCell instances to avoid DB-270334 on non-pCell masters
      when(dbobjectp(obj~>master) && obj~>master~>isParamCell
        errset(obj~>mag = val)
      )
    )
    (purpose        errset(obj~>purpose = val))
    (status         errset(obj~>status = val))
    (isNameVisible  errset(obj~>isNameVisible = val))
    (isValueVisible errset(obj~>isValueVisible = val))
    (t              nil)
  )
)

procedure(propPlusCaptureObjState(obj kind)
  let((attrs props)
    attrs = nil
    props = nil
    when(dbobjectp(obj)
      foreach(a propPlusBatchAttrNames(kind)
        attrs = cons(list(a propPlusGetObjAttr(obj a)) attrs)
      )
      foreach(p obj~>prop
        when(dbobjectp(p) && stringp(p~>name) && stringp(p~>valueType)
          props = cons(list(p~>name p~>valueType p~>value) props)
        )
      )
    )
    list(nil
      'attrs reverse(attrs)
      'props reverse(props)
    )
  )
)

;; Propagate ONLY the exact attributes and DB properties that changed on the
;; primary object between beforeState and afterState to homogeneous peers.
procedure(propPlusPropagateDelta(beforeState afterState peers)
  let((bAttrs aAttrs bProps aProps oldPair aName aVal pName pType pVal)
    when(beforeState && afterState && listp(peers) && peers
      bAttrs = beforeState->attrs
      aAttrs = afterState->attrs
      foreach(pair aAttrs
        aName = car(pair)
        aVal = cadr(pair)
        oldPair = assoc(aName bAttrs)
        when(oldPair && !equal(aVal cadr(oldPair))
          foreach(peer peers
            when(dbobjectp(peer)
              propPlusSetObjAttr(peer aName aVal)
            )
          )
        )
      )
      bProps = beforeState->props
      aProps = afterState->props
      ;; Added or modified DB properties
      foreach(p aProps
        pName = car(p)
        pType = cadr(p)
        pVal = caddr(p)
        oldPair = assoc(pName bProps)
        when(!oldPair || !equal(pType cadr(oldPair)) || !equal(pVal caddr(oldPair))
          foreach(peer peers
            when(dbobjectp(peer)
              errset(dbReplaceProp(peer pName pType pVal))
            )
          )
        )
      )
      ;; Deleted DB properties
      foreach(p bProps
        pName = car(p)
        unless(assoc(pName aProps)
          foreach(peer peers
            when(dbobjectp(peer) && dbFindProp(peer pName)
              errset(dbDeletePropByName(peer pName))
            )
          )
        )
      )
    )
    t
  )
)

;; ----------------------------------------------------------------------------
;; 4. Form Modification Detection & Shared-Field Transfer (Non-Commit Fallback)
;; ----------------------------------------------------------------------------

procedure(propPlusSchFormModifiedP(f)
  prog((skipSyms skipTypes fld)
    unless(f && type(f) == 'formStruct
      return(nil)
    )
    when(f->modifiedCDFParams
      return(t)
    )
    skipSyms = '(objScope objGroup objFrame InfoAll InfoSysUser
                 propPlusBtn vpwlVisPropBtn)
    skipTypes = '(frame buttonOnly labelOnly separator)
    foreach(fn f->fieldList
      unless(member(fn skipSyms)
        fld = get(f fn)
        when(fld && !member(fld->fieldType skipTypes)
          when(fld->modified
            return(t)
          )
          when(member('lastValue fld->?) &&
               !equal(propPlusNormFieldVal(fld->value) propPlusNormFieldVal(fld->lastValue))
            return(t)
          )
        )
      )
    )
    return(nil)
  )
)

procedure(propPlusPeOwnFieldP(fn meta)
  and(
    meta
    or(
      fn == meta->btnSym
      fn == meta->tagSym
      fn == meta->barSym
      fn == meta->scopeSym
    )
  )
)

procedure(propPlusCapturePeSnapshot(pf @optional meta)
  let((vals fld keepFields)
    vals = nil
    keepFields = nil
    when(pf && type(pf) == 'formStruct
      foreach(fn pf->fieldList
        unless(propPlusPeOwnFieldP(fn meta)
          keepFields = cons(fn keepFields)
          fld = get(pf fn)
          when(fld && !member(fld->fieldType '(frame buttonOnly labelOnly separator))
            vals = cons(list(fn propPlusNormFieldVal(fld->value)) vals)
          )
        )
      )
    )
    list(nil
      'fields reverse(keepFields)
      'vals   vals
    )
  )
)

procedure(propPlusPeFormModifiedP(pf meta)
  prog((snap initFields initVals fld initPair curVal)
    unless(pf && type(pf) == 'formStruct
      return(nil)
    )
    when(pf->_deletedProps
      return(t)
    )
    snap = meta && meta->initialSnapshot
    initFields = snap && snap->fields
    initVals = snap && snap->vals
    ;; Detect added/deleted property fields via Add / Delete buttons
    when(initFields
      foreach(fn pf->fieldList
        unless(member(fn initFields) || propPlusPeOwnFieldP(fn meta)
          return(t)
        )
      )
    )
    foreach(fn pf->fieldList
      unless(propPlusPeOwnFieldP(fn meta)
        fld = get(pf fn)
        when(fld && !member(fld->fieldType '(frame buttonOnly labelOnly separator))
          when(fld->modified
            return(t)
          )
          initPair = initVals && assoc(fn initVals)
          when(initPair
            curVal = propPlusNormFieldVal(fld->value)
            unless(equal(curVal cadr(initPair))
              return(t)
            )
          )
        )
      )
    )
    return(nil)
  )
)

;; Shared field mapping pairs: (schFieldSym peFieldSym)
procedure(propPlusSharedFieldPairs()
  '(
    (labelText    theLabel)
    (labelHeight  height)
    (labelFont    labelFont)
    (labelJustify justify)
    (labelDrafted isDrafted)
    (labelOverbar isOverbar)
    (instanceName Name)
    (libraryName  libName)
    (cellName     cellName)
    (viewName     viewName)
  )
)

procedure(propPlusCaptureSharedFromSch(f)
  let((res sSym fld)
    res = nil
    when(f && type(f) == 'formStruct
      foreach(pair propPlusSharedFieldPairs()
        sSym = car(pair)
        fld = get(f sSym)
        when(fld && member(sSym f->fieldList)
          res = cons(list(cadr(pair) fld->value) res)
        )
      )
    )
    res
  )
)

procedure(propPlusCaptureSharedFromPe(pf)
  let((res pSym fld)
    res = nil
    when(pf && type(pf) == 'formStruct
      foreach(pair propPlusSharedFieldPairs()
        pSym = cadr(pair)
        fld = get(pf pSym)
        when(fld && member(pSym pf->fieldList)
          res = cons(list(car(pair) fld->value) res)
        )
      )
    )
    res
  )
)

procedure(propPlusApplySharedTransfer(targetForm transferList)
  let((fld val)
    when(targetForm && type(targetForm) == 'formStruct && listp(transferList)
      foreach(pair transferList
        fld = get(targetForm car(pair))
        val = cadr(pair)
        when(fld && member(car(pair) targetForm->fieldList) &&
             (!member('editable fld->?) || fld->editable) &&
             (!member('enabled fld->?) || fld->enabled)
          errset(
            when(!equal(fld->value val)
              fld->value = val
            )
          )
        )
      )
    )
    t
  )
)

;; ----------------------------------------------------------------------------
;; 5. Standard Q (schObjPropForm) Button Injection & Map Hook
;; ----------------------------------------------------------------------------

procedure(propPlusHasVpwlBtnP(f)
  and(
    f
    type(f) == 'formStruct
    get(f 'vpwlVisPropBtn) != nil
    member('vpwlVisPropBtn f->fieldList) != nil
  )
)

procedure(propPlusSyncSchBtnPos()
  prog((s f hasVpwl wantMode coords btn)
    s = propPlusState
    unless(s->installed && propPlusUiReadyP()
      return(nil)
    )
    unless(boundp('schObjPropForm) && (f = schObjPropForm) && type(f) == 'formStruct
      return(nil)
    )
    hasVpwl = propPlusHasVpwlBtnP(f)
    wantMode = if(hasVpwl then 'belowVpwl else 'normal)
    when(get(f 'propPlusBtn) && member('propPlusBtn f->fieldList) && s->schBtnMode == wantMode
      return(t)
    )
    when(get(f 'propPlusBtn) && isCallable('hiDeleteField)
      errset(hiDeleteField(f 'propPlusBtn))
    )
    ;; Normal: top-right inside objFrame aligned with Apply To cyclic fields.
    ;; Below VPWL: cleanly underneath Visual PWL Editor button (296:26 164:28).
    let((d)
      d = if(propPlusAutoReflow && fixp(s->reflowLastDelta) && s->reflowLastDelta > 0 then s->reflowLastDelta else 0)
      coords = if(wantMode == 'belowVpwl then
        list((368 + d):56 92:23)
      else
        list((384 + d):12 92:25)
      )
    )
    btn = hiCreateButton(
      ?name       'propPlusBtn
      ?buttonText "Property+"
      ?callback   "propPlusSwitchToPe()"
    )
    when(btn && errset(hiAddField(f cons(btn coords)))
      s->schBtnMode = wantMode
      return(t)
    )
    return(nil)
  )
)

procedure(propPlusHookSchMapCB(f)
  let((s cur)
    s = propPlusState
    when(f && type(f) == 'formStruct
      cur = f->_mapCB
      unless(stringp(cur) && index(cur "propPlusOnSchMap")
        unless(s->schMapHooked
          s->origSchMapCB = cur
          s->schMapHooked = t
        )
        f->_mapCB = if(stringp(cur) && strlen(propPlusTrim(cur)) > 0 then
          sprintf(nil "progn(%s propPlusOnSchMap())" cur)
        else
          "propPlusOnSchMap()"
        )
      )
    )
    t
  )
)

procedure(propPlusUnhookSchMapCB()
  let((s f)
    s = propPlusState
    when(boundp('schObjPropForm) && (f = schObjPropForm) && type(f) == 'formStruct
      when(s->schMapHooked
        f->_mapCB = s->origSchMapCB
      )
      when(get(f 'propPlusBtn) && isCallable('hiDeleteField)
        errset(hiDeleteField(f 'propPlusBtn))
      )
    )
    s->schMapHooked = nil
    s->origSchMapCB = nil
    s->schBtnMode = nil
    t
  )
)

procedure(propPlusOnSchMap()
  when(propPlusState->installed
    propPlusSyncSchBtnPos()
    propPlusReflowSchFormNow()
    propPlusStartResizeWatcher()
    ;; Deferred re-check catches late CDF formInitProc buttons (e.g. VPWL)
    when(isCallable('hiRegTimer)
      errset(hiRegTimer("propPlusReflowSchFormNow()" 1))
    )
  )
  t
)

procedure(propPlusEnsureSchFormButton()
  let((f)
    when(propPlusState->installed && propPlusUiReadyP() &&
         boundp('schObjPropForm) && (f = schObjPropForm) && type(f) == 'formStruct
      propPlusHookSchMapCB(f)
      propPlusSyncSchBtnPos()
      when(car(errset(hiIsFormDisplayed(f)))
        propPlusReflowSchFormNow()
        propPlusStartResizeWatcher()
      )
    )
    t
  )
)

;; ----------------------------------------------------------------------------
;; 5b. Responsive 2D Auto-Reflow Engine for Legacy schObjPropForm
;; ----------------------------------------------------------------------------
;; Cadence's Edit Object Properties (schObjPropForm) is a legacy twoDForm
;; without fieldAttachments, so dragging the dialog wider leaves dead grey
;; space on the right.
;;
;; This engine:
;;   1) Pre-compiles a flat O(N) reflow plan whenever fields change (zero
;;      nested O(N^2) loops during resize).
;;   2) Proportionally balances description prompt width vs. input field width
;;      across CDF (~40%/60%), Basic & User Property (~30%/70%, Master/Local
;;      50/50), and Note Text (~18%/82%), keeping every column seam razor-sharp.
;;   3) Wraps updates in hiSetFormBlock(f t nil) ... hiUpdateFormBlock(f) and
;;      moves right-pinned Display columns via a single hiOffsetFields() call
;;      (~55x faster, ~5-18 ms atomic single-frame repaint, zero row scanning).

procedure(propPlusEndsWithP(str suffix)
  let((n m)
    and(
      stringp(str)
      stringp(suffix)
      (n = strlen(str)) >= (m = strlen(suffix))
      m > 0
      substring(str n - m + 1 m) == suffix
    )
  )
)

procedure(propPlusCaptureSchBaseline(f)
  let((s oldBase oldFlds tbl flds fld info fi baseW frameW rightColX
       rightPinSyms rightPinEntries frames
       cdfStretch cdfPromptOnly basicStretch basicPromptOnly basicShiftStretch
       propNames propMasters propLocals
       nameHdrs valHdrs masterHdr localHdr
       noteTextItem noteFileItem noteShiftItems notePromptItems
       plainStretch
       ox oy ow oh opw ftype nm)
    s = propPlusState
    oldBase = if(tablep(s->reflowBaseMap) then s->reflowBaseMap else nil)
    oldFlds = if(tablep(s->reflowFldMap) then s->reflowFldMap else nil)
    tbl = makeTable('propPlusSchBase nil)
    flds = makeTable('propPlusSchFlds nil)
    baseW = 488

    when(f && type(f) == 'formStruct && isCallable('hiGetFieldInfo)
      foreach(fn f->fieldList
        unless(fn == 'propPlusBtn || fn == 'vpwlVisPropBtn
          fld = get(f fn)
          when(fld
            flds[fn] = fld
            info = car(errset(hiGetFieldInfo(f fn)))
            when(listp(info) && length(info) >= 2 && listp(car(info)) && listp(cadr(info))
              if(oldBase && oldFlds && eq(oldFlds[fn] fld) && oldBase[fn] then
                ;; Preserve unstretched horizontal (ox, ow, opw), but ALWAYS track
                ;; Cadence's live vertical (curY, curH) across Show toggles!
                let((ob curY curH oldOx oldOw oldOpw)
                  ob = oldBase[fn]
                  curY = cadar(info)
                  curH = cadadr(info)
                  oldOx = caar(ob)
                  oldOw = caadr(ob)
                  oldOpw = if(length(ob) >= 3 && numberp(caddr(ob)) then caddr(ob) else nil)
                  tbl[fn] = if(oldOpw then
                    list(list(oldOx curY) list(oldOw curH) oldOpw)
                  else
                    list(list(oldOx curY) list(oldOw curH))
                  )
                )
              else
                tbl[fn] = info
              )
            )
          )
        )
      )

      ;; Derive true unstretched baseline width from a freshly-built section frame
      fi = or(
        (tbl['basic_frame] && !(oldFlds && eq(oldFlds['basic_frame] flds['basic_frame])) && tbl['basic_frame])
        (tbl['param_frame] && !(oldFlds && eq(oldFlds['param_frame] flds['param_frame])) && tbl['param_frame])
        (tbl['prop_frame]  && !(oldFlds && eq(oldFlds['prop_frame]  flds['prop_frame]))  && tbl['prop_frame])
        tbl['basic_frame]
        tbl['objFrame]
      )
      when(fi
        baseW = caar(fi) + caadr(fi)
      )
      when(tbl['objFrame] && fi
        frameW = caadr(fi)
        tbl['objFrame] = list(car(tbl['objFrame]) list(frameW cadadr(tbl['objFrame])))
      )

      ;; Pre-compile O(N) reflow plan ONCE per fieldList change
      rightColX = baseW - 95
      foreach(fn f->fieldList
        info = tbl[fn]
        when(info
          ox = caar(info)
          oy = cadar(info)
          nm = symbolToString(fn)
          when(or(
                 propPlusEndsWithP(nm "_dsp")
                 member(fn '(displayBHeader displayXHeader displayPHeader displaySHeader))
               ) && ox >= rightColX - 40
            rightPinSyms = cons(fn rightPinSyms)
            rightPinEntries = cons(list(fn ox oy) rightPinEntries)
          )
        )
      )

      foreach(fn f->fieldList
        info = tbl[fn]
        fld = get(f fn)
        when(info && fld
          ox = caar(info)
          oy = cadar(info)
          ow = caadr(info)
          oh = cadadr(info)
          opw = if(length(info) >= 3 && numberp(caddr(info)) then caddr(info) else nil)
          ftype = fld->fieldType
          nm = symbolToString(fn)

          cond(
            ;; 1. Group frames
            (ftype == 'frame
              frames = cons(list(fn ow oh) frames)
            )
            ;; 2. Right-pinned Display column (already recorded)
            (member(fn rightPinSyms)
              nil
            )
            ;; 3. Top ctrl widgets (stay fixed on left)
            (member(fn '(objScope objGroup InfoAll InfoSysUser))
              nil
            )
            ;; 4. Column headers
            (fn == 'nameXHeader
              nameHdrs = cons(list(fn 'cdf ow oh) nameHdrs)
            )
            (member(fn '(nameBHeader namePHeader))
              nameHdrs = cons(list(fn 'basic ow oh) nameHdrs)
            )
            (fn == 'valueXLabel
              valHdrs = cons(list(fn 'cdf ox oy ow oh) valHdrs)
            )
            (fn == 'valueBLabel
              valHdrs = cons(list(fn 'basic ox oy ow oh) valHdrs)
            )
            (fn == 'masterLabel
              masterHdr = list(fn ox oy ow oh)
            )
            (fn == 'localLabel
              localHdr = list(fn ox oy ow oh)
            )
            ;; 5. User Property rows (Name label, Master @mcv, Local)
            (ftype == 'labelOnly && (propPlusEndsWithP(nm "@p@f") || propPlusEndsWithP(nm "@mcv@p@f"))
              propNames = cons(list(fn ow oh) propNames)
            )
            (ftype == 'string && propPlusEndsWithP(nm "@mcv")
              propMasters = cons(list(fn ox oy ow oh) propMasters)
            )
            (member(ftype '(string int float)) && tbl[stringToSymbol(strcat(nm "@mcv"))] != nil
              propLocals = cons(list(fn ox oy ow oh) propLocals)
            )
            ;; 6. Note Text form fields (special clean alignment)
            (fn == 'labelText && ftype == 'mlText
              noteTextItem = list(fn ow oh (or opw 100))
            )
            (fn == 'fileToRead
              noteFileItem = list(fn ox oy ow oh)
            )
            (member(fn '(attach labelDrafted labelOverbar))
              noteShiftItems = cons(list(fn ox oy) noteShiftItems)
            )
            (member(fn '(labelHeight labelFont labelJustify)) && opw
              notePromptItems = cons(list(fn ow oh opw) notePromptItems)
            )
            ;; 7. System Aux ListBox (compList)
            (ftype == 'listB
              plainStretch = cons(list(fn ox oy ow oh nil) plainStretch)
            )
            ;; 8. CDF Parameter rows (ox <= 20 && opw >= 140)
            (opw && ox <= 20 && opw >= 140
              let((dspPair dspX reclaimMax)
                dspPair = assoc(stringToSymbol(strcat(nm "_dsp")) rightPinEntries)
                dspX = if(dspPair then cadr(dspPair) else nil)
                reclaimMax = if(dspX && (dspX - (ox + ow)) > 10 then (dspX - (ox + ow)) - 10 else 0)
                if(member(ftype '(string mlText combo int float point pointList)) then
                  cdfStretch = cons(list(fn ow oh opw reclaimMax) cdfStretch)
                else
                  when(member(ftype '(cyclic booleanButton radio toggle))
                    cdfPromptOnly = cons(list(fn ow oh opw) cdfPromptOnly)
                  )
                )
              )
            )
            ;; 9. Basic section rows (ox >= 40 && ox <= 80 && opw)
            (opw && ox >= 40 && ox <= 80
              if(member(ftype '(string mlText combo int float point pointList)) then
                basicStretch = cons(list(fn ow oh opw) basicStretch)
              else
                when(member(ftype '(cyclic booleanButton radio toggle))
                  basicPromptOnly = cons(list(fn ow oh opw) basicPromptOnly)
                )
              )
            )
            ;; 10. Wire 'width' float sitting beside 'widthType' radio
            (fn == 'width && ftype == 'float && tbl['widthType] != nil
              basicShiftStretch = cons(list(fn ox oy ow oh) basicShiftStretch)
            )
            ;; 11. Any other unblocked stretchy input field (fallback)
            (member(ftype '(string mlText combo int float point pointList))
              let((hasBlocker)
                hasBlocker = nil
                foreach(otherFn f->fieldList
                  when(otherFn != fn && !hasBlocker
                    let((oInfo oFld oX oY)
                      oInfo = tbl[otherFn]
                      oFld = get(f otherFn)
                      when(oInfo && oFld && !member(oFld->fieldType '(frame labelOnly)) && !member(otherFn rightPinSyms)
                        oX = caar(oInfo)
                        oY = cadar(oInfo)
                        when(abs(oY - oy) < 12 && oX > ox
                          hasBlocker = t
                        )
                      )
                    )
                  )
                )
                unless(hasBlocker
                  plainStretch = cons(list(fn ox oy ow oh opw) plainStretch)
                )
              )
            )
          )
        )
      )
    )

    s->reflowBaseMap = tbl
    s->reflowFldMap = flds
    s->reflowBaseW = baseW
    s->reflowLastFields = copy(f->fieldList)
    s->reflowLastObjId = f~>objId
    s->reflowPlan = list(nil
      'frames            frames
      'rightPinSyms      rightPinSyms
      'rightPinEntries   rightPinEntries
      'cdfStretch        cdfStretch
      'cdfPromptOnly     cdfPromptOnly
      'basicStretch      basicStretch
      'basicPromptOnly   basicPromptOnly
      'basicShiftStretch basicShiftStretch
      'propNames         propNames
      'propMasters       propMasters
      'propLocals        propLocals
      'nameHdrs          nameHdrs
      'valHdrs           valHdrs
      'masterHdr         masterHdr
      'localHdr          localHdr
      'noteTextItem      noteTextItem
      'noteFileItem      noteFileItem
      'noteShiftItems    noteShiftItems
      'notePromptItems   notePromptItems
      'plainStretch      plainStretch
    )
    t
  )
)

procedure(propPlusApplySchReflow(f delta @optional forceAbsMove)
  prog((s plan baseW d prevD stepD cdfPG basicPG lblPG remBasic halfRem
        useBlock btnX btnY)
    s = propPlusState
    unless(f && type(f) == 'formStruct && listp((plan = s->reflowPlan)) &&
           isCallable('hiResizeField) && isCallable('hiMoveField)
      return(nil)
    )
    baseW = if(fixp(s->reflowBaseW) && s->reflowBaseW > 200 then s->reflowBaseW else 488)
    d = if(fixp(delta) && delta > 0 then delta else 0)
    prevD = if(fixp(s->reflowLastDelta) && s->reflowLastDelta >= 0 then s->reflowLastDelta else 0)
    stepD = d - prevD

    ;; Proportional description-prompt vs. input-field growth ratios:
    ;;   CDF           : ~40% prompt / ~60% input (capped at +280px prompt)
    ;;   Basic / Prop  : ~30% prompt / ~70% input (capped at +180px prompt)
    ;;   Note Text     : ~18% prompt / ~82% input (capped at +80px prompt)
    cdfPG   = min(280 ((d + min(d 42)) * 40) / 100)
    basicPG = min(180 (d * 30) / 100)
    lblPG   = min(80  (d * 18) / 100)
    remBasic = d - basicPG
    halfRem  = remBasic / 2

    ;; Block intermediate Qt repaints so ALL fields update in ONE atomic frame!
    useBlock = and(isCallable('hiSetFormBlock) isCallable('hiUpdateFormBlock))
    when(useBlock
      errset(hiSetFormBlock(f t nil))
    )

    ;; 1. Group frames (full width)
    foreach(e plan->frames
      errset(hiResizeField(f car(e) list(cadr(e) + d caddr(e))))
    )

    ;; 2. Right-pinned Display column: 1 single C++ hiOffsetFields call during drag!
    when(plan->rightPinSyms
      if(!forceAbsMove && isCallable('hiOffsetFields) && stepD != 0 then
        errset(hiOffsetFields(f plan->rightPinSyms list(stepD 0)))
      else
        when(forceAbsMove || stepD != 0
          foreach(e plan->rightPinEntries
            errset(hiMoveField(f car(e) list(cadr(e) + d caddr(e))))
          )
        )
      )
    )

    ;; 3. CDF Parameter rows (aligned prompt + input seam across ALL row types)
    foreach(e plan->cdfStretch
      let((fn ow oh opw rmax reclaim)
        fn = car(e) ow = cadr(e) oh = caddr(e) opw = cadddr(e) rmax = nth(4 e)
        reclaim = if(d > 0 && rmax > 0 then min(d rmax) else 0)
        errset(hiResizeField(f fn list(ow + d + reclaim oh opw + cdfPG)))
      )
    )
    foreach(e plan->cdfPromptOnly
      errset(hiResizeField(f car(e) list(cadr(e) + cdfPG caddr(e) cadddr(e) + cdfPG)))
    )

    ;; 4. Basic section rows (aligned prompt + input seam across ALL row types)
    foreach(e plan->basicStretch
      errset(hiResizeField(f car(e) list(cadr(e) + d caddr(e) cadddr(e) + basicPG)))
    )
    foreach(e plan->basicPromptOnly
      errset(hiResizeField(f car(e) list(cadr(e) + basicPG caddr(e) cadddr(e) + basicPG)))
    )
    foreach(e plan->basicShiftStretch
      errset(hiMoveField(f car(e) list(cadr(e) + basicPG caddr(e))))
      errset(hiResizeField(f car(e) list(cadddr(e) + remBasic nth(4 e))))
    )

    ;; 5. User Property rows (Property Name grows by basicPG; Master/Local split 50/50)
    foreach(e plan->propNames
      errset(hiResizeField(f car(e) list(cadr(e) + basicPG caddr(e))))
    )
    foreach(e plan->propMasters
      errset(hiMoveField(f car(e) list(cadr(e) + basicPG caddr(e))))
      errset(hiResizeField(f car(e) list(cadddr(e) + halfRem nth(4 e))))
    )
    foreach(e plan->propLocals
      errset(hiMoveField(f car(e) list(cadr(e) + basicPG + halfRem caddr(e))))
      errset(hiResizeField(f car(e) list(cadddr(e) + (remBasic - halfRem) nth(4 e))))
    )

    ;; 6. Section headers (stay centered above each resized column)
    foreach(e plan->nameHdrs
      let((pg)
        pg = if(cadr(e) == 'cdf then cdfPG else basicPG)
        errset(hiResizeField(f car(e) list(caddr(e) + pg cadddr(e))))
      )
    )
    foreach(e plan->valHdrs
      let((pg)
        pg = if(cadr(e) == 'cdf then cdfPG else basicPG)
        errset(hiMoveField(f car(e) list(caddr(e) + pg cadddr(e))))
        errset(hiResizeField(f car(e) list(nth(4 e) + (d - pg) nth(5 e))))
      )
    )
    when(plan->masterHdr
      let((e)
        e = plan->masterHdr
        errset(hiMoveField(f car(e) list(cadr(e) + basicPG caddr(e))))
        errset(hiResizeField(f car(e) list(cadddr(e) + halfRem nth(4 e))))
      )
    )
    when(plan->localHdr
      let((e)
        e = plan->localHdr
        errset(hiMoveField(f car(e) list(cadr(e) + basicPG + halfRem caddr(e))))
        errset(hiResizeField(f car(e) list(cadddr(e) + (remBasic - halfRem) nth(4 e))))
      )
    )

    ;; 7. Note Text section
    when(plan->noteTextItem
      let((e)
        e = plan->noteTextItem
        errset(hiResizeField(f car(e) list(cadr(e) + d caddr(e) cadddr(e) + lblPG)))
      )
    )
    when(plan->noteFileItem
      let((e)
        e = plan->noteFileItem
        errset(hiMoveField(f car(e) list(cadr(e) + lblPG caddr(e))))
        errset(hiResizeField(f car(e) list(cadddr(e) + (d - lblPG) nth(4 e))))
      )
    )
    foreach(e plan->noteShiftItems
      errset(hiMoveField(f car(e) list(cadr(e) + lblPG caddr(e))))
    )
    foreach(e plan->notePromptItems
      errset(hiResizeField(f car(e) list(cadr(e) + lblPG caddr(e) cadddr(e) + lblPG)))
    )

    ;; 8. Plain stretchy widgets (e.g. compList, unblocked fallback inputs)
    foreach(e plan->plainStretch
      let((fn ox oy ow oh opw newW)
        fn = car(e) ox = cadr(e) oy = caddr(e) ow = cadddr(e) oh = nth(4 e) opw = nth(5 e)
        newW = ow + d
        when((ox + newW) > (baseW + d - 10)
          newW = max(ow (baseW + d - 10 - ox))
        )
        if(opw then
          errset(hiResizeField(f fn list(newW oh opw)))
        else
          errset(hiResizeField(f fn list(newW oh)))
        )
      )
    )

    ;; 9. Property+ button pinned to top-right edge of objFrame
    when(get(f 'propPlusBtn) && member('propPlusBtn f->fieldList)
      if(s->schBtnMode == 'belowVpwl then
        btnX = 368 + d
        btnY = 56
      else
        btnX = 384 + d
        btnY = 12
      )
      errset(hiMoveField(f 'propPlusBtn list(btnX btnY)))
    )

    ;; Flush all widget updates in ONE single atomic Qt frame!
    when(useBlock
      errset(hiUpdateFormBlock(f))
    )

    s->reflowLastDelta = d
    return(t)
  )
)

procedure(propPlusComputeSchDelta(f)
  let((s sz curW curH baseW maxY scrollRes targetW)
    s = propPlusState
    sz = car(errset(hiGetFormSize(f)))
    if(listp(sz) && numberp(car(sz)) && numberp(cadr(sz)) then
      curW = fix(car(sz))
      curH = fix(cadr(sz))
      baseW = if(fixp(s->reflowBaseW) && s->reflowBaseW > 200 then s->reflowBaseW else 488)
      maxY = if(numberp(f->_maxYExtent) then fix(f->_maxYExtent) else 0)
      scrollRes = if(maxY > curH - 50 then 18 else 2)
      targetW = curW - scrollRes
      max(0 targetW - baseW)
    else
      0
    )
  )
)

procedure(propPlusReflowSchFormNow(@optional forceReset fromTick)
  prog((s f fieldsChanged sz curW newDelta isHeavy)
    s = propPlusState
    unless(boundp('schObjPropForm) && (f = schObjPropForm) && type(f) == 'formStruct &&
           car(errset(hiIsFormDisplayed(f)))
      return(nil)
    )
    when(s->installed
      propPlusSyncSchBtnPos()
    )
    fieldsChanged = or(
      null(listp(s->reflowPlan))
      null(tablep(s->reflowBaseMap))
      s->reflowLastObjId != f~>objId
      !equal(f->fieldList s->reflowLastFields)
    )
    when(fieldsChanged
      propPlusCaptureSchBaseline(f)
    )
    sz = car(errset(hiGetFormSize(f)))
    curW = if(listp(sz) && numberp(car(sz)) then fix(car(sz)) else nil)
    newDelta = if(forceReset || !propPlusAutoReflow then 0 else propPlusComputeSchDelta(f))
    isHeavy = (length(f->fieldList) > 50)

    ;; On heavy forms (>50 fields, e.g. large CDF / vpwl), let the user's mouse
    ;; drag the window border at full native FPS with zero stutter; the instant
    ;; width settles for 1 tick (100ms), commit the full atomic reflow in 1 frame!
    when(fromTick && isHeavy && !fieldsChanged && !forceReset &&
         curW && newDelta != s->reflowLastDelta && curW != s->reflowSeenW
      s->reflowSeenW = curW
      s->reflowFastTicks = 12
      return(t)
    )
    s->reflowSeenW = curW
    when(fieldsChanged || newDelta != s->reflowLastDelta
      propPlusApplySchReflow(f newDelta fieldsChanged)
      s->reflowFastTicks = 12
    )
    return(t)
  )
)

procedure(propPlusStartResizeWatcher()
  let((s)
    s = propPlusState
    when(s->installed && propPlusAutoReflow && propPlusUiReadyP() &&
         isCallable('hiRegTimer) && !s->reflowTimerActive
      s->reflowTimerActive = t
      s->reflowFastTicks = 12
      errset(hiRegTimer("propPlusResizeTick()" 1))
    )
    t
  )
)

procedure(propPlusResizeTick()
  let((s f tick)
    s = propPlusState
    if(!s->installed || !propPlusAutoReflow ||
       !(boundp('schObjPropForm) && (f = schObjPropForm) &&
         type(f) == 'formStruct && car(errset(hiIsFormDisplayed(f)))) then
      s->reflowTimerActive = nil
      s->reflowSeenW = nil
    s->reflowFastTicks = 0
    else
      errset(propPlusReflowSchFormNow(nil t))
      if(s->installed && propPlusAutoReflow && isCallable('hiRegTimer) then
        if(fixp(s->reflowFastTicks) && s->reflowFastTicks > 0 then
          s->reflowFastTicks = s->reflowFastTicks - 1
          tick = 1
        else
          tick = 2
        )
        errset(hiRegTimer("propPlusResizeTick()" tick))
      else
        s->reflowTimerActive = nil
      )
    )
    t
  )
)

;; ----------------------------------------------------------------------------
;; 6. Property+ (_peForm*) Button, Scope Bar, Done Wrapper & Teardown
;; ----------------------------------------------------------------------------

;; Wraps _peForm<N>'s OK / Apply / hiFormDone callback so:
;;   1) _plForm is always bound to this exact form symbol (peSym)
;;   2) Instance Name rename works cleanly without Cadence's 'Name' conflict warning
;;   3) When homogeneous multi-select 'all selected (N)' is active, the exact
;;      BEFORE->AFTER delta of changed attributes & DB properties propagates
;;      to all other selected objects of the exact same type.
procedure(propPlusPeDoneWrapper(peSym)
  prog((s pf meta obj isRO origDoneStr scopeFld isBatch peers
        beforeState afterState wantedInstName oldPl)
    s = propPlusState
    unless(symbolp(peSym) && boundp(peSym) && (pf = symeval(peSym)) && type(pf) == 'formStruct
      return(nil)
    )
    meta = if(tablep(s->peMeta) then s->peMeta[peSym] else nil)
    origDoneStr = meta && meta->origDoneStr
    obj = cond(
      (dbobjectp(pf->_dbObject) pf->_dbObject)
      (meta && dbobjectp(meta->targetObj) meta->targetObj)
      (t nil)
    )
    isRO = propPlusIsReadOnlyP(obj (meta && meta->win && car(errset(geGetEditCellView(meta->win)))))
    when(isRO
      return(t)
    )

    ;; Check if homogeneous multi-select batch apply is currently enabled
    scopeFld = meta && meta->scopeSym && get(pf meta->scopeSym)
    isBatch = and(
      meta
      listp(meta->batchTargets)
      cdr(meta->batchTargets)
      scopeFld
      propPlusScopeIsAllP(scopeFld->value)
    )
    peers = if(isBatch && dbobjectp(obj) then
      setof(o meta->batchTargets dbobjectp(o) && o != obj && o~>cellView == obj~>cellView)
    else
      nil
    )
    beforeState = if(peers && meta->objKind then propPlusCaptureObjState(obj meta->objKind) else nil)

    ;; Work around Cadence Instance Property Editor 'Name' conflict warning
    wantedInstName = nil
    when(dbobjectp(obj) && obj~>objType == "inst" &&
         get(pf 'Name) && stringp(pf->Name->value)
      let((wn)
        wn = propPlusTrim(pf->Name->value)
        when(strlen(wn) > 0 && wn != obj~>name
          wantedInstName = wn
          errset(pf->Name->value = obj~>name)
          errset(pf->Name->modified = nil)
        )
      )
    )

    ;; Run Cadence's original done callback with _plForm bound to peSym
    when(stringp(origDoneStr) && strlen(origDoneStr) > 0
      oldPl = if(boundp('_plForm) then _plForm else nil)
      _plForm = peSym
      errsetstring(origDoneStr)
      when(oldPl && oldPl != peSym
        _plForm = oldPl
      )
    )

    ;; Apply instance rename to primary object only (never duplicate instance names!)
    when(wantedInstName && dbobjectp(obj)
      errset(obj~>name = wantedInstName)
      when(get(pf 'Name) && car(errset(hiIsFormDisplayed(pf)))
        errset(pf->Name->value = obj~>name)
      )
    )

    ;; Propagate exact delta to homogeneous peer objects when Apply To = all selected
    when(peers && beforeState && dbobjectp(obj)
      afterState = propPlusCaptureObjState(obj meta->objKind)
      propPlusPropagateDelta(beforeState afterState peers)
    )

    when(meta && windowp(meta->win) && isCallable('hiRedraw)
      errset(hiRedraw(meta->win))
    )
    ;; If triggered via Apply (form remains displayed), refresh baseline snapshot
    when(meta && car(errset(hiIsFormDisplayed(pf)))
      meta->initialSnapshot = propPlusCapturePeSnapshot(pf meta)
    )
    return(t)
  )
)

procedure(propPlusHookPeDoneCB(peSym meta)
  let((pf da origDone origCancel newDone)
    when(symbolp(peSym) && boundp(peSym) && (pf = symeval(peSym)) && type(pf) == 'formStruct &&
         isCallable('hiChangeFormCallback)
      da = pf->_doneAction
      when(listp(da) && stringp(car(da)) && !index(car(da) "propPlusPeDoneWrapper")
        origDone = car(da)
        origCancel = if(cdr(da) then cadr(da) else "")
        newDone = sprintf(nil "propPlusPeDoneWrapper('%s)" symbolToString(peSym))
        when(errset(hiChangeFormCallback(pf list(newDone origCancel)))
          meta->origDoneAction = copy(da)
          meta->origDoneStr = origDone
          meta->doneHooked = t
        )
      )
    )
    t
  )
)

procedure(propPlusInjectPeButton(peSym meta)
  prog((pf suf btnSym tagSym barSym scopeSym hasBatch batchCount allLbl initScope
        tagText btn leftItem hbox ok)
    unless(symbolp(peSym) && boundp(peSym) && (pf = symeval(peSym)) && type(pf) == 'formStruct
      return(nil)
    )
    suf = symbolToString(peSym)
    btnSym = stringToSymbol(sprintf(nil "propPlusStdQBtn_%s" suf))
    tagSym = stringToSymbol(sprintf(nil "propPlusTag_%s" suf))
    barSym = stringToSymbol(sprintf(nil "propPlusTopBar_%s" suf))
    scopeSym = stringToSymbol(sprintf(nil "propPlusScope_%s" suf))
    when(get(pf btnSym)
      return(t)
    )
    hasBatch = and(meta listp(meta->batchTargets) cdr(meta->batchTargets) !meta->isReadOnly)
    batchCount = if(hasBatch then length(meta->batchTargets) else 0)
    tagText = cond(
      (meta && meta->isReadOnly "Property+ (Read-Only)")
      (meta && meta->isEip      "Property+ (Edit-In-Place)")
      (t                        "Property+")
    )
    btn = hiCreateButton(
      ?name       btnSym
      ?buttonText "Standard Q"
      ?callback   sprintf(nil "propPlusSwitchToSch('%s)" suf)
    )
    ok = nil
    ;; IC6.1.7+ / IC23.1 / IC25.1+ hiLayoutForm path (top_layout is vbox)
    when(pf->hiMainLayout &&
         isCallable('hiCreateHorizontalBoxLayout) &&
         isCallable('hiInsertItemToLayout)
      if(hasBatch && isCallable('hiCreateCyclicField) then
        allLbl = sprintf(nil "all selected (%d)" batchCount)
        initScope = if(meta && meta->origObjScope == "all selected" then allLbl else "only current")
        leftItem = hiCreateCyclicField(
          ?name    scopeSym
          ?prompt  "Apply To"
          ?choices list("only current" allLbl)
          ?value   initScope
        )
        tagSym = nil
      else
        scopeSym = nil
        leftItem = if(isCallable('hiCreateLabel) then
          hiCreateLabel(?name tagSym ?labelText tagText)
        else
          nil
        )
      )
      hbox = hiCreateHorizontalBoxLayout(
        barSym
        ?items if(leftItem then list(leftItem list('stretch_item 1) btn)
                 else list(list('stretch_item 1) btn))
      )
      when(hbox && car(errset(hiInsertItemToLayout(pf hbox ?index 0 ?toLayout 'top_layout)))
        ok = t
      )
    )
    ;; Fallback for legacy 2D / non-hiLayout forms (early IC6.1)
    unless(ok
      when(car(errset(hiAddField(pf list(btn 280:6 110:25))))
        barSym = nil
        tagSym = nil
        scopeSym = nil
        ok = t
      )
    )
    when(ok && meta
      meta->btnSym = btnSym
      meta->tagSym = tagSym
      meta->barSym = barSym
      meta->scopeSym = scopeSym
    )
    propPlusHookPeDoneCB(peSym meta)
    return(ok)
  )
)

procedure(propPlusStripPeButtons()
  let((s pf meta items idx)
    s = propPlusState
    when(tablep(s->peMeta)
      foreach(peSym s->peMeta
        meta = s->peMeta[peSym]
        when(symbolp(peSym) && boundp(peSym) && (pf = symeval(peSym)) && type(pf) == 'formStruct
          when(meta && meta->doneHooked && meta->origDoneAction && isCallable('hiChangeFormCallback)
            errset(hiChangeFormCallback(pf meta->origDoneAction))
          )
          cond(
            (meta && meta->barSym && pf->hiMainLayout &&
             isCallable('hiGetLayoutItems) && isCallable('hiDeleteItemFromLayout)
              items = car(errset(hiGetLayoutItems(pf 'top_layout)))
              idx = 0
              foreach(it items
                when(listp(it) && length(it) >= 3 && caddr(it) == meta->barSym
                  errset(hiDeleteItemFromLayout(idx pf 'top_layout))
                )
                idx = idx + 1
              )
            )
            (meta && meta->btnSym && isCallable('hiDeleteField)
              errset(hiDeleteField(pf meta->btnSym))
            )
          )
        )
      )
      s->peMeta = makeTable('propPlusPeMeta nil)
    )
    t
  )
)

;; ----------------------------------------------------------------------------
;; 7. Bidirectional In-Place Switching & State Unification
;; ----------------------------------------------------------------------------

procedure(propPlusCallOrigQ()
  let((win app e orig)
    if(propPlusState->useAvsQ && isCallable('avsCallOrigQ) then
      avsCallOrigQ()
    else
      win = propPlusActiveWindow()
      app = win && isCallable('hiGetAppType) && car(errset(hiGetAppType(win)))
      e = or(
        app && assoc(app propPlusState->origBindKeys)
        assoc("Schematics" propPlusState->origBindKeys)
      )
      orig = e && cadr(e)
      if(!stringp(orig) || orig == "" || orig == "propPlusStandaloneQ()" || orig == "schHiObjectProperty()" then
        when(isCallable('schHiObjectProperty)
          schHiObjectProperty()
        )
      else
        errsetstring(orig)
      )
    )
  )
)

procedure(propPlusSetTempPlacement(pos)
  let((ciw oldFP)
    ciw = if(isCallable('hiGetCIWindow) then car(errset(hiGetCIWindow())) else nil)
    oldFP = ciw && ciw->formPlacement
    when(pos && ciw
      errset(ciw->formPlacement = "default")
    )
    list(ciw oldFP)
  )
)

procedure(propPlusRestorePlacement(saved)
  let((ciw oldFP)
    ciw = car(saved)
    oldFP = cadr(saved)
    when(ciw && stringp(oldFP)
      errset(ciw->formPlacement = oldFP)
    )
    t
  )
)

procedure(propPlusIsEipWindowP(win)
  let((topCv editCv)
    when(win && windowp(win) && isCallable('geGetTopLevelCellView) && isCallable('geGetEditCellView)
      topCv = car(errset(geGetTopLevelCellView(win)))
      editCv = car(errset(geGetEditCellView(win)))
      and(dbobjectp(topCv) dbobjectp(editCv) topCv != editCv)
    )
  )
)

;; Launch geQuerySelSet() for a target object (or cellview when targetObj=nil),
;; positioned in-place at `pos`, injecting the reverse "Standard Q" button
;; and (when >=2 homogeneous objects are selected) the synced "Apply To" selector.
procedure(propPlusOpenPeForTarget(win targetObj origSel pos origObjScope origObjGroup sharedTransfer)
  prog((s cv isRO isEip narrowed existingSyms savedFP newSyms peSym pf
        liveObj objKind batchTargets meta validOrig)
    s = propPlusState
    unless(propPlusUiReadyP() && isCallable('geQuerySelSet)
      return(nil)
    )
    unless(win && windowp(win)
      win = propPlusActiveWindow()
    )
    unless(win && windowp(win)
      warn("Property+: Open or focus a schematic or symbol window first.\n")
      return(nil)
    )
    errset(hiSetCurrentWindow(win))
    cv = car(errset(geGetEditCellView(win)))
    isRO = propPlusIsReadOnlyP(targetObj cv)
    isEip = propPlusIsEipWindowP(win)

    ;; Temporarily narrow multi-selection to the single focused object so
    ;; geQuerySelSet() opens one clean in-place dialog instead of N stacked windows.
    narrowed = nil
    when(dbobjectp(targetObj)
      let((curSel)
        curSel = car(errset(geGetSelSet(win)))
        when(null(curSel) || cdr(curSel) || car(curSel) != targetObj
          errset(geDeselectAll(win))
          errset(geSelectObject(targetObj))
          narrowed = t
        )
      )
    )
    when(null(targetObj)
      let((curSel)
        curSel = car(errset(geGetSelSet(win)))
        when(curSel
          errset(geDeselectAll(win))
          narrowed = t
        )
      )
    )

    existingSyms = propPlusAllPeFormSyms()
    savedFP = propPlusSetTempPlacement(pos)
    when(pos
      errset(hiSetFormPosition(pos))
    )
    errset(geQuerySelSet(win) t)
    propPlusRestorePlacement(savedFP)

    ;; Restore full multi-selection on the canvas if we narrowed it temporarily
    when(narrowed && listp(origSel) && cdr(origSel)
      validOrig = setof(o origSel dbobjectp(o))
      when(validOrig
        errset(geDeselectAll(win))
        foreach(o validOrig
          errset(geSelectObject(o))
        )
      )
    )

    ;; Locate the newly created _peForm<N>
    newSyms = setof(sym propPlusDisplayedPeFormSyms() !member(sym existingSyms))
    peSym = car(newSyms)
    unless(peSym
      peSym = car(setof(sym propPlusDisplayedPeFormSyms()
        let((f)
          f = symeval(sym)
          or(
            and(dbobjectp(targetObj) f->_dbObject == targetObj)
            and(null(targetObj) dbobjectp(cv) f->_dbObject == cv)
          )
        )
      ))
    )
    unless(peSym
      peSym = car(propPlusDisplayedPeFormSyms())
    )
    unless(peSym
      return(nil)
    )

    pf = symeval(peSym)
    when(sharedTransfer && !propPlusAutoSync
      propPlusApplySharedTransfer(pf sharedTransfer)
    )

    liveObj = if(dbobjectp(pf->_dbObject) then pf->_dbObject else targetObj)
    objKind = propPlusObjectKind(liveObj)
    batchTargets = propPlusHomogeneousTargets(origSel liveObj)

    meta = list(nil
      'peSym           peSym
      'win             win
      'targetObj       liveObj
      'objKind         objKind
      'batchTargets    batchTargets
      'origSel         origSel
      'origObjScope    origObjScope
      'origObjGroup    origObjGroup
      'isReadOnly      isRO
      'isEip           isEip
      'btnSym          nil
      'tagSym          nil
      'barSym          nil
      'scopeSym        nil
      'doneHooked      nil
      'origDoneAction  nil
      'origDoneStr     nil
      'initialSnapshot nil
    )
    s->peMeta[peSym] = meta
    propPlusInjectPeButton(peSym meta)
    meta->initialSnapshot = propPlusCapturePeSnapshot(pf meta)
    return(peSym)
  )
)

;; Button callback inside schObjPropForm ("Property+")
procedure(propPlusSwitchToPe()
  let((s f win objId cv origSel pos origScope origGroup isRO wasMod shared)
    s = propPlusState
    when(!s->switching && boundp('schObjPropForm) && (f = schObjPropForm) &&
         type(f) == 'formStruct && car(errset(hiIsFormDisplayed(f)))
      s->switching = t
      pos = propPlusValidPos(car(errset(hiGetFormLocation(f))))
      win = if(f~>windowId && windowp(f~>windowId) then f~>windowId else propPlusActiveWindow())
      objId = if(dbobjectp(f~>objId) then f~>objId else nil)
      cv = cond(
        (dbobjectp(f~>cellViewId) f~>cellViewId)
        (dbobjectp(objId) && dbobjectp(objId~>cellView) objId~>cellView)
        (win car(errset(geGetEditCellView(win))))
        (t nil)
      )
      origSel = if(win then car(errset(geGetSelSet(win))) else nil)
      origScope = f->objScope && f->objScope->value
      origGroup = f->objGroup && f->objGroup->value
      isRO = propPlusIsReadOnlyP(objId cv)
      wasMod = propPlusSchFormModifiedP(f)
      shared = if(!propPlusAutoSync && wasMod then propPlusCaptureSharedFromSch(f) else nil)
      s->pendingToPe = list(nil
        'win       win
        'objId     objId
        'cv        cv
        'origSel   origSel
        'pos       pos
        'origScope origScope
        'origGroup origGroup
        'isRO      isRO
        'wasMod    wasMod
        'shared    shared
      )
      if(isCallable('hiRegTimer) then
        errset(hiRegTimer("propPlusDoSwitchToPe()" 0))
      else
        propPlusDoSwitchToPe()
      )
    )
    t
  )
)

procedure(propPlusDoSwitchToPe()
  prog((s req f win objId origSel pos origScope origGroup isRO wasMod shared
        shouldApply targetObj curSel)
    s = propPlusState
    req = s->pendingToPe
    s->pendingToPe = nil
    unless(req
      s->switching = nil
      return(nil)
    )
    win = req->win
    objId = req->objId
    origSel = req->origSel
    pos = req->pos
    origScope = req->origScope
    origGroup = req->origGroup
    isRO = req->isRO
    wasMod = req->wasMod
    shared = req->shared

    when(boundp('schObjPropForm) && (f = schObjPropForm) &&
         type(f) == 'formStruct && car(errset(hiIsFormDisplayed(f)))
      unless(pos
        pos = propPlusValidPos(car(errset(hiGetFormLocation(f))))
      )
      shouldApply = and(!isRO propPlusAutoSync or(wasMod propPlusSchFormModifiedP(f)))
      if(shouldApply then
        errset(hiFormDone(f))
      else
        errset(hiFormCancel(f))
      )
      ;; Validation guard: if schObjPropForm refused to close, abort switch!
      when(car(errset(hiIsFormDisplayed(f)))
        s->switching = nil
        return(nil)
      )
    )

    ;; Resolve live target object (handles master swap / raw shapes / empty sel)
    curSel = if(win && windowp(win) then car(errset(geGetSelSet(win))) else nil)
    targetObj = cond(
      (dbobjectp(objId) objId)
      (listp(curSel) && dbobjectp(car(curSel)) car(curSel))
      (listp(origSel) && dbobjectp(car(origSel)) car(origSel))
      (t nil)
    )
    when(win && windowp(win) && isCallable('hiRedraw)
      errset(hiRedraw(win))
    )
    propPlusOpenPeForTarget(
      win targetObj
      if(curSel then curSel else origSel)
      pos origScope origGroup shared
    )
    s->switching = nil
    return(t)
  )
)

;; Button callback inside _peForm<N> ("Standard Q")
procedure(propPlusSwitchToSch(peSym)
  let((s)
    s = propPlusState
    when(!s->switching && symbolp(peSym)
      s->switching = t
      s->pendingToSch = peSym
      if(isCallable('hiRegTimer) then
        errset(hiRegTimer("propPlusDoSwitchToSch()" 0))
      else
        propPlusDoSwitchToSch()
      )
    )
    t
  )
)

procedure(propPlusDoSwitchToSch()
  prog((s peSym pf meta pos obj win cv isRO wasMod shouldApply shared
        scopeFld targetScope oldPl validSel savedFP f steps maxSteps)
    s = propPlusState
    peSym = s->pendingToSch
    s->pendingToSch = nil
    unless(symbolp(peSym) && boundp(peSym) && (pf = symeval(peSym)) && type(pf) == 'formStruct
      s->switching = nil
      return(nil)
    )
    meta = if(tablep(s->peMeta) then s->peMeta[peSym] else nil)
    pos = propPlusValidPos(car(errset(hiGetFormLocation(pf))))
    obj = cond(
      (dbobjectp(pf->_dbObject) pf->_dbObject)
      (meta && dbobjectp(meta->targetObj) meta->targetObj)
      (t nil)
    )
    win = if(meta && windowp(meta->win) then meta->win else propPlusActiveWindow())
    cv = if(win && windowp(win) then car(errset(geGetEditCellView(win))) else nil)
    isRO = propPlusIsReadOnlyP(obj cv)
    wasMod = propPlusPeFormModifiedP(pf meta)
    shared = if(!propPlusAutoSync && wasMod then propPlusCaptureSharedFromPe(pf) else nil)
    shouldApply = and(!isRO propPlusAutoSync wasMod)

    ;; Capture Apply To scope to sync back into schObjPropForm->objScope
    scopeFld = meta && meta->scopeSym && get(pf meta->scopeSym)
    targetScope = cond(
      (scopeFld && propPlusScopeIsAllP(scopeFld->value) "all selected")
      (scopeFld "only current")
      (meta && stringp(meta->origObjScope) meta->origObjScope)
      (t nil)
    )

    ;; Commit (runs propPlusPeDoneWrapper when hooked, including homogeneous batch
    ;; apply and Instance Name fix) or cancel cleanly without dirtying DB.
    when(car(errset(hiIsFormDisplayed(pf)))
      oldPl = if(boundp('_plForm) then _plForm else nil)
      _plForm = peSym
      if(shouldApply then
        errset(hiFormDone(pf))
      else
        errset(hiFormCancel(pf))
      )
      when(oldPl && oldPl != peSym
        _plForm = oldPl
      )
      ;; Validation guard: if _peForm refused to close, abort switch!
      when(car(errset(hiIsFormDisplayed(pf)))
        s->switching = nil
        return(nil)
      )
    )
    when(tablep(s->peMeta)
      remove(peSym s->peMeta)
    )

    when(win && windowp(win)
      errset(hiSetCurrentWindow(win))
      when(isCallable('hiRedraw)
        errset(hiRedraw(win))
      )
      ;; Restore selection cleanly (preserve multi-selection if present)
      cond(
        (dbobjectp(obj) && obj~>objType == "cellView"
          errset(geDeselectAll(win))
        )
        (meta && listp(meta->origSel) && cdr(meta->origSel)
          validSel = setof(o meta->origSel dbobjectp(o))
          when(dbobjectp(obj) && !member(obj validSel)
            validSel = cons(obj validSel)
          )
          when(validSel
            errset(geDeselectAll(win))
            foreach(o validSel
              errset(geSelectObject(o))
            )
          )
        )
        (dbobjectp(obj)
          errset(geDeselectAll(win))
          errset(geSelectObject(obj))
        )
      )
    )

    ;; Open Standard Q (schObjPropForm) at the exact same screen coordinates
    savedFP = propPlusSetTempPlacement(pos)
    when(pos
      errset(hiStoreFormLocation('schObjPropForm pos))
      errset(hiSetFormPosition(pos))
    )
    propPlusCallOrigQ()
    propPlusRestorePlacement(savedFP)

    when(boundp('schObjPropForm) && (f = schObjPropForm) &&
         type(f) == 'formStruct && car(errset(hiIsFormDisplayed(f)))
      ;; Navigate back to exact object when multi-selection is active
      when(dbobjectp(obj) && obj~>objType != "cellView" &&
           dbobjectp(f~>objId) && f~>objId != obj &&
           meta && listp(meta->origSel) && cdr(meta->origSel) &&
           isCallable('schObjPropOrder)
        maxSteps = length(meta->origSel)
        steps = 0
        while(steps < maxSteps && f~>objId != obj
          errset(schObjPropOrder('next))
          steps = steps + 1
        )
      )
      ;; Sync Apply To scope back into schObjPropForm
      when(stringp(targetScope) && f->objScope &&
           member(targetScope f->objScope->choices) &&
           f->objScope->value != targetScope
        errset(f->objScope->value = targetScope)
        when(isCallable('schObjectScopeCB)
          errset(schObjectScopeCB())
        )
      )
      when(shared && !propPlusAutoSync
        propPlusApplySharedTransfer(f shared)
      )
      propPlusEnsureSchFormButton()
    )
    s->switching = nil
    return(t)
  )
)

;; ----------------------------------------------------------------------------
;; 8. User Entrypoints & Shared <Key>q Handler
;; ----------------------------------------------------------------------------

;; Open Property+ (geQuerySelSet) directly for current selection or CellView.
procedure(propPlusOpen(@optional win)
  prog((w sel targetObj pos)
    w = if(win && windowp(win) then win else propPlusActiveWindow())
    unless(w && windowp(w)
      warn("Property+: Open or focus a schematic or symbol window first.\n")
      return(nil)
    )
    ;; If schObjPropForm is already displayed, perform seamless in-place switch!
    when(boundp('schObjPropForm) && schObjPropForm &&
         type(schObjPropForm) == 'formStruct && car(errset(hiIsFormDisplayed(schObjPropForm)))
      return(propPlusSwitchToPe())
    )
    sel = car(errset(geGetSelSet(w)))
    targetObj = if(listp(sel) && dbobjectp(car(sel)) then car(sel) else nil)
    pos = nil
    return(propPlusOpenPeForTarget(w targetObj sel pos nil nil nil))
  )
)

;; Shared <Key>q handler (registered at priority 90 -- after CNote=20 & VPWL=50).
;; In "standard" mode (default): schedules Property+ button injection and
;; returns nil so stock schHiObjectProperty() (or user's original 'q') runs.
;; In "property_plus" mode: opens Property+ directly and returns t.
procedure(propPlusHandleQ(win sel)
  if(!propPlusState->installed then
    nil
  else
    if(propPlusDefaultMode == "property_plus" && propPlusIsSchematicWindow(win) then
      propPlusOpen(win)
      t
    else
      when(isCallable('hiRegTimer)
        errset(hiRegTimer("propPlusEnsureSchFormButton()" 0))
      )
      nil
    )
  )
)

procedure(propPlusStandaloneQ()
  let((win sel)
    win = propPlusActiveWindow()
    sel = if(win then car(errset(geGetSelSet(win))) else nil)
    unless(propPlusHandleQ(win sel)
      propPlusCallOrigQ()
      propPlusEnsureSchFormButton()
    )
  )
  t
)

;; ----------------------------------------------------------------------------
;; 9. Settings Toggles, Status & Pure-ASCII Native Help
;; ----------------------------------------------------------------------------

procedure(propPlusSyncMenuLabels()
  let((syncLbl modeLbl reflowLbl items)
    syncLbl = sprintf(nil "Auto-Sync Edits on Switch [%s]"
      if(propPlusAutoSync then "ON" else "OFF"))
    modeLbl = sprintf(nil "Default 'q' Target [%s]"
      if(propPlusDefaultMode == "property_plus" then "Property+" else "Standard Q"))
    reflowLbl = sprintf(nil "Auto-Reflow 'q' on Resize [%s]"
      if(propPlusAutoReflow then "ON" else "OFF"))
    when(isCallable('avsSetMenuItemText)
      errset(avsSetMenuItemText('propPlusItemAutoSync syncLbl))
      errset(avsSetMenuItemText('propPlusItemDefMode modeLbl))
      errset(avsSetMenuItemText('propPlusItemReflow reflowLbl))
    )
    when(!propPlusState->useAvsMenu && boundp('propPlusMenu) && propPlusMenu &&
         isCallable('hiGetMenuItems) && isCallable('hiSetMenuItemText)
      items = car(errset(hiGetMenuItems(propPlusMenu)))
      when(listp(items) && member('propPlusItemAutoSync items)
        errset(hiSetMenuItemText(propPlusMenu 'propPlusItemAutoSync syncLbl))
      )
      when(listp(items) && member('propPlusItemDefMode items)
        errset(hiSetMenuItemText(propPlusMenu 'propPlusItemDefMode modeLbl))
      )
      when(listp(items) && member('propPlusItemReflow items)
        errset(hiSetMenuItemText(propPlusMenu 'propPlusItemReflow reflowLbl))
      )
    )
    t
  )
)

procedure(propPlusToggleAutoReflow()
  propPlusAutoReflow = !propPlusAutoReflow
  propPlusSyncMenuLabels()
  if(propPlusAutoReflow then
    propPlusReflowSchFormNow()
    propPlusStartResizeWatcher()
  else
    propPlusState->reflowTimerActive = nil
    propPlusReflowSchFormNow(t)
  )
  printf("Property+: Auto-Reflow 'q' on Resize is now %s.
"
    if(propPlusAutoReflow then "ON" else "OFF"))
  propPlusAutoReflow
)

procedure(propPlusToggleAutoSync()
  propPlusAutoSync = !propPlusAutoSync
  propPlusSyncMenuLabels()
  printf("Property+: Auto-Sync Edits on Switch is now %s.\n"
    if(propPlusAutoSync then "ON" else "OFF"))
  propPlusAutoSync
)

procedure(propPlusToggleDefaultMode()
  propPlusDefaultMode = if(propPlusDefaultMode == "property_plus" then "standard" else "property_plus")
  propPlusSyncMenuLabels()
  printf("Property+: Default 'q' target is now %s.\n"
    if(propPlusDefaultMode == "property_plus" then "Property+" else "Standard Q"))
  propPlusDefaultMode
)

procedure(propPlusRefresh()
  propPlusEnsureSchFormButton()
  when(propPlusState->useAvsQ && isCallable('avsRegisterQHandler)
    errset(avsRegisterQHandler('property_plus 'propPlusHandleQ 90))
  )
  propPlusSyncMenuLabels()
  printf("Property+: hooks and button refreshed.\n")
  t
)

procedure(propPlusStatusText()
  let((win sel schReady peOpen homoCnt lines)
    win = propPlusActiveWindow()
    sel = if(win then car(errset(geGetSelSet(win))) else nil)
    schReady = and(
      boundp('schObjPropForm)
      schObjPropForm
      type(schObjPropForm) == 'formStruct
      get(schObjPropForm 'propPlusBtn) != nil
    )
    peOpen = length(propPlusDisplayedPeFormSyms())
    homoCnt = if(listp(sel) && dbobjectp(car(sel)) then
      let((ht) ht = propPlusHomogeneousTargets(sel car(sel)) if(ht then length(ht) else 0))
    else
      0
    )
    lines = list(
      "Property+ (v1.2) - Status"
      ""
      sprintf(nil "Installed             : %s" if(propPlusState->installed then "YES" else "NO"))
      sprintf(nil "Loader Mode           : %s" if(propPlusState->useAvsMenu then "AwesomeSkills Unified" else "Standalone"))
      sprintf(nil "Default 'q' Target    : %s" if(propPlusDefaultMode == "property_plus" then "Property+" else "Standard Q"))
      sprintf(nil "Auto-Sync on Switch   : %s" if(propPlusAutoSync then "ON (apply/sync in-place)" else "OFF (memory field transfer)"))
      sprintf(nil "Auto-Reflow on Resize : %s" if(propPlusAutoReflow then "ON (responsive 2D stretch)" else "OFF"))
      sprintf(nil "Standard Q Button     : %s" if(schReady then "Injected on schObjPropForm" else "Armed (injects on first 'q')"))
      sprintf(nil "Open Property+ Forms  : %d" peOpen)
      sprintf(nil "Current Selection     : %d object(s)%s"
        if(listp(sel) then length(sel) else 0)
        if(homoCnt >= 2 then sprintf(nil " (homogeneous batch ready: %d)" homoCnt) else ""))
    )
    buildString(lines "\n")
  )
)

procedure(propPlusShowStatus()
  let((txt)
    txt = propPlusStatusText()
    printf("\n%s\n\n" txt)
    when(propPlusUiReadyP() && isCallable('hiDisplayAppDBox)
      errset(hiDisplayAppDBox(
        ?name         'propPlusStatusBox
        ?dboxBanner   "Property+ Status"
        ?dboxText     txt
        ?dialogType   if(boundp('hicInformationDialog) then hicInformationDialog else 3)
        ?dialogStyle  'modeless
        ?buttonLayout 'Close
      ))
    )
    t
  )
)

procedure(propPlusHelpText()
  buildString(list(
    "Property+ (v1.2)"
    ""
    "Embeds Cadence Virtuoso's hidden raw property editor (geQuerySelSet())"
    "directly inside the standard Schematic / Symbol 'q' dialog with seamless"
    "bidirectional in-place switching, unified state sync, and homogeneous"
    "multi-select batch apply."
    ""
    "Native Workflow:"
    "  1. Select any label, note, instance, wire, pin, or shape (or nothing"
    "     for CellView properties) and press 'q'."
    "  2. Click 'Property+' at the top-right of Edit Object Properties to"
    "     switch in-place to the raw Property Editor (geQuerySelSet)."
    "  3. Remap text/shape color via 'layer' (LPP), or edit orient, xy, mag,"
    "     labelType, purpose, status, and raw DB properties."
    "  4. Click 'Standard Q' at the top-right of Property+ to switch back"
    "     in-place with all shared and exclusive edits synchronized."
    ""
    "Homogeneous Multi-Select Batch Apply:"
    "  - When 2+ objects of the EXACT same type are selected (e.g. multiple"
    "    labels or multiple instances), Property+ displays 'Apply To' synced"
    "    with Standard Q ('only current' / 'all selected (N)')."
    "  - Mixed-type selections strictly stay single-object (batch disabled)."
    "  - Only edited batch-safe attributes and DB properties propagate on"
    "    OK / Apply / Standard Q; unique fields (xy, bBox, Name) stay intact."
    ""
    "Responsive Resize Reflow:"
    "  - Dragging Edit Object Properties wider automatically stretches frames,"
    "    CDF / User Property / Basic / Note Text input boxes and right-pins"
    "    the Display column (fixes Virtuoso's legacy fixed-width 2D form)."
    ""
    "Tips:"
    "  - Works in Schematic, Symbol, Edit-In-Place (EIP), and Read-Only views."
    "  - Safely coexists with CNote (priority 20) and VPWL Visual Editor (50)."
    "  - Run propPlusOpen() in CIW to open Property+ directly anytime."
    "  - Run propPlusUninstall() in CIW to restore stock Virtuoso UI cleanly."
  ) "\n")
)

procedure(propPlusShowHelp()
  let((txt)
    txt = propPlusHelpText()
    printf("\n=== Property+ Help ===\n%s\n\n" txt)
    when(propPlusUiReadyP() && isCallable('hiDisplayAppDBox)
      errset(hiDisplayAppDBox(
        ?name         'propPlusHelpBox
        ?dboxBanner   "Property+ - Help"
        ?dboxText     txt
        ?dialogType   if(boundp('hicInformationDialog) then hicInformationDialog else 3)
        ?dialogStyle  'modeless
        ?buttonLayout 'Close
      ))
    )
    t
  )
)

;; ----------------------------------------------------------------------------
;; 10. AwesomeSkills Unified Menu & Standalone Fallback (Calibre / PDK Safe)
;; ----------------------------------------------------------------------------

procedure(propPlusUnifiedMenuItems()
  let((syncLbl modeLbl reflowLbl)
    syncLbl = sprintf(nil "Auto-Sync Edits on Switch [%s]"
      if(propPlusAutoSync then "ON" else "OFF"))
    modeLbl = sprintf(nil "Default 'q' Target [%s]"
      if(propPlusDefaultMode == "property_plus" then "Property+" else "Standard Q"))
    reflowLbl = sprintf(nil "Auto-Reflow 'q' on Resize [%s]"
      if(propPlusAutoReflow then "ON" else "OFF"))
    list(
      list('propPlusItemOpen "Open Property+ (Selected / CellView)" "propPlusOpen()")
      'sep
      list('submenu 'propPlusSettingsSub "Settings"
        list(
          list('propPlusItemAutoSync syncLbl "propPlusToggleAutoSync()")
          list('propPlusItemDefMode  modeLbl "propPlusToggleDefaultMode()")
          list('propPlusItemReflow   reflowLbl "propPlusToggleAutoReflow()")
          list('propPlusItemRefresh  "Refresh Hooks / Button" "propPlusRefresh()")
          list('propPlusItemStatus   "Status..." "propPlusShowStatus()")
          'sep
          list('propPlusItemDisable  "Disable This Skill" "avsDefer(\"avsDisableSkill('property_plus)\")")
        )
      )
    )
  )
)

procedure(propPlusEnsureStandaloneMenu()
  prog((syncLbl modeLbl items)
    unless(propPlusUiReadyP() && isCallable('hiCreatePulldownMenu) && isCallable('hiCreateMenuItem)
      return(nil)
    )
    when(boundp('propPlusMenu) && propPlusMenu && isCallable('hiIsMenu) && car(errset(hiIsMenu(propPlusMenu)))
      propPlusSyncMenuLabels()
      return(propPlusMenu)
    )
    syncLbl = sprintf(nil "Auto-Sync Edits on Switch [%s]"
      if(propPlusAutoSync then "ON" else "OFF"))
    modeLbl = sprintf(nil "Default 'q' Target [%s]"
      if(propPlusDefaultMode == "property_plus" then "Property+" else "Standard Q"))
    items = list(
      hiCreateMenuItem(?name 'propPlusItemOpen     ?itemText "Open Property+ (Selected / CellView)" ?callback "propPlusOpen()")
      hiCreateSeparatorMenuItem(?name 'propPlusSep1)
      hiCreateMenuItem(?name 'propPlusItemAutoSync ?itemText syncLbl ?callback "propPlusToggleAutoSync()")
      hiCreateMenuItem(?name 'propPlusItemDefMode  ?itemText modeLbl ?callback "propPlusToggleDefaultMode()")
      hiCreateMenuItem(?name 'propPlusItemReflow   ?itemText sprintf(nil "Auto-Reflow 'q' on Resize [%s]" if(propPlusAutoReflow then "ON" else "OFF")) ?callback "propPlusToggleAutoReflow()")
      hiCreateMenuItem(?name 'propPlusItemRefresh  ?itemText "Refresh Hooks / Button" ?callback "propPlusRefresh()")
      hiCreateMenuItem(?name 'propPlusItemStatus   ?itemText "Status..." ?callback "propPlusShowStatus()")
      hiCreateSeparatorMenuItem(?name 'propPlusSep2)
      hiCreateMenuItem(?name 'propPlusItemHelp     ?itemText "Help / About..." ?callback "propPlusShowHelp()")
      hiCreateMenuItem(?name 'propPlusItemUninst   ?itemText "Uninstall Property+" ?callback "hiRegTimer(\"propPlusUninstall()\" 0)")
    )
    car(errset(hiCreatePulldownMenu('propPlusMenu "Property+" items)))
    return(if(boundp('propPlusMenu) then propPlusMenu else nil))
  )
)

procedure(propPlusMenuTrigger(args)
  let((menu vt saved orig multi origMenus)
    if(!propPlusState->installed || propPlusState->useAvsMenu then
      nil
    else
      menu = propPlusEnsureStandaloneMenu()
      vt = if(listp(args) && stringp(args->viewType) then args->viewType else "schematic")
      saved = assoc(vt propPlusState->origMenuTrigs)
      orig = if(saved then cadr(saved) else nil)
      multi = if(saved then cadddr(saved) else t)
      if(!multi && orig && orig != 'propPlusMenuTrigger && isCallable(orig) then
        origMenus = funcall(orig args)
        cond(
          (!listp(origMenus) list(menu))
          (member(menu origMenus) || member('propPlusMenu origMenus) origMenus)
          (t append(origMenus list(menu)))
        )
      else
        if(menu then list(menu) else nil)
      )
    )
  )
)

procedure(propPlusRemoveStandaloneMenu()
  let((s ai ka km kp saved wins menus idx)
    s = propPlusState
    when(isCallable('deGetAppInfo) && isCallable('deUnRegUserTriggers) && isCallable('deRegUserTriggers)
      foreach(vt '("schematic" "schematicSymbol")
        ai = car(errset(deGetAppInfo(vt)))
        when(ai && (ai->userMenuTrigger == 'propPlusMenuTrigger || member('propPlusMenuTrigger ai->userMenuTrigList))
          saved = assoc(vt s->origMenuTrigs)
          ka = or(copy(ai->userAppTrigList) when(ai->userAppTrigger list(ai->userAppTrigger)))
          km = or(
            remove('propPlusMenuTrigger copy(ai->userMenuTrigList))
            when(ai->userMenuTrigger && ai->userMenuTrigger != 'propPlusMenuTrigger list(ai->userMenuTrigger))
            when(saved copy(caddr(saved)))
          )
          kp = or(copy(ai->userPostInstallTrigList) when(ai->userPostInstallTrigger list(ai->userPostInstallTrigger)))
          errset(deUnRegUserTriggers(vt))
          foreach(tr ka when(tr errset(deRegUserTriggers(vt tr nil nil))))
          foreach(tr km when(tr errset(deRegUserTriggers(vt nil tr nil))))
          foreach(tr kp when(tr errset(deRegUserTriggers(vt nil nil tr))))
        )
      )
    )
    s->triggersSaved = nil
    s->origMenuTrigs = nil
    when(isCallable('hiGetWindowList) && isCallable('hiGetBannerMenus) && isCallable('hiDeleteBannerMenu)
      wins = car(errset(hiGetWindowList()))
      foreach(w wins
        menus = car(errset(hiGetBannerMenus(w)))
        when(listp(menus) && (idx = propPlusIdx('propPlusMenu menus))
          errset(hiDeleteBannerMenu(w idx))
        )
      )
    )
    when(boundp('propPlusMenu) && propPlusMenu && isCallable('hiIsMenu) && isCallable('hiDeleteMenu) &&
         car(errset(hiIsMenu(propPlusMenu)))
      errset(hiDeleteMenu(propPlusMenu))
      propPlusMenu = nil
    )
    t
  )
)

procedure(propPlusRemoveStandaloneBindKeys()
  let((s cur)
    s = propPlusState
    when(isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      foreach(e s->origBindKeys
        when(stringp(car(e)) && stringp(cadr(e))
          cur = car(errset(hiGetBindKey(car(e) "<Key>q")))
          when(cur == "propPlusStandaloneQ()"
            errset(hiSetBindKey(car(e) "<Key>q" cadr(e)))
          )
        )
      )
    )
    s->bindkeysSaved = nil
    s->origBindKeys = nil
    t
  )
)

;; ----------------------------------------------------------------------------
;; 11. Install / Enable / Disable / Uninstall Lifecycle
;; ----------------------------------------------------------------------------

procedure(propPlusInstall()
  let((s useAvsMenu useAvsQ menu ai curT curL origT multi wins menus hIdx
       raw trimmed prefixes saved orig)
    s = propPlusState
    useAvsMenu = and(boundp('avsUnifiedMenuActive) avsUnifiedMenuActive isCallable('avsRegisterSkill))
    useAvsQ = and(boundp('avsUnifiedMenuActive) avsUnifiedMenuActive isCallable('avsRegisterQHandler))
    s->installed = t
    s->switching = nil

    if(useAvsMenu then
      propPlusRemoveStandaloneMenu()
      s->useAvsMenu = t
      avsRegisterSkill(list(nil
        'id          'property_plus
        'label       "Property+"
        'version     "1.2"
        'description "In-place geQuerySelSet() toggle inside standard 'q' properties"
        'itemsFn     'propPlusUnifiedMenuItems
        'enableFn    'propPlusEnable
        'disableFn   'propPlusDisable
        'helpText    propPlusHelpText()
        'viewTypes   list("schematic" "schematicSymbol")
        'enabled     t
      ))
    else
      s->useAvsMenu = nil
      when(propPlusUiReadyP()
        menu = propPlusEnsureStandaloneMenu()
        when(isCallable('deGetAppInfo) && isCallable('deRegUserTriggers)
          foreach(vt '("schematic" "schematicSymbol")
            ai = car(errset(deGetAppInfo(vt)))
            when(ai
              curT = ai->userMenuTrigger
              curL = ai->userMenuTrigList
              unless(assoc(vt s->origMenuTrigs)
                origT = if(curT && curT != 'propPlusMenuTrigger then curT else nil)
                s->origMenuTrigs = cons(
                  list(vt origT remove('propPlusMenuTrigger copy(curL)) t)
                  s->origMenuTrigs
                )
              )
              unless(curT == 'propPlusMenuTrigger || member('propPlusMenuTrigger curL)
                errset(deRegUserTriggers(vt nil 'propPlusMenuTrigger nil))
              )
              ai = car(errset(deGetAppInfo(vt)))
              origT = cadr(assoc(vt s->origMenuTrigs))
              multi = if(origT then (member(origT ai->userMenuTrigList) != nil) else t)
              s->origMenuTrigs = cons(
                list(vt origT caddr(assoc(vt s->origMenuTrigs)) multi)
                setof(e s->origMenuTrigs car(e) != vt)
              )
            )
          )
          s->triggersSaved = t
        )
        when(menu && isCallable('hiGetWindowList) && isCallable('hiGetBannerMenus) && isCallable('hiInsertBannerMenu)
          wins = car(errset(hiGetWindowList()))
          foreach(w wins
            when(propPlusIsSchematicWindow(w)
              menus = car(errset(hiGetBannerMenus(w)))
              when(listp(menus) && !member('propPlusMenu menus)
                hIdx = propPlusIdx('ciwvHelpMenu menus)
                errset(hiInsertBannerMenu(w menu if(hIdx then hIdx else length(menus))))
              )
            )
          )
        )
      )
    )

    if(useAvsQ then
      propPlusRemoveStandaloneBindKeys()
      s->useAvsQ = t
      avsRegisterQHandler('property_plus 'propPlusHandleQ 90)
    else
      s->useAvsQ = nil
      when(propPlusUiReadyP() && isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
        if(isCallable('hiGetBindKeyPrefixList) then
          raw = car(errset(hiGetBindKeyPrefixList()))
          trimmed = mapcar('propPlusTrim setof(p raw stringp(p)))
          prefixes = setof(c '("Schematics" "Schematics XL" "Schematics_XL" "Symbol" "Symbol XL") member(c trimmed))
        else
          prefixes = '("Schematics")
        )
        when(null(prefixes) prefixes = '("Schematics"))
        unless(s->bindkeysSaved
          saved = nil
          foreach(pref prefixes
            orig = car(errset(hiGetBindKey(pref "<Key>q")))
            when(stringp(orig) && orig != "propPlusStandaloneQ()"
              saved = cons(list(pref orig) saved)
            )
          )
          s->origBindKeys = reverse(saved)
          s->bindkeysSaved = t
        )
        foreach(pref prefixes
          errset(hiSetBindKey(pref "<Key>q" "propPlusStandaloneQ()"))
        )
      )
    )

    propPlusEnsureSchFormButton()
    printf("Property+ installed (%s).\n"
      if(useAvsMenu then "press 'q' and click Property+, or use AwesomeSkills -> Property+"
        else "press 'q' and click Property+, or use Property+ menu"))
    t
  )
)

procedure(propPlusEnable()
  propPlusInstall()
)

procedure(propPlusDisable()
  let((s)
    s = propPlusState
    s->installed = nil
    s->switching = nil
    s->pendingToPe = nil
    s->pendingToSch = nil
    s->reflowTimerActive = nil
    when(boundp('schObjPropForm) && schObjPropForm && type(schObjPropForm) == 'formStruct &&
         car(errset(hiIsFormDisplayed(schObjPropForm))) && s->reflowLastDelta && s->reflowLastDelta > 0
      propPlusApplySchReflow(schObjPropForm 0)
    )
    s->reflowBaseMap = nil
    s->reflowFldMap = nil
    s->reflowPlan = nil
    s->reflowLastFields = nil
    s->reflowFastTicks = 0
    s->reflowLastObjId = nil
    s->reflowLastDelta = 0
    propPlusUnhookSchMapCB()
    propPlusStripPeButtons()
    when(s->useAvsQ && isCallable('avsUnregisterQHandler)
      errset(avsUnregisterQHandler('property_plus))
    )
    propPlusRemoveStandaloneBindKeys()
    propPlusRemoveStandaloneMenu()
    when(s->useAvsMenu && isCallable('avsMarkSkillDisabled)
      errset(avsMarkSkillDisabled('property_plus))
    )
    s->useAvsQ = nil
    s->useAvsMenu = nil
    t
  )
)

procedure(propPlusUninstall()
  propPlusDisable()
  printf("Property+ uninstalled cleanly.\n")
  t
)

propPlusInstall()
