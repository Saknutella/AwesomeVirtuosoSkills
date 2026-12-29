;; VPWL Visual Waveform Editor for Cadence Virtuoso Studio IC25.1
;; Load: load("/path/to/vpwl_visual_editor.il") | Uninstall: vpwlVisUninstall()

;; 1. Reload-safe State
unless(boundp('vpwlVisInterceptQ) vpwlVisInterceptQ = t)
unless(boundp('vpwlVisThemeOverride) vpwlVisThemeOverride = nil)
unless(boundp('vpwlVisState) vpwlVisState = list(nil 'ipcBuf "" 'multiMenuTriggers t))

;; 2. Utilities
procedure(vpwlVisMods() '("td" "vo" "scale" "stretch" "pwlperiod" "twidth" "edgetype" "vdc"))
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

procedure(vpwlVisNum(str @optional unit)
 let((s r len lc)
  when((s = vpwlVisTrim(str)) != ""
   if((r = errset(cdfParseFloatString(s))) && numberp(car(r)) then float(car(r))
   else when((len = strlen(s)) > 1 && unit
    lc = substring(s len 1)
    when((unit == "time" && member(lc '("s" "S"))) || (unit == "voltage" && member(lc '("V" "v")))
     when((r = errset(cdfParseFloatString(substring(s 1 len - 1)))) && numberp(car(r)) float(car(r)))))))))

procedure(vpwlVisNorm(str @optional unit)
 let((s c)
  if((s = vpwlVisTrim(str)) == "" then ""
  else
   c = buildString(parseString(s " \t\n\r") "")
   if(vpwlVisNum(c unit) then c else s))))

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
 prog((cdf n tvpP i p nm mE raw unit norm oldV defV isDef dP chkP chkN tN prevT prevI prevS errMsg)
  cond(
   (!dbobjectp(inst) return(list(nil 0 "Target vpwl instance is no longer valid")))
   (!vpwlVisEditCV(inst) return(list(nil 0 "Schematic is read-only; switch to Edit mode first")))
   (!(cdf = cdfGetInstCDF(inst)) return(list(nil 0 "Could not read instance CDF")))
   (!listp(points) || !points return(list(nil 0 "At least 1 pair is required")))
   ((n = length(points)) > 50 return(list(nil 50 sprintf(nil "Max 50 pairs (got %d)" n))))
   (!(tvpP = vpwlVisP(cdf "tvpairs")) return(list(nil 0 "Instance lacks 'tvpairs' CDF param"))))
  ;; Guard against non-monotonic numeric times before mutating CDF
  i = 1
  foreach(pt points
   unless(errMsg
    raw = vpwlVisNorm(car(pt) "time")
    when((tN = vpwlVisNum(raw "time"))
     if(prevT && tN < prevT then
      errMsg = sprintf(nil "Non-monotonic time: t%d (%s) < t%d (%s)" i raw prevI prevS)
     else prevT = tN prevI = i prevS = raw)))
   i = i + 1)
  when(errMsg return(list(nil 0 errMsg)))
  tvpP~>value = n

  ;; Active pairs 1..n & stale cleanup (n+1)..50
  i = 1
  foreach(pt points
   when((p = vpwlVisP(cdf sprintf(nil "t%d" i))) p~>value = vpwlVisNorm(car(pt) "time"))
   when((p = vpwlVisP(cdf sprintf(nil "v%d" i))) p~>value = vpwlVisNorm(cadr(pt) "voltage"))
   i = i + 1)
  for(i (n + 1) 50
   foreach(pfx '("t" "v")
    nm = sprintf(nil "%s%d" pfx i)
    when((p = vpwlVisP(cdf nm)) p~>value = p~>defValue)
    dbDeletePropByName(inst nm)))

  ;; Modifiers & td callback
  when(listp(modifiers)
   foreach(m vpwlVisMods()
    when((mE = assoc(m modifiers))
     raw = vpwlVisStr(cadr(mE))
     unit = cond((member(m '("td" "pwlperiod" "twidth")) "time")
      (member(m '("vo" "vdc")) "voltage") (t nil))
     norm = if(m == "edgetype" then
      raw = vpwlVisTrim(raw) if(member(raw '("" "linear" "halfsine")) then raw else "")
     else vpwlVisNorm(raw unit))
     when((p = vpwlVisP(cdf m))
      oldV = vpwlVisStr(p~>value) defV = vpwlVisStr(p~>defValue)
      isDef = (norm == "" || norm == defV)
      if(isDef then p~>value = p~>defValue dbDeletePropByName(inst m) else p~>value = norm)
      when(m == "td" && oldV != norm
       vpwlVisCdfCb(cdf p~>callback)
       when(isDef && (dP = vpwlVisP(cdf "delay")) && vpwlVisStr(dP~>value) == vpwlVisStr(dP~>defValue)
        dbDeletePropByName(inst "delay")))))))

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
 let((cdf cv tvp i tP vP tV vV ptP modP mP pos posJson)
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
  modP = mapcar(lambda((m)
   mP = vpwlVisP(cdf m)
   sprintf(nil "%s:%s" vpwlVisJStr(m) vpwlVisJStr(mP && mP~>value))) vpwlVisMods())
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
;; Embedded vpwl_gui.py (zlib9+b64; raw=118287B, z=31540B, b64=42056B, chunks=263, sha256=d3aa4716b2abed1d8ad981682f9c31ec5324feef0a5f9b72008e7beb6675da3a)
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
