;; VPWL Visual Waveform Editor for Cadence Virtuoso Studio IC25.1
;; Load: load("/path/to/vpwl_visual_editor.il") | Uninstall: vpwlVisUninstall()

;; 1. Reload-safe State
unless(boundp('vpwlVisInterceptQ) vpwlVisInterceptQ = t)
unless(boundp('vpwlVisThemeOverride) vpwlVisThemeOverride = nil)
unless(boundp('vpwlVisState) vpwlVisState = list(nil 'ipcBuf "" 'multiMenuTriggers t))

;; 2. Utilities
procedure(vpwlVisModSpecs()
 '(("td" "time" nil)
   ("vo" "voltage" nil)
   ("scale" "none" nil)
   ("stretch" "none" nil)
   ("pwlperiod" "time" nil)
   ("twidth" "time" nil)
   ("edgetype" "cyclic" ("" "linear" "halfsine"))
   ("vdc" "voltage" nil)
   ("abstime" "cyclic" ("" "1" "0"))
   ("rms" "voltage" nil)
   ("fundname" "raw" nil)
   ("pwlfilter" "cyclic" ("" "none" "nrc"))
   ("rolloff" "none" nil)
   ("pwlbandwidth" "frequency" nil)))

procedure(vpwlVisMods() mapcar('car vpwlVisModSpecs()))
procedure(vpwlVisP(cdf nm) cdf && cdfFindParamByName(cdf nm))
procedure(vpwlVisIdx(item lst) let((m) when((m = member(item lst)) length(lst) - length(m))))

procedure(vpwlVisProps()
 let((res)
  res = cons("delay" vpwlVisMods())
  for(i 1 50 res = cons(sprintf(nil "t%d" i) cons(sprintf(nil "v%d" i) res)))
  cons("tvpairs" res)))

procedure(vpwlVisStr(v)
 cond((stringp(v) v) (symbolp(v) get_pname(v)) (fixp(v) sprintf(nil "%d" v))
  (numberp(v) sprintf(nil "%.15g" float(v))) (t "")))

procedure(vpwlVisTrim(str)
 let((s len a b)
  s = vpwlVisStr(str) len = strlen(s) a = 1 b = len
  while(a <= len && index(" \t\n\r" substring(s a 1)) a = a + 1)
  while(b >= a && index(" \t\n\r" substring(s b 1)) b = b - 1)
  if(a > b then "" else substring(s a b - a + 1))))

procedure(vpwlVisParseNum(str @optional unit)
 let((s c len base r)
  when(unit != "raw" && (s = vpwlVisTrim(str)) != ""
   c = buildString(parseString(s " \t\n\r") "")
   if((r = errset(cdfParseFloatString(c))) && numberp(car(r)) then
    list(if(c == "-0" then "0" else c) float(car(r)))
   else
    len = strlen(c)
    base = cond(
     (unit == "time" && len > 3 && lowerCase(substring(c len - 2 3)) == "sec"
      substring(c 1 len - 3))
     (unit == "time" && len > 1 && lowerCase(substring(c len 1)) == "s"
      substring(c 1 len - 1))
     (unit == "voltage" && len > 1 && lowerCase(substring(c len 1)) == "v"
      substring(c 1 len - 1))
     (unit == "frequency" && len > 2 && lowerCase(substring(c len - 1 2)) == "hz"
      substring(c 1 len - 2))
     (t c))
    when(base && (len = strlen(base)) > 3 && lowerCase(substring(base len - 2 3)) == "meg"
     base = strcat(substring(base 1 len - 3) "M"))
    when(base && base != "" && (r = errset(cdfParseFloatString(base))) && numberp(car(r))
     list(if(base == "-0" then "0" else base) float(car(r))))))))

procedure(vpwlVisNum(str @optional unit)
 let((p) when((p = vpwlVisParseNum(str unit)) cadr(p))))

procedure(vpwlVisNorm(str @optional unit)
 let((s p)
  if((s = vpwlVisTrim(str)) == "" then ""
  else if(unit == "raw" then s
  else if((p = vpwlVisParseNum(s unit)) then car(p)
  else s)))))

procedure(vpwlVisJStr(str)
 let((s i ch acc)
  s = vpwlVisStr(str) acc = list("\"")
  for(i 1 strlen(s)
   ch = substring(s i 1)
   acc = cons(cond((ch == "\\" "\\\\") (ch == "\"" "\\\"") (ch == "\n" "\\n")
    (ch == "\r" "\\r") (ch == "\t" "\\t") (t ch)) acc))
  buildString(reverse(cons("\"" acc)) "")))

procedure(vpwlVisJNum(v)
 let((f) if(numberp(v) && (f = float(v)) == f && abs(f) < 1e308 then sprintf(nil "%.15g" f) else "null")))

procedure(vpwlVisEnvGet(tool var)
 let((r) when(envIsVal(tool var) && (r = errset(envGetVal(tool var))) car(r))))

procedure(vpwlVisThemeFromStr(s)
 let((lo)
  when(stringp(s) && (lo = lowerCase(vpwlVisTrim(s))) != ""
   cond((rexMatchp("light" lo) "light") (rexMatchp("dark" lo) "dark") (t nil)))))

procedure(vpwlVisDetectTheme()
 prog((ov r t1 path p line buf)
  when(boundp('vpwlVisThemeOverride) && (ov = vpwlVisThemeFromStr(vpwlVisThemeOverride)) return(ov))
  when(getd('_hiIsInDarkColorScheme) && (r = errset(_hiIsInDarkColorScheme()))
   return(if(car(r) then "dark" else "light")))
  when(getd('_hiGetStyleColorScheme) && (r = errset(_hiGetStyleColorScheme()))
   when((t1 = vpwlVisThemeFromStr(car(r))) return(t1)))
  when((t1 = vpwlVisThemeFromStr(getShellEnvVar("CDS_STYLE_THEME"))) return(t1))
  when(lowerCase(vpwlVisTrim(getShellEnvVar("CDS_AUTO_LIGHT_THEME"))) == "all" return("light"))
  foreach(pair '(("ui" "colorTheme") ("ui" "theme") ("graphic" "darkThemeService"))
   when((t1 = vpwlVisThemeFromStr(vpwlVisEnvGet(car(pair) cadr(pair)))) return(t1)))
  when(envIsVal("ui" "darkMode") && (r = errset(envGetVal("ui" "darkMode")))
   return(if(car(r) then "dark" else "light")))
  when((path = simplifyFilename("~/.cadence/ui/theme.json")) && isFile(path) &&
   (r = errset(infile(path))) && (p = car(r))
   buf = ""
   while(gets(line p) buf = strcat(buf line))
   errset(close(p))
   when((t1 = vpwlVisThemeFromStr(buf)) return(t1)))
  return("dark")))

;; 3. Instance Detection, CDF Read/Write, Snapshot & Revert
procedure(vpwlVisIsTargetInst(obj)
 let((r)
  and(dbobjectp(obj) obj~>objType == "inst" obj~>cellName == "vpwl"
   (r = errset(cdfGetInstCDF(obj))) vpwlVisP(car(r) "tvpairs") t)))

procedure(vpwlVisEditCV(inst)
 let((cv) dbobjectp(inst) && dbobjectp((cv = inst~>cellView)) && member(cv~>mode '("a" "w" "s"))))

procedure(vpwlVisCdfCb(instCDF cbStr)
 let((cdfgData cdfgForm)
  cdfgData = instCDF cdfgForm = nil
  when(cdfgData && stringp(cbStr) && cbStr != "" errsetstring(cbStr))))

procedure(vpwlVisRedraw(inst)
 let((cv app r w0)
  when(dbobjectp(inst)
   cv = inst~>cellView
   foreach(w hiGetWindowList()
    app = hiGetAppType(w)
    when(app && app != "Command Interpreter" && (r = errset(geGetWindowCellView(w))) && car(r) == cv
     hiRedraw(w))))
  when((w0 = vpwlVisState->win) && windowp(w0) errset(hiRedraw(w0))) t))

procedure(vpwlVisTvp(cdf)
 let((p v)
  v = (p = vpwlVisP(cdf "tvpairs")) && p~>value
  max(1 min(50 cond((fixp(v) v) (numberp(v) fix(v)) (stringp(v) atoi(v)) (t 2))))))

procedure(vpwlVisCaptureSnapshot(inst)
 let((cdf tracked cdfMap dbProps p)
  cdf = cdfGetInstCDF(inst) tracked = vpwlVisProps()
  foreach(nm tracked when((p = vpwlVisP(cdf nm)) cdfMap = cons(list(nm p~>value) cdfMap)))
  foreach(pr copy(inst~>prop)
   when(member(pr~>name tracked) dbProps = cons(list(pr~>name pr~>valueType pr~>value) dbProps)))
  list(nil 'inst inst 'cdfMap cdfMap 'dbProps dbProps 'origModCounter inst~>cellView~>modifiedCounter)))

procedure(vpwlVisApplyToInst(inst points modifiers)
 prog((cdf n tvpP i p nm m kind choices mE raw norm oldV defV isDef dP dV dDef chkP chkN
       tN prevT prevI prevS errMsg abE abP abVal isRel fltE fltP fltVal effFilter tNorm vNorm)
  cond(
   (!dbobjectp(inst) return(list(nil 0 "Target vpwl instance is no longer valid")))
   (!vpwlVisEditCV(inst) return(list(nil 0 "Schematic is read-only; switch to Edit mode first")))
   (!(cdf = cdfGetInstCDF(inst)) return(list(nil 0 "Could not read instance CDF")))
   (!listp(points) || !points return(list(nil 0 "At least 1 pair is required")))
   ((n = length(points)) > 50 return(list(nil 50 sprintf(nil "Max 50 pairs (got %d)" n))))
   (!(tvpP = vpwlVisP(cdf "tvpairs")) return(list(nil 0 "Instance lacks 'tvpairs' CDF param"))))
  ;; Determine effective abstime mode before validating timestamps
  abE = listp(modifiers) && assoc("abstime" modifiers)
  abVal = if(abE then vpwlVisTrim(vpwlVisStr(cadr(abE)))
   else (abP = vpwlVisP(cdf "abstime")) && vpwlVisTrim(vpwlVisStr(abP~>value)))
  isRel = (abVal == "0")

  ;; Guard timestamps before mutating CDF (relative dt >= 0 when abstime=="0", ULP-tolerant monotonic otherwise)
  i = 1
  foreach(pt points
   unless(errMsg
    raw = vpwlVisNorm(car(pt) "time")
    when((tN = vpwlVisNum(raw "time"))
     if(isRel then
      when(tN < -1e-24
       errMsg = sprintf(nil "Negative relative delta time: t%d (%s) < 0" i raw))
     else
      if(prevT && tN < prevT - max(1e-24 1e-12 * max(abs(tN) abs(prevT))) then
       errMsg = sprintf(nil "Non-monotonic time: t%d (%s) < t%d (%s)" i raw prevI prevS)
      else when(!prevT || tN > prevT prevT = tN prevI = i prevS = raw)))))
   i = i + 1)
  when(errMsg return(list(nil 0 errMsg)))
  tvpP~>value = n
  when(n == tvpP~>defValue dbDeletePropByName(inst "tvpairs"))

  ;; Active pairs 1..n (storeDefault="no" cleanup) & stale cleanup (n+1)..50
  i = 1
  foreach(pt points
   nm = sprintf(nil "t%d" i)
   tNorm = vpwlVisNorm(car(pt) "time")
   when((p = vpwlVisP(cdf nm))
    if(tNorm == "" || tNorm == vpwlVisStr(p~>defValue) then
     p~>value = p~>defValue dbDeletePropByName(inst nm)
    else p~>value = tNorm))
   nm = sprintf(nil "v%d" i)
   vNorm = vpwlVisNorm(cadr(pt) "voltage")
   when((p = vpwlVisP(cdf nm))
    if(vNorm == "" || vNorm == vpwlVisStr(p~>defValue) then
     p~>value = p~>defValue dbDeletePropByName(inst nm)
    else p~>value = vNorm))
   i = i + 1)
  for(i (n + 1) 50
   foreach(pfx '("t" "v")
    nm = sprintf(nil "%s%d" pfx i)
    when((p = vpwlVisP(cdf nm)) p~>value = p~>defValue)
    dbDeletePropByName(inst nm)))

  ;; Modifiers (all 14 PWL-relevant params) & td callback cleanup
  when(listp(modifiers)
   fltE = assoc("pwlfilter" modifiers)
   fltVal = if(fltE then vpwlVisTrim(vpwlVisStr(cadr(fltE)))
    else (fltP = vpwlVisP(cdf "pwlfilter")) && vpwlVisTrim(vpwlVisStr(fltP~>value)))
   effFilter = if(member(fltVal '("none" "nrc")) then fltVal else "")
   foreach(spec vpwlVisModSpecs()
    m = car(spec) kind = cadr(spec) choices = caddr(spec)
    mE = assoc(m modifiers)
    when(mE || (member(m '("rolloff" "pwlbandwidth")) && fltE && effFilter != "nrc")
     raw = if(mE then vpwlVisStr(cadr(mE)) else "")
     norm = cond(
      (member(m '("rolloff" "pwlbandwidth")) && effFilter != "nrc" "")
      (kind == "cyclic"
       raw = vpwlVisTrim(raw)
       if(raw != "" && member(raw choices) then raw else ""))
      (kind == "raw" vpwlVisTrim(raw))
      (t vpwlVisNorm(raw kind)))
     when((p = vpwlVisP(cdf m))
      oldV = vpwlVisStr(p~>value) defV = vpwlVisStr(p~>defValue)
      isDef = (norm == "" || norm == defV)
      if(isDef then p~>value = p~>defValue dbDeletePropByName(inst m) else p~>value = norm)
      when(m == "td" && oldV != norm
       vpwlVisCdfCb(cdf p~>callback)
       when(isDef && (dP = vpwlVisP(cdf "delay"))
        dV = vpwlVisStr(dP~>value) dDef = vpwlVisStr(dP~>defValue)
        when(dV == "" || dV == dDef || dV == oldV
         dP~>value = dP~>defValue
         dbDeletePropByName(inst "delay"))))))))

  vpwlVisRedraw(inst)
  chkN = if((chkP = vpwlVisP(cdfGetInstCDF(inst) "tvpairs")) then chkP~>value else 0)
  nm = vpwlVisStr(inst~>name)
  if(chkN == n then return(list(t chkN sprintf(nil "Applied %d pairs to %s" chkN nm)))
  else return(list(nil chkN sprintf(nil "Readback mismatch on %s (expected %d, got %L)" nm n chkN))))))

procedure(vpwlVisRestoreSnapshot()
 prog((snap inst cdf origDb origCdf p)
  unless((snap = vpwlVisState->snapshot) && vpwlVisEditCV((inst = snap->inst)) return(nil))
  cdf = cdfGetInstCDF(inst)
  foreach(pName vpwlVisProps()
   origDb = assoc(pName snap->dbProps) origCdf = assoc(pName snap->cdfMap)
   p = vpwlVisP(cdf pName)
   if(origDb then
    when(p && origCdf p~>value = cadr(origCdf))
    dbReplaceProp(inst pName cadr(origDb) caddr(origDb))
   else
    when(p p~>value = p~>defValue)
    dbDeletePropByName(inst pName)))
  vpwlVisRedraw(inst) return(t)))

;; 4. JSON Serialization & Window Position Helpers
procedure(vpwlVisValidPos(pos)
 let((r x y)
  when(listp(pos) && numberp(car(pos)) && numberp(cadr(pos))
   x = if((r = errset(round(float(car(pos))))) then car(r) else fix(car(pos)))
   y = if((r = errset(round(float(cadr(pos))))) then car(r) else fix(cadr(pos)))
   list(x y))))

procedure(vpwlVisWmOffsets()
 let((r off)
  off = getd('hiGetWMOffsets) && (r = errset(hiGetWMOffsets())) && car(r)
  if(listp(off) && numberp(car(off)) && numberp(cadr(off)) then
   list(fix(car(off)) fix(cadr(off)))
  else list(0 0))))

procedure(vpwlVisScreenMax()
 let((r sc)
  sc = or(
   (getd('hiGetMaxScreenCoords) && (r = errset(hiGetMaxScreenCoords(t))) && listp(car(r)) && car(r))
   (getd('hiGetMaxScreenCoords) && (r = errset(hiGetMaxScreenCoords())) && listp(car(r)) && car(r))
   (getd('hiGetScreenSize) && (r = errset(hiGetScreenSize())) && listp(car(r)) && listp(caar(r)) && caar(r)))
  when(listp(sc) && numberp(car(sc)) && numberp(cadr(sc))
   list(fix(car(sc)) fix(cadr(sc))))))

procedure(vpwlVisGetFormOuterPos(f)
 let((r loc off)
  when(f && (r = errset(hiGetFormLocation(f))) && (loc = vpwlVisValidPos(car(r)))
   off = vpwlVisWmOffsets()
   list(car(loc) - car(off) cadr(loc) - cadr(off)))))

procedure(vpwlVisFormClientPos(outerPos)
 let((p off wx wy cx cy scr mx my fw fh r)
  when((p = vpwlVisValidPos(outerPos))
   off = vpwlVisWmOffsets() wx = car(off) wy = cadr(off)
   cx = car(p) + wx cy = cadr(p) + wy
   when((scr = vpwlVisScreenMax())
    mx = car(scr) my = cadr(scr) fw = 488 fh = 520
    when(boundp('schObjPropForm) && schObjPropForm &&
     (r = errset(hiGetFormSize(schObjPropForm))) && listp(car(r)) && numberp(caar(r)) && caar(r) > 100
     fw = fix(caar(r))
     when(numberp(cadar(r)) && cadar(r) > 100 fh = min(520 fix(cadar(r)))))
    when(mx > 0 cx = max(wx min(cx max(wx mx - min(fw mx)))))
    when(my > 0 cy = max(wy min(cy max(wy my - min(fh my))))))
   list(cx cy))))

procedure(vpwlVisLoadJson(inst)
 let((cdf cv tvp i tP vP tV vV ptP modP m kind mP raw val defV tv pos posJson)
  cdf = cdfGetInstCDF(inst) cv = inst~>cellView tvp = vpwlVisTvp(cdf)
  pos = vpwlVisValidPos(vpwlVisState->switchPos)
  vpwlVisState->switchPos = nil
  posJson = if(pos then sprintf(nil ",\"pos\":[%d,%d]" car(pos) cadr(pos)) else "")
  for(i 1 tvp
   tP = vpwlVisP(cdf sprintf(nil "t%d" i)) vP = vpwlVisP(cdf sprintf(nil "v%d" i))
   tV = vpwlVisStr(tP && tP~>value) vV = if(vP then vpwlVisStr(vP~>value) else "0")
   ptP = cons(sprintf(nil "{\"t\":%s,\"v\":%s,\"tNum\":%s,\"vNum\":%s}"
    vpwlVisJStr(tV) vpwlVisJStr(vV)
    vpwlVisJNum(vpwlVisNum(tV "time")) vpwlVisJNum(vpwlVisNum(vV "voltage"))) ptP))
  modP = mapcar(lambda((spec)
   m = car(spec) kind = cadr(spec) mP = vpwlVisP(cdf m)
   raw = vpwlVisStr(mP && mP~>value)
   val = if(kind == "cyclic" then
    defV = vpwlVisStr(mP && mP~>defValue)
    tv = vpwlVisTrim(raw)
    if(raw == defV || tv == "" then "" else tv)
   else raw)
   sprintf(nil "%s:%s" vpwlVisJStr(m) vpwlVisJStr(val))) vpwlVisModSpecs())
  sprintf(nil
   "{\"cmd\":\"load_inst\",\"instance\":{\"lib\":%s,\"cell\":%s,\"view\":%s,\"name\":%s,\"masterLib\":%s,\"masterCell\":%s},\"tvpairs\":%d,\"maxPairs\":50,\"points\":[%s],\"modifiers\":{%s},\"interceptQ\":%s,\"theme\":%s%s}"
   vpwlVisJStr(cv && cv~>libName) vpwlVisJStr(cv && cv~>cellName) vpwlVisJStr(cv && cv~>viewName)
   vpwlVisJStr(inst~>name) vpwlVisJStr(inst~>libName) vpwlVisJStr(inst~>cellName)
   tvp buildString(reverse(ptP) ",") buildString(modP ",")
   if(vpwlVisInterceptQ then "true" else "false")
   vpwlVisJStr(vpwlVisDetectTheme()) posJson)))

procedure(vpwlVisSendTheme(@optional theme)
 let((cid r th)
  cid = vpwlVisState->cid
  th = or(vpwlVisThemeFromStr(theme) vpwlVisDetectTheme())
  when(cid && vpwlVisState->ready && (r = errset(ipcIsAliveProcess(cid))) && car(r)
   vpwlVisSend(cid sprintf(nil "{\"cmd\":\"set_theme\",\"theme\":%s}" vpwlVisJStr(th)))) th))

procedure(vpwlVisStatus(cid ok act tvp msg)
 vpwlVisSend(cid sprintf(nil
  "{\"cmd\":\"status\",\"ok\":%s,\"action\":%s,\"tvpairs\":%d,\"message\":%s}"
  if(ok then "true" else "false") vpwlVisJStr(act)
  if(fixp(tvp) then tvp else 0) vpwlVisJStr(msg))))

;; 5. Embedded GUI Payload Placeholder (Replaced by build_single_file.py)
;; @@VPWL_GUI_PAYLOAD_BEGIN@@
;; Embedded vpwl_gui.py (zlib9+b64; raw=160159B, z=42837B, b64=57116B, chunks=357, sha256=3f3ea5a794a63d2fb0f88509013f090dcb796715ff8ea7ff08b40e0f527b5e4e)
procedure(vpwlVisGuiPayloadChunks()
  '(
  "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"
  )
)
;; @@VPWL_GUI_PAYLOAD_END@@

;; 6. Bindkey & Raw CDF Helpers
procedure(vpwlVisCallOrigQ()
 let((win app e orig)
  win = hiGetCurrentWindow() app = win && hiGetAppType(win)
  e = or(app && assoc(app vpwlVisState->origBindKeys) assoc("Schematics" vpwlVisState->origBindKeys))
  orig = e && cadr(e)
  if(!stringp(orig) || orig == "" || orig == "vpwlVisEditPropOrVisual()" || orig == "schHiObjectProperty()" then
   schHiObjectProperty()
  else errsetstring(orig))))

procedure(vpwlVisInvokeRawCDF()
 let((s inst win pos cpos f ciw oldFP tries)
  s = vpwlVisState inst = s->rawCdfInst win = s->rawCdfWin
  pos = s->switchPos tries = or(s->rawCdfTries 0)
  if(pos && boundp('schObjPropForm) && (f = schObjPropForm) && hiIsFormDisplayed(f) && tries < 4 then
   s->rawCdfTries = tries + 1
   errset(hiFormCancel(f))
   hiRegTimer("vpwlVisInvokeRawCDF()" 1)
  else
   s->switchPos = nil s->rawCdfTries = nil
   when(win && windowp(win)
    hiSetCurrentWindow(win)
    when(dbobjectp(inst) errset(geDeselectAll(win)) errset(geSelectObject(inst))))
   cpos = vpwlVisFormClientPos(pos)
   if(cpos then
    ciw = hiGetCIWindow()
    oldFP = ciw && ciw->formPlacement
    when(ciw errset(ciw->formPlacement = "default"))
    if(boundp('schObjPropForm) && (f = schObjPropForm) && !hiIsFormDisplayed(f) then
     errset(hiDisplayForm(f cpos))
    else
     errset(hiSetFormPosition(cpos))
     errset(hiStoreFormLocation('schObjPropForm cpos)))
    vpwlVisCallOrigQ()
    when(ciw && stringp(oldFP) errset(ciw->formPlacement = oldFP))
   else
    vpwlVisCallOrigQ())) t))

procedure(vpwlVisOpenRawCDF() vpwlVisCallOrigQ())

procedure(vpwlVisInjectPropBtn(f)
 let((btn bf)
  when(f && !get(f 'vpwlVisPropBtn) && vpwlVisIsTargetInst(f~>objId)
   btn = hiCreateButton(?name 'vpwlVisPropBtn ?buttonText "Visual PWL Editor..." ?callback "vpwlVisSwitchFromRawCDF()")
   when(errset(hiAddField(f list(btn 296:26 164:28)))
    when((bf = get(f 'basic)) && listp(bf)
     putpropq(bf append(get(bf 'fieldList) list(list(btn 'btn0 nil nil nil))) fieldList)))) t))

procedure(vpwlVisCdfFormInit(cdfId)
 let((orig f)
  when((orig = vpwlVisState->origVpwlFormInit) && stringp(orig) && orig != "" && orig != "vpwlVisCdfFormInit"
   errset(funcall(stringToSymbol(orig) cdfId)))
  when(boundp('schObjPropForm) && (f = schObjPropForm) &&
   (!boundp('cdfgForm) || !cdfgForm || eq(cdfgForm f))
   vpwlVisInjectPropBtn(f)) t))

procedure(vpwlVisSwitchFromRawCDF()
 let((f inst win)
  when(boundp('schObjPropForm) && (f = schObjPropForm)
   inst = f~>objId win = f~>windowId)
  when(vpwlVisIsTargetInst(inst)
   vpwlVisState->switchInst = inst vpwlVisState->switchWin = win
   hiRegTimer("vpwlVisDoSwitchFromRawCDF()" 1)) t))

procedure(vpwlVisDoSwitchFromRawCDF()
 let((s inst win f pos)
  s = vpwlVisState inst = s->switchInst win = s->switchWin
  s->switchInst = nil s->switchWin = nil
  when(boundp('schObjPropForm) && (f = schObjPropForm) && hiIsFormDisplayed(f)
   unless(vpwlVisIsTargetInst(inst) inst = f~>objId win = f~>windowId)
   pos = vpwlVisGetFormOuterPos(f)
   errset(hiFormDone(f)))
  if(vpwlVisIsTargetInst(inst) &&
   !(boundp('schObjPropForm) && schObjPropForm && hiIsFormDisplayed(schObjPropForm)) then
   s->switchPos = pos
   vpwlVisOpen(inst win)
  else s->switchPos = nil) t))

procedure(vpwlVisInstallCdfHook()
 let((dd base orig f)
  when((dd = ddGetObj("analogLib" "vpwl")) && (base = cdfGetBaseCellCDF(dd))
   unless(vpwlVisState->cdfHookSaved
    orig = base~>formInitProc
    vpwlVisState->origVpwlFormInit = if(stringp(orig) && orig != "" && orig != "vpwlVisCdfFormInit" then orig else nil)
    vpwlVisState->cdfHookSaved = t)
   putpropq(base "vpwlVisCdfFormInit" formInitProc)
   when(boundp('schObjPropForm) && (f = schObjPropForm) && hiIsFormDisplayed(f)
    vpwlVisInjectPropBtn(f))) t))

procedure(vpwlVisRemoveCdfHook()
 let((dd base orig f btn bf)
  when((dd = ddGetObj("analogLib" "vpwl")) && (base = cdfGetBaseCellCDF(dd))
   orig = vpwlVisState->origVpwlFormInit
   when(base~>formInitProc == "vpwlVisCdfFormInit"
    putpropq(base if(stringp(orig) then orig else "") formInitProc)))
  vpwlVisState->cdfHookSaved = nil vpwlVisState->origVpwlFormInit = nil
  when(boundp('schObjPropForm) && (f = schObjPropForm) && (btn = get(f 'vpwlVisPropBtn))
   when((bf = get(f 'basic)) && listp(bf)
    putpropq(bf setof(e get(bf 'fieldList) car(e) != btn) fieldList))
   errset(hiDeleteField(f 'vpwlVisPropBtn))) t))

;; 7. Zero-Temp-File Async IPC Bridge (zlib+b64, zero double-quotes for cdsServIpc)
procedure(vpwlVisPythonCmd()
 "env -u LD_LIBRARY_PATH -u PYTHONHOME -u PYTHONPATH GDK_BACKEND=x11 /usr/bin/python3 -u -c 'import base64,itertools,sys,zlib; a=sys.argv[1:]; sys.argv[:]=[a[2]]; print(chr(40)+chr(34)+a[0]+chr(34)+chr(41),flush=True); d=str().join(itertools.takewhile(lambda l: l.strip()!=a[1],sys.stdin)); d.strip() and exec(compile(zlib.decompress(base64.b64decode(d)),a[2],a[3]),{a[4]:a[5],a[6]:a[2]})' boot __VPWL_END__ vpwl_gui exec __name__ __main__ __file__")

procedure(vpwlVisSend(cid line)
 when(cid && stringp(line) errset(ipcWriteProcess(cid strcat(line "\n"))) t))

procedure(vpwlVisClearIpc()
 let((s) s = vpwlVisState s->cid = nil s->booted = nil s->ready = nil s->ipcBuf = "" s->dirty = nil t))

procedure(vpwlVisStopGui()
 let((cid wasReady r)
  cid = vpwlVisState->cid wasReady = vpwlVisState->ready vpwlVisClearIpc()
  when(cid && (r = errset(ipcIsAliveProcess(cid))) && car(r)
   when(wasReady vpwlVisSend(cid "{\"cmd\":\"close\"}"))
   errset(ipcKillProcess(cid))) t))

procedure(vpwlVisSendPayload(cid)
 let((chunks batch n)
  if(!(chunks = vpwlVisGuiPayloadChunks()) then
   warn("VPWL Visual Editor: Embedded GUI payload is empty.") vpwlVisStopGui() nil
  else
   n = 0
   foreach(ch chunks
    batch = cons(ch batch) n = n + 1
    when(n >= 22 vpwlVisSend(cid buildString(reverse(batch) "\n")) batch = nil n = 0))
   vpwlVisSend(cid buildString(reverse(cons("__VPWL_END__" batch)) "\n"))
   vpwlVisState->booted = t t)))

procedure(vpwlVisHandleLine(cid line)
 let((s parsed msg cmd inst res ok tvp)
  s = vpwlVisState parsed = errset(car(linereadstring(line)))
  when(parsed && listp(car(parsed)) && stringp((cmd = car((msg = car(parsed)))))
   inst = s->inst
   case(cmd
    ("boot" vpwlVisSendPayload(cid))
    ("ready" s->ready = t when(dbobjectp(inst) vpwlVisSend(cid vpwlVisLoadJson(inst))))
    (("apply" "ok")
     res = vpwlVisApplyToInst(inst cadr(msg) caddr(msg))
     when(car(res) s->dirty = (cmd == "apply"))
     vpwlVisStatus(cid car(res) cmd cadr(res) caddr(res))
     when(car(res) && cmd == "ok" vpwlVisSend(cid "{\"cmd\":\"close\"}")))
    ("revert"
     when((ok = vpwlVisRestoreSnapshot()) s->dirty = nil)
     if(ok && dbobjectp(inst) then
      vpwlVisSend(cid vpwlVisLoadJson(inst))
      vpwlVisStatus(cid t "revert" vpwlVisTvp(cdfGetInstCDF(inst))
       sprintf(nil "Reverted %s to original state" vpwlVisStr(inst~>name)))
     else vpwlVisStatus(cid nil "revert" 0 "Could not revert instance")))
    ("cancel"
     when(s->dirty vpwlVisRestoreSnapshot() s->dirty = nil)
     vpwlVisSend(cid "{\"cmd\":\"close\"}"))
    ("switch_raw_cdf"
     res = vpwlVisApplyToInst(inst cadr(msg) caddr(msg))
     vpwlVisStatus(cid car(res) cmd cadr(res) caddr(res))
     when(car(res)
      s->dirty = nil s->rawCdfInst = inst s->rawCdfWin = s->win
      s->switchPos = vpwlVisValidPos(cadddr(msg)) s->rawCdfTries = 0
      vpwlVisSend(cid "{\"cmd\":\"close\"}")
      hiRegTimer("vpwlVisInvokeRawCDF()" 1)))
    ("open_raw_cdf"
     s->rawCdfInst = inst s->rawCdfWin = s->win
     hiRegTimer("vpwlVisInvokeRawCDF()" 1)
     tvp = if(dbobjectp(inst) then vpwlVisTvp(cdfGetInstCDF(inst)) else 0)
     vpwlVisStatus(cid t "open_raw_cdf" tvp "Opened Virtuoso Edit Object Properties"))
    ("closed" when(cid == s->cid vpwlVisClearIpc())))) t))

procedure(vpwlVisIpcDataCB(cid data)
 let((s buf rest n line)
  s = vpwlVisState
  when(cid == s->cid && stringp(data)
   buf = strcat(s->ipcBuf data)
   while((rest = index(buf "\n"))
    n = strlen(buf) - strlen(rest)
    line = if(n > 0 then substring(buf 1 n) else "")
    when((n = strlen(line)) > 0 && substring(line n 1) == "\r"
     line = if(n > 1 then substring(line 1 n - 1) else ""))
    buf = if((n = strlen(rest)) > 1 then substring(rest 2 n - 1) else "")
    when(line != "" vpwlVisHandleLine(cid line)))
   s->ipcBuf = buf) t))

procedure(vpwlVisIpcErrCB(_cid data)
 let((s) when(stringp(data) && (s = vpwlVisTrim(data)) != "" printf("VPWL Visual Editor [gui]: %s\n" s)) t))

procedure(vpwlVisIpcPostCB(cid _status) when(cid == vpwlVisState->cid vpwlVisClearIpc()) t)

procedure(vpwlVisLaunchGui()
 let((cid)
  vpwlVisStopGui()
  cid = ipcBeginProcess(vpwlVisPythonCmd() "" 'vpwlVisIpcDataCB 'vpwlVisIpcErrCB 'vpwlVisIpcPostCB)
  vpwlVisState->cid = cid cid))

;; 8. User Entrypoints
procedure(vpwlVisOpen(inst @optional win)
 prog((s cid r sameInst)
  unless(vpwlVisIsTargetInst(inst) warn("VPWL Visual Editor: Not a compatible vpwl instance.") return(nil))
  s = vpwlVisState sameInst = (s->inst == inst)
  s->inst = inst s->win = if(win && windowp(win) then win else hiGetCurrentWindow())
  when(!sameInst || !s->dirty || !s->snapshot
   s->snapshot = vpwlVisCaptureSnapshot(inst) s->dirty = nil)
  cid = s->cid
  if(cid && (r = errset(ipcIsAliveProcess(cid))) && car(r) then
   when(s->ready vpwlVisSend(cid vpwlVisLoadJson(inst)) vpwlVisSend(cid "{\"cmd\":\"raise\"}"))
   return(cid)
  else return(vpwlVisLaunchGui()))))

procedure(vpwlVisOpenSelected()
 prog((win targets)
  unless((win = hiGetCurrentWindow()) warn("VPWL Visual Editor: No active schematic window.") return(nil))
  targets = setof(obj geGetSelSet(win) vpwlVisIsTargetInst(obj))
  unless(targets printf("VPWL Visual Editor: Select an analogLib/vpwl instance first.\n") return(nil))
  when(cdr(targets) printf("VPWL Visual Editor: Multiple vpwl selected; opening %s.\n" vpwlVisStr(car(targets)~>name)))
  vpwlVisState->switchPos = nil
  return(vpwlVisOpen(car(targets) win))))

procedure(vpwlVisEditPropOrVisual()
 let((win r sel)
  win = hiGetCurrentWindow()
  sel = win && (r = errset(geGetSelSet(win))) && car(r)
  if(vpwlVisInterceptQ && sel && null(cdr(sel)) && vpwlVisIsTargetInst(car(sel)) then
   vpwlVisState->switchPos = nil
   vpwlVisOpen(car(sel) win)
  else vpwlVisCallOrigQ())))

;; 9. Menu, Triggers & Bindkeys (Calibre-preserving)
procedure(vpwlVisSyncQ()
 let((lbl)
  lbl = if(vpwlVisInterceptQ then "Toggle 'q' Interception for vpwl [ON]"
   else "Toggle 'q' Interception for vpwl [OFF]")
  when(boundp('vpwlVisMenu) && vpwlVisMenu errset(hiSetMenuItemText(vpwlVisMenu 'vpwlVisItemToggleQ lbl)))
  lbl))

procedure(vpwlVisEnsureMenu()
 unless(boundp('vpwlVisMenu) && vpwlVisMenu
  hiCreatePulldownMenu('vpwlVisMenu "VPWL Editor"
   mapcar(lambda((x)
     if(cdr(x) then hiCreateMenuItem(?name car(x) ?itemText cadr(x) ?callback caddr(x))
     else hiCreateSeparatorMenuItem(?name car(x))))
    list('(vpwlVisItemOpen "Open Visual Editor for Selected vpwl" "vpwlVisOpenSelected()")
         '(vpwlVisItemRawCdf "Standard Edit Object Properties (q)" "vpwlVisOpenRawCDF()")
         '(vpwlVisSep1)
         list('vpwlVisItemToggleQ vpwlVisSyncQ() "vpwlVisToggleInterceptQ()")
         '(vpwlVisSep2)
         '(vpwlVisItemUninstall "Uninstall VPWL Visual Editor" "vpwlVisUninstall()")))))
 vpwlVisSyncQ() vpwlVisMenu)

procedure(vpwlVisSetInterceptQ(flag)
 vpwlVisInterceptQ = if(flag then t else nil)
 vpwlVisSyncQ()
 printf("VPWL Visual Editor: '<Key>q' interception is now %s.\n" if(vpwlVisInterceptQ then "ENABLED" else "DISABLED"))
 vpwlVisInterceptQ)

procedure(vpwlVisToggleInterceptQ() vpwlVisSetInterceptQ(!vpwlVisInterceptQ))

procedure(vpwlVisMenuTrigger(args)
 let((menu orig origMenus)
  menu = vpwlVisEnsureMenu() orig = vpwlVisState->origMenuTrig
  if(!vpwlVisState->multiMenuTriggers && orig && orig != 'vpwlVisMenuTrigger && getd(orig) then
   origMenus = funcall(orig args)
   cond((!listp(origMenus) list(menu))
    (member(menu origMenus) || member('vpwlVisMenu origMenus) origMenus)
    (t append(origMenus list(menu))))
  else list(menu))))

procedure(vpwlVisInstall()
 let((s menu ai curT curL origT r menus hIdx trimmed prefixes saved orig)
  s = vpwlVisState menu = vpwlVisEnsureMenu()
  when((ai = deGetAppInfo("schematic"))
   curT = ai->userMenuTrigger curL = ai->userMenuTrigList
   unless(s->triggersSaved
    s->origMenuTrig = if(curT && curT != 'vpwlVisMenuTrigger then curT else nil)
    s->origMenuTrigList = remove('vpwlVisMenuTrigger copy(curL))
    s->triggersSaved = t)
   unless(curT == 'vpwlVisMenuTrigger || member('vpwlVisMenuTrigger curL)
    deRegUserTriggers("schematic" nil 'vpwlVisMenuTrigger nil))
   ai = deGetAppInfo("schematic") origT = s->origMenuTrig
   s->multiMenuTriggers = if(origT then if(member(origT ai->userMenuTrigList) then t else nil) else t))
  foreach(w hiGetWindowList()
   r = errset(deGetViewType(w))
   when((r && member(car(r) '("schematic" "schematicXL" "artist-schematic" "explorer-schematic" "maestro-schematic"))) ||
    member(hiGetAppType(w) '("Schematics" "Schematics XL"))
    menus = hiGetBannerMenus(w)
    unless(member('vpwlVisMenu menus)
     hIdx = vpwlVisIdx('ciwvHelpMenu menus)
     errset(hiInsertBannerMenu(w menu if(hIdx then hIdx else length(menus)))))))
  trimmed = mapcar('vpwlVisTrim setof(p hiGetBindKeyPrefixList() stringp(p)))
  prefixes = setof(c '("Schematics" "Schematics XL" "Schematics_XL") member(c trimmed))
  unless(s->bindkeysSaved
   foreach(pref prefixes
    orig = hiGetBindKey(pref "<Key>q")
    when(stringp(orig) && orig != "vpwlVisEditPropOrVisual()" saved = cons(list(pref orig) saved)))
   s->origBindKeys = reverse(saved) s->bindkeysSaved = t)
  foreach(pref prefixes hiSetBindKey(pref "<Key>q" "vpwlVisEditPropOrVisual()"))
  vpwlVisInstallCdfHook()
  s->installed = t
  printf("VPWL Visual Editor installed (select vpwl + press 'q' or use VPWL Editor menu).\n") t))

procedure(vpwlVisUninstall()
 let((s ai ka km kp idx)
  s = vpwlVisState vpwlVisStopGui() vpwlVisRemoveCdfHook()
  foreach(e s->origBindKeys
   when(stringp(car(e)) && stringp(cadr(e)) errset(hiSetBindKey(car(e) "<Key>q" cadr(e)))))
  s->bindkeysSaved = nil s->origBindKeys = nil
  when((ai = deGetAppInfo("schematic"))
   ka = or(copy(ai->userAppTrigList) when(ai->userAppTrigger list(ai->userAppTrigger)))
   km = or(remove('vpwlVisMenuTrigger copy(ai->userMenuTrigList))
    when(ai->userMenuTrigger && ai->userMenuTrigger != 'vpwlVisMenuTrigger list(ai->userMenuTrigger))
    copy(s->origMenuTrigList))
   kp = or(copy(ai->userPostInstallTrigList) when(ai->userPostInstallTrigger list(ai->userPostInstallTrigger)))
   deUnRegUserTriggers("schematic")
   foreach(tr ka deRegUserTriggers("schematic" tr nil nil))
   foreach(tr km deRegUserTriggers("schematic" nil tr nil))
   foreach(tr kp deRegUserTriggers("schematic" nil nil tr)))
  s->triggersSaved = nil s->origMenuTrig = nil s->origMenuTrigList = nil
  foreach(w hiGetWindowList()
   when((idx = vpwlVisIdx('vpwlVisMenu hiGetBannerMenus(w))) errset(hiDeleteBannerMenu(w idx))))
  s->installed = nil s->switchPos = nil s->rawCdfTries = nil
  printf("VPWL Visual Editor uninstalled cleanly.\n") t))

vpwlVisInstall()
