;; VPWL / VPWLF Visual Waveform Editor for Cadence Virtuoso Studio IC25.1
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
procedure(vpwlVisCdfCells() '("vpwl" "vpwlf"))
procedure(vpwlVisP(cdf nm) cdf && cdfFindParamByName(cdf nm))
procedure(vpwlVisIdx(item lst) let((m) when((m = member(item lst)) length(lst) - length(m))))

procedure(vpwlVisPropsForKind(kind)
 let((res)
  if(kind == "vpwlf" then
   cons("fileName" cons("file_as_var" vpwlVisMods()))
  else
   res = cons("delay" vpwlVisMods())
   for(i 1 50 res = cons(sprintf(nil "t%d" i) cons(sprintf(nil "v%d" i) res)))
   cons("tvpairs" res))))

procedure(vpwlVisProps(@optional kind)
 vpwlVisPropsForKind(or(kind "vpwl")))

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
procedure(vpwlVisInstKind(obj)
 let((r cdf)
  when(dbobjectp(obj) && obj~>objType == "inst"
   cond(
    (obj~>cellName == "vpwl" && (r = errset(cdfGetInstCDF(obj))) && (cdf = car(r)) && vpwlVisP(cdf "tvpairs")
     "vpwl")
    (obj~>cellName == "vpwlf" && (r = errset(cdfGetInstCDF(obj))) && (cdf = car(r)) && vpwlVisP(cdf "fileName")
     "vpwlf")
    (t nil)))))

procedure(vpwlVisIsTargetInst(obj)
 if(vpwlVisInstKind(obj) then t else nil))

procedure(vpwlVisEditCV(inst)
 let((cv) dbobjectp(inst) && dbobjectp((cv = inst~>cellView)) && member(cv~>mode '("a" "w" "s"))))

procedure(vpwlVisCdfCb(instCDF cbStr)
 let((cdfgData cdfgForm)
  cdfgData = instCDF cdfgForm = nil
  when(cdfgData && stringp(cbStr) && cbStr != "" errsetstring(cbStr))))

procedure(vpwlVisRedrawInstWindows(inst)
 let((cv app r w0)
  when(dbobjectp(inst)
   cv = inst~>cellView
   foreach(w hiGetWindowList()
    app = hiGetAppType(w)
    when(app && app != "Command Interpreter" && (r = errset(geGetWindowCellView(w))) && car(r) == cv
     hiRedraw(w))))
  when((w0 = vpwlVisState->win) && windowp(w0) errset(hiRedraw(w0))) t))

procedure(vpwlVisRedraw(inst) vpwlVisRedrawInstWindows(inst))

procedure(vpwlVisTvp(cdf)
 let((p v)
  v = (p = vpwlVisP(cdf "tvpairs")) && p~>value
  max(1 min(50 cond((fixp(v) v) (numberp(v) fix(v)) (stringp(v) atoi(v)) (t 2))))))

procedure(vpwlVisCaptureSnapshot(inst)
 let((kind cdf tracked cdfMap dbProps p)
  kind = or(vpwlVisInstKind(inst) "vpwl")
  cdf = cdfGetInstCDF(inst) tracked = vpwlVisPropsForKind(kind)
  foreach(nm tracked when((p = vpwlVisP(cdf nm)) cdfMap = cons(list(nm p~>value) cdfMap)))
  foreach(pr copy(inst~>prop)
   when(member(pr~>name tracked) dbProps = cons(list(pr~>name pr~>valueType pr~>value) dbProps)))
  list(nil 'inst inst 'kind kind 'cdfMap cdfMap 'dbProps dbProps 'origModCounter inst~>cellView~>modifiedCounter)))

procedure(vpwlVisApplyModifiers(inst cdf modifiers)
 let((fltE fltP fltVal effFilter m kind choices mE raw norm p oldV defV isDef dP dV dDef)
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
       when(stringp(p~>callback) && p~>callback != ""
        vpwlVisCdfCb(cdf p~>callback))
       when(isDef && (dP = vpwlVisP(cdf "delay"))
        dV = vpwlVisStr(dP~>value) dDef = vpwlVisStr(dP~>defValue)
        when(dV == "" || dV == dDef || dV == oldV
         dP~>value = dP~>defValue
         dbDeletePropByName(inst "delay")))))))) t))

procedure(vpwlVisApplyToInst(inst points modifiers)
 prog((cdf n tvpP i p nm raw chkP chkN
       tN prevT prevI prevS errMsg abE abP abVal isRel tNorm vNorm)
  cond(
   (!dbobjectp(inst) return(list(nil 0 "Selected vpwl instance is no longer available (it may have been deleted)")))
   (!vpwlVisEditCV(inst) return(list(nil 0 "Schematic is read-only - switch to Edit mode to save changes")))
   (!(cdf = cdfGetInstCDF(inst)) return(list(nil 0 "Could not read parameters for this vpwl instance")))
   (!listp(points) || !points return(list(nil 0 "At least 1 (time, voltage) point is required")))
   ((n = length(points)) > 50 return(list(nil 50 sprintf(nil "vpwl supports at most 50 points (got %d) - use vpwlf for more" n))))
   (!(tvpP = vpwlVisP(cdf "tvpairs")) return(list(nil 0 "This instance has no 'tvpairs' parameter (not a standard vpwl)"))))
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
       errMsg = sprintf(nil "Point #%d time step (%s) cannot be negative in Relative Time mode" i raw))
     else
      if(prevT && tN < prevT - max(1e-24 1e-12 * max(abs(tN) abs(prevT))) then
       errMsg = sprintf(nil "Point #%d time (%s) is earlier than #%d (%s) - times must increase" i raw prevI prevS)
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
  vpwlVisApplyModifiers(inst cdf modifiers)

  vpwlVisRedrawInstWindows(inst)
  chkN = if((chkP = vpwlVisP(cdfGetInstCDF(inst) "tvpairs")) then chkP~>value else 0)
  nm = vpwlVisStr(inst~>name)
  if(chkN == n then return(list(t chkN sprintf(nil "Applied %d %s to %s" chkN if(chkN == 1 then "point" else "points") nm)))
  else return(list(nil chkN sprintf(nil "Virtuoso saved %L points to %s instead of %d - check CIW for warnings" chkN nm n))))))

procedure(vpwlVisApplyFileToInst(inst fileName fileAsVar modifiers)
 prog((cdf fn fnP fav favP favDef chkP chkFn nm)
  cond(
   (!dbobjectp(inst) return(list(nil 0 "Selected vpwlf instance is no longer available (it may have been deleted)")))
   (!vpwlVisEditCV(inst) return(list(nil 0 "Schematic is read-only - switch to Edit mode to save changes")))
   (!(cdf = cdfGetInstCDF(inst)) return(list(nil 0 "Could not read parameters for this vpwlf instance")))
   (!stringp(fileName) || (fn = vpwlVisTrim(fileName)) == ""
    return(list(nil 0 "Enter a PWL file path before applying")))
   (!(fnP = vpwlVisP(cdf "fileName")) return(list(nil 0 "This instance has no 'fileName' parameter (not a standard vpwlf)"))))
  ;; Write fileName (IC25.1 defValue is "pwlFile")
  if(fn == vpwlVisStr(fnP~>defValue) then
   fnP~>value = fnP~>defValue
   dbDeletePropByName(inst "fileName")
  else
   fnP~>value = fn)
  ;; Write file_as_var boolean param (default nil)
  fav = if(fileAsVar && fileAsVar != "nil" && fileAsVar != "false" && fileAsVar != 0 then t else nil)
  when((favP = vpwlVisP(cdf "file_as_var"))
   favDef = if(favP~>defValue then t else nil)
   if(fav == favDef then
    favP~>value = favP~>defValue
    dbDeletePropByName(inst "file_as_var")
   else
    favP~>value = fav))
  ;; Write all 14 Spectre modifiers (never touching vcsvsignalname / Group-B / non-existent delay)
  vpwlVisApplyModifiers(inst cdf modifiers)
  vpwlVisRedrawInstWindows(inst)
  chkFn = if((chkP = vpwlVisP(cdfGetInstCDF(inst) "fileName")) then vpwlVisStr(chkP~>value) else "")
  nm = vpwlVisStr(inst~>name)
  if(chkFn == fn then
   return(list(t 0 sprintf(nil "Applied %s to %s" fn nm)))
  else
   return(list(nil 0 sprintf(nil "Virtuoso saved file '%s' on %s instead of '%s' - check CIW for warnings" chkFn nm fn))))))

procedure(vpwlVisRestoreSnapshot()
 prog((snap inst kind cdf origDb origCdf p)
  unless((snap = vpwlVisState->snapshot) && vpwlVisEditCV((inst = snap->inst)) return(nil))
  kind = or(snap->kind vpwlVisInstKind(inst) "vpwl")
  cdf = cdfGetInstCDF(inst)
  foreach(pName vpwlVisPropsForKind(kind)
   origDb = assoc(pName snap->dbProps) origCdf = assoc(pName snap->cdfMap)
   p = vpwlVisP(cdf pName)
   if(origDb then
    when(p && origCdf p~>value = cadr(origCdf))
    dbReplaceProp(inst pName cadr(origDb) caddr(origDb))
   else
    when(p p~>value = p~>defValue)
    dbDeletePropByName(inst pName)))
  vpwlVisRedrawInstWindows(inst) return(t)))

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

procedure(vpwlVisSafeFilePart(str fallback)
 let((s i ch acc out len a b okChars)
  s = vpwlVisStr(str)
  okChars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-"
  for(i 1 strlen(s)
   ch = substring(s i 1)
   acc = cons(if(index(okChars ch) then ch else "_") acc))
  out = buildString(reverse(acc) "")
  len = strlen(out) a = 1 b = len
  while(a <= len && substring(out a 1) == "_" a = a + 1)
  while(b >= a && substring(out b 1) == "_" b = b - 1)
  if(a > b then fallback else substring(out a b - a + 1))))

procedure(vpwlVisDefaultPwlFile(inst cwd)
 let((cv cPart iPart base dir)
  cv = dbobjectp(inst) && inst~>cellView
  cPart = vpwlVisSafeFilePart(cv && cv~>cellName "schematic")
  iPart = vpwlVisSafeFilePart(dbobjectp(inst) && inst~>name "vpwlf")
  base = sprintf(nil "%s_%s.pwl" cPart iPart)
  dir = vpwlVisStr(cwd)
  cond(
   (dir == "" base)
   (substring(dir strlen(dir) 1) == "/" strcat(dir base))
   (t strcat(dir "/" base)))))

procedure(vpwlVisLoadJson(inst)
 let((kind cdf cv tvp i tP vP tV vV ptP modP m mKind mP raw val defV tv pos posJson
      fnP fn favP fav cwd defFile extraJson maxPairs ptsJson)
  kind = or(vpwlVisInstKind(inst) "vpwl")
  cdf = cdfGetInstCDF(inst) cv = inst~>cellView
  pos = vpwlVisValidPos(vpwlVisState->switchPos)
  vpwlVisState->switchPos = nil
  posJson = if(pos then sprintf(nil ",\"pos\":[%d,%d]" car(pos) cadr(pos)) else "")
  modP = mapcar(lambda((spec)
   m = car(spec) mKind = cadr(spec) mP = vpwlVisP(cdf m)
   raw = vpwlVisStr(mP && mP~>value)
   val = if(mKind == "cyclic" then
    defV = vpwlVisStr(mP && mP~>defValue)
    tv = vpwlVisTrim(raw)
    if(raw == defV || tv == "" then "" else tv)
   else raw)
   sprintf(nil "%s:%s" vpwlVisJStr(m) vpwlVisJStr(val))) vpwlVisModSpecs())
  if(kind == "vpwlf" then
   tvp = 0 maxPairs = 0 ptsJson = ""
   fnP = vpwlVisP(cdf "fileName")
   fn = vpwlVisStr(fnP && fnP~>value)
   favP = vpwlVisP(cdf "file_as_var")
   fav = if(favP && favP~>value then t else nil)
   cwd = vpwlVisStr(or(getWorkingDir() getShellEnvVar("PWD") "."))
   defFile = vpwlVisDefaultPwlFile(inst cwd)
   extraJson = sprintf(nil ",\"fileName\":%s,\"fileAsVar\":%s,\"cwd\":%s,\"defaultFile\":%s"
    vpwlVisJStr(fn) if(fav then "true" else "false") vpwlVisJStr(cwd) vpwlVisJStr(defFile))
  else
   tvp = vpwlVisTvp(cdf) maxPairs = 50 extraJson = ""
   for(i 1 tvp
    tP = vpwlVisP(cdf sprintf(nil "t%d" i)) vP = vpwlVisP(cdf sprintf(nil "v%d" i))
    tV = vpwlVisStr(tP && tP~>value) vV = if(vP then vpwlVisStr(vP~>value) else "0")
    ptP = cons(sprintf(nil "{\"t\":%s,\"v\":%s,\"tNum\":%s,\"vNum\":%s}"
     vpwlVisJStr(tV) vpwlVisJStr(vV)
     vpwlVisJNum(vpwlVisNum(tV "time")) vpwlVisJNum(vpwlVisNum(vV "voltage"))) ptP))
   ptsJson = buildString(reverse(ptP) ","))
  sprintf(nil
   "{\"cmd\":\"load_inst\",\"kind\":%s,\"instance\":{\"lib\":%s,\"cell\":%s,\"view\":%s,\"name\":%s,\"masterLib\":%s,\"masterCell\":%s},\"tvpairs\":%d,\"maxPairs\":%d,\"points\":[%s],\"modifiers\":{%s}%s,\"interceptQ\":%s,\"theme\":%s%s}"
   vpwlVisJStr(kind)
   vpwlVisJStr(cv && cv~>libName) vpwlVisJStr(cv && cv~>cellName) vpwlVisJStr(cv && cv~>viewName)
   vpwlVisJStr(inst~>name) vpwlVisJStr(inst~>libName) vpwlVisJStr(inst~>cellName)
   tvp maxPairs ptsJson buildString(modP ",") extraJson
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
procedure(vpwlVisGuiPayloadChunks()
  nil
)
;; @@VPWL_GUI_PAYLOAD_END@@

;; 6. Bindkey & Raw CDF Helpers
procedure(vpwlVisCallOrigQ()
 let((win app e orig)
  if(vpwlVisState->useAvsQ && isCallable('avsCallOrigQ) then
   avsCallOrigQ()
  else
   win = hiGetCurrentWindow() app = win && hiGetAppType(win)
   e = or(app && assoc(app vpwlVisState->origBindKeys) assoc("Schematics" vpwlVisState->origBindKeys))
   orig = e && cadr(e)
   if(!stringp(orig) || orig == "" || orig == "vpwlVisEditPropOrVisual()" || orig == "schHiObjectProperty()" then
    schHiObjectProperty()
   else errsetstring(orig)))))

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
 let((cell e orig f)
  cell = cond(
   (cdfId && dbobjectp(cdfId~>id) cdfId~>id~>cellName)
   (cdfId && cdfId~>id && stringp(cdfId~>id~>name) cdfId~>id~>name)
   (vpwlVisP(cdfId "fileName") "vpwlf")
   (vpwlVisP(cdfId "tvpairs") "vpwl")
   (t nil))
  e = cell && assoc(cell vpwlVisState->origFormInitMap)
  orig = if(e then cadr(e)
   else if(cell == "vpwl" then vpwlVisState->origVpwlFormInit else nil))
  when(stringp(orig) && orig != "" && orig != "vpwlVisCdfFormInit"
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
 let((dd base orig saved f)
  when(isCallable('ddGetObj) && isCallable('cdfGetBaseCellCDF)
   foreach(cell vpwlVisCdfCells()
    when((dd = ddGetObj("analogLib" cell)) && (base = cdfGetBaseCellCDF(dd))
     unless(assoc(cell vpwlVisState->origFormInitMap)
      orig = base~>formInitProc
      saved = cond(
       (stringp(orig) && orig != "" && orig != "vpwlVisCdfFormInit" orig)
       (cell == "vpwl" && stringp(vpwlVisState->origVpwlFormInit) &&
        vpwlVisState->origVpwlFormInit != "" && vpwlVisState->origVpwlFormInit != "vpwlVisCdfFormInit"
        vpwlVisState->origVpwlFormInit)
       (t nil))
      vpwlVisState->origFormInitMap = cons(list(cell saved) vpwlVisState->origFormInitMap))
     putpropq(base "vpwlVisCdfFormInit" formInitProc))))
  vpwlVisState->cdfHookSaved = t
  when(boundp('schObjPropForm) && (f = schObjPropForm) &&
       isCallable('hiIsFormDisplayed) && car(errset(hiIsFormDisplayed(f)))
   vpwlVisInjectPropBtn(f)) t))

procedure(vpwlVisRemoveCdfHook()
 let((dd base e orig f btn bf)
  when(isCallable('ddGetObj) && isCallable('cdfGetBaseCellCDF)
   foreach(cell vpwlVisCdfCells()
    when((dd = ddGetObj("analogLib" cell)) && (base = cdfGetBaseCellCDF(dd))
     e = assoc(cell vpwlVisState->origFormInitMap)
     orig = if(e then cadr(e)
      else if(cell == "vpwl" then vpwlVisState->origVpwlFormInit else nil))
     when(base~>formInitProc == "vpwlVisCdfFormInit"
      putpropq(base if(stringp(orig) then orig else "") formInitProc)))))
  vpwlVisState->origFormInitMap = nil
  vpwlVisState->cdfHookSaved = nil vpwlVisState->origVpwlFormInit = nil
  when(boundp('schObjPropForm) && (f = schObjPropForm) && (btn = get(f 'vpwlVisPropBtn))
   when((bf = get(f 'basic)) && listp(bf)
    putpropq(bf setof(el get(bf 'fieldList) car(el) != btn) fieldList))
   when(isCallable('hiDeleteField) errset(hiDeleteField(f 'vpwlVisPropBtn)))) t))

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
   warn("VPWL Visual Editor: Embedded GUI payload is missing - please rebuild vpwl_visual_editor.il.") vpwlVisStopGui() nil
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
    (("apply_file" "ok_file")
     res = vpwlVisApplyFileToInst(inst cadr(msg) caddr(msg) cadddr(msg))
     when(car(res) s->dirty = (cmd == "apply_file"))
     vpwlVisStatus(cid car(res) cmd cadr(res) caddr(res))
     when(car(res) && cmd == "ok_file" vpwlVisSend(cid "{\"cmd\":\"close\"}")))
    ("revert"
     when((ok = vpwlVisRestoreSnapshot()) s->dirty = nil)
     if(ok && dbobjectp(inst) then
      vpwlVisSend(cid vpwlVisLoadJson(inst))
      tvp = if(vpwlVisInstKind(inst) == "vpwlf" then 0 else vpwlVisTvp(cdfGetInstCDF(inst)))
      vpwlVisStatus(cid t "revert" tvp
       sprintf(nil "Reverted %s to original state" vpwlVisStr(inst~>name)))
     else vpwlVisStatus(cid nil "revert" 0 "Could not revert changes (schematic may be read-only or instance deleted)")))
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
    ("switch_raw_cdf_file"
     res = vpwlVisApplyFileToInst(inst cadr(msg) caddr(msg) cadddr(msg))
     vpwlVisStatus(cid car(res) cmd cadr(res) caddr(res))
     when(car(res)
      s->dirty = nil s->rawCdfInst = inst s->rawCdfWin = s->win
      s->switchPos = vpwlVisValidPos(nth(4 msg)) s->rawCdfTries = 0
      vpwlVisSend(cid "{\"cmd\":\"close\"}")
      hiRegTimer("vpwlVisInvokeRawCDF()" 1)))
    ("open_raw_cdf"
     s->rawCdfInst = inst s->rawCdfWin = s->win
     hiRegTimer("vpwlVisInvokeRawCDF()" 1)
     tvp = if(dbobjectp(inst) && vpwlVisInstKind(inst) != "vpwlf" then vpwlVisTvp(cdfGetInstCDF(inst)) else 0)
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
  unless(vpwlVisIsTargetInst(inst) warn("VPWL Visual Editor: Select a valid analogLib/vpwl or analogLib/vpwlf instance.") return(nil))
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
  unless((win = hiGetCurrentWindow()) warn("VPWL Visual Editor: Open or focus a schematic window first.") return(nil))
  targets = setof(obj geGetSelSet(win) vpwlVisIsTargetInst(obj))
  unless(targets printf("VPWL Visual Editor: Select an analogLib/vpwl or analogLib/vpwlf instance first.\n") return(nil))
  when(cdr(targets) printf("VPWL Visual Editor: Multiple vpwl/vpwlf instances selected - opening %s.\n" vpwlVisStr(car(targets)~>name)))
  vpwlVisState->switchPos = nil
  return(vpwlVisOpen(car(targets) win))))

procedure(vpwlVisHandleQ(win sel)
 if(vpwlVisInterceptQ && sel && null(cdr(sel)) && vpwlVisIsTargetInst(car(sel)) then
  vpwlVisState->switchPos = nil
  vpwlVisOpen(car(sel) win)
  t
 else nil))

procedure(vpwlVisEditPropOrVisual()
 let((win r sel)
  win = hiGetCurrentWindow()
  sel = win && (r = errset(geGetSelSet(win))) && car(r)
  unless(vpwlVisHandleQ(win sel)
   vpwlVisCallOrigQ())))

;; 9. Menu, Triggers & Bindkeys (Calibre-preserving; AwesomeSkills-aware)
procedure(vpwlVisSetStandaloneItemText(sym lbl)
 let((items)
  when(!vpwlVisState->useAvsMenu && boundp('vpwlVisMenu) && vpwlVisMenu &&
       isCallable('hiGetMenuItems) && isCallable('hiSetMenuItemText)
   items = car(errset(hiGetMenuItems(vpwlVisMenu)))
   when(listp(items) && member(sym items)
    errset(hiSetMenuItemText(vpwlVisMenu sym lbl))))) t)

procedure(vpwlVisSyncQ()
 let((lbl)
  lbl = if(vpwlVisInterceptQ then "Toggle 'q' Interception [ON]"
   else "Toggle 'q' Interception [OFF]")
  vpwlVisSetStandaloneItemText('vpwlVisItemToggleQ lbl)
  when(isCallable('avsSetMenuItemText)
   errset(avsSetMenuItemText('vpwlVisItemToggleQ lbl)))
  lbl))

procedure(vpwlVisThemeModeStr()
 let((ov)
  ov = boundp('vpwlVisThemeOverride) && vpwlVisThemeFromStr(vpwlVisThemeOverride)
  cond((ov == "dark" "Dark") (ov == "light" "Light") (t "Auto"))))

procedure(vpwlVisSyncThemeLbl()
 let((lbl)
  lbl = sprintf(nil "Theme Mode [%s]" vpwlVisThemeModeStr())
  vpwlVisSetStandaloneItemText('vpwlVisItemTheme lbl)
  when(isCallable('avsSetMenuItemText)
   errset(avsSetMenuItemText('vpwlVisItemTheme lbl)))
  lbl))

procedure(vpwlVisCycleTheme()
 let((cur nxt)
  cur = boundp('vpwlVisThemeOverride) && vpwlVisThemeFromStr(vpwlVisThemeOverride)
  nxt = cond((cur == "dark" "light") (cur == "light" nil) (t "dark"))
  vpwlVisThemeOverride = nxt
  vpwlVisSyncThemeLbl()
  vpwlVisSendTheme()
  printf("VPWL Visual Editor: theme mode set to %s (effective: %s).\n"
   vpwlVisThemeModeStr() vpwlVisDetectTheme())
  nxt))

procedure(vpwlVisRefresh()
 let((s)
  s = vpwlVisState
  vpwlVisInstallCdfHook()
  when(s->useAvsQ && isCallable('avsRegisterQHandler)
   errset(avsRegisterQHandler('vpwl_visual_editor 'vpwlVisHandleQ 50)))
  vpwlVisSyncQ()
  vpwlVisSyncThemeLbl()
  vpwlVisSendTheme()
  printf("VPWL Visual Editor: hooks refreshed and theme synced (%s).\n" vpwlVisDetectTheme())
  t))

procedure(vpwlVisHelpText()
 buildString(
  list(
   "VPWL Visual Editor (v3.0)"
   ""
   "Interactive waveform editor for analogLib/vpwl (up to 50 inline CDF"
   "pairs) and analogLib/vpwlf (unlimited external .pwl files) with all"
   "14 Spectre PWL modifiers, 7 parametric presets, and ? hover help."
   ""
   "Native Cadence Workflow:"
   "  - Select any vpwl or vpwlf instance and press 'q' to open visually."
   "  - Click 'Raw CDF...' in the editor or 'Visual PWL Editor...' in"
   "    Edit Object Properties to switch in-place with zero drift."
   "  - Pressing 'q' on any other object runs stock Edit Object Properties."
   ""
   "Menu Controls (Non-Native Settings):"
   "  - Refresh Hooks / Sync Theme: re-sync CDF button hooks and theme."
   "  - Settings: toggle 'q' interception, override Dark/Light theme,"
   "    view plugin status, or disable this skill cleanly."
  )
  "\n"))

procedure(vpwlVisShowHelp()
 let((txt)
  txt = vpwlVisHelpText()
  if(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) && isCallable('hiDisplayAppDBox) then
   errset(hiDisplayAppDBox(
    ?name         'vpwlVisHelpBox
    ?dboxBanner   "About VPWL Visual Editor"
    ?dboxText     txt
    ?dialogType   if(boundp('hicInformationDialog) then hicInformationDialog else 3)
    ?dialogStyle  'modeless
    ?buttonLayout 'Close))
  else
   printf("%s\n" txt))
  t))

procedure(vpwlVisStatusText()
 let((s cid alive modeStr)
  s = vpwlVisState cid = s->cid
  alive = if(cid && car(errset(ipcIsAliveProcess(cid))) then "Running" else "Closed")
  modeStr = if(s->useAvsMenu then "AwesomeSkills Unified Loader" else "Standalone")
  buildString(
   list(
    "VPWL Visual Editor Status (v3.0)"
    ""
    sprintf(nil "Menu Mode       : %s" modeStr)
    sprintf(nil "Enabled         : %s" if(s->installed then "ON" else "OFF"))
    sprintf(nil "'q' Interception: %s" if(vpwlVisInterceptQ then "ON" else "OFF"))
    sprintf(nil "Theme Mode      : %s (effective: %s)" vpwlVisThemeModeStr() vpwlVisDetectTheme())
    sprintf(nil "Raw CDF Hook    : %s" if(s->cdfHookSaved then "Installed (vpwl / vpwlf)" else "Off"))
    sprintf(nil "GUI Process     : %s" alive)
   )
   "\n")))

procedure(vpwlVisShowStatus()
 let((txt)
  txt = vpwlVisStatusText()
  printf("%s\n" txt)
  when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) && isCallable('hiDisplayAppDBox)
   errset(hiDisplayAppDBox(
    ?name         'vpwlVisStatusBox
    ?dboxBanner   "VPWL Visual Editor Status"
    ?dboxText     txt
    ?dialogType   if(boundp('hicInformationDialog) then hicInformationDialog else 3)
    ?dialogStyle  'modeless
    ?buttonLayout 'Close)))
  t))

procedure(vpwlVisUnifiedMenuItems()
 list(
  list('vpwlVisItemRefresh "Refresh Hooks / Sync Theme" "vpwlVisRefresh()")
  'sep
  list('submenu 'vpwlVisSettingsSub "Settings"
   list(
    list('vpwlVisItemToggleQ vpwlVisSyncQ() "vpwlVisToggleInterceptQ()")
    list('vpwlVisItemTheme   vpwlVisSyncThemeLbl() "vpwlVisCycleTheme()")
    list('vpwlVisItemStatus  "Status..." "vpwlVisShowStatus()")
    'sep
    list('vpwlVisItemDisable "Disable This Skill" "avsDefer(\"avsDisableSkill('vpwl_visual_editor)\")")))))

procedure(vpwlVisEnsureMenu()
 let((oldItems)
  when(isCallable('hiCreatePulldownMenu) && isCallable('hiCreateMenuItem)
   oldItems = when(boundp('vpwlVisMenu) && vpwlVisMenu && isCallable('hiGetMenuItems)
    car(errset(hiGetMenuItems(vpwlVisMenu))))
   when(boundp('vpwlVisMenu) && vpwlVisMenu && !member('vpwlVisItemRefresh oldItems)
    vpwlVisRemoveStandaloneMenu()
    vpwlVisMenu = nil)
   unless(boundp('vpwlVisMenu) && vpwlVisMenu
    hiCreatePulldownMenu('vpwlVisMenu "VPWL Editor"
     mapcar(lambda((x)
       if(cdr(x) then hiCreateMenuItem(?name car(x) ?itemText cadr(x) ?callback caddr(x))
       else hiCreateSeparatorMenuItem(?name car(x))))
      list('(vpwlVisItemRefresh "Refresh Hooks / Sync Theme" "vpwlVisRefresh()")
           '(vpwlVisSep1)
           list('vpwlVisItemToggleQ vpwlVisSyncQ() "vpwlVisToggleInterceptQ()")
           list('vpwlVisItemTheme   vpwlVisSyncThemeLbl() "vpwlVisCycleTheme()")
           '(vpwlVisItemStatus "Status..." "vpwlVisShowStatus()")
           '(vpwlVisSep2)
           '(vpwlVisItemHelp "Help / About..." "vpwlVisShowHelp()")
           '(vpwlVisItemUninstall "Uninstall VPWL Visual Editor" "vpwlVisUninstall()")))))))
 vpwlVisSyncQ()
 vpwlVisSyncThemeLbl()
 if(boundp('vpwlVisMenu) then vpwlVisMenu else nil))

procedure(vpwlVisSetInterceptQ(flag)
 vpwlVisInterceptQ = if(flag then t else nil)
 vpwlVisSyncQ()
 printf("VPWL Visual Editor: 'q' shortcut interception is now %s.\n" if(vpwlVisInterceptQ then "ENABLED" else "DISABLED"))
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
  else if(menu then list(menu) else nil))))

procedure(vpwlVisRemoveStandaloneMenu()
 let((s ai ka km kp idx wins menus)
  s = vpwlVisState
  when(isCallable('deGetAppInfo) && (ai = car(errset(deGetAppInfo("schematic"))))
   when(ai->userMenuTrigger == 'vpwlVisMenuTrigger || member('vpwlVisMenuTrigger ai->userMenuTrigList)
    ka = or(copy(ai->userAppTrigList) when(ai->userAppTrigger list(ai->userAppTrigger)))
    km = or(remove('vpwlVisMenuTrigger copy(ai->userMenuTrigList))
     when(ai->userMenuTrigger && ai->userMenuTrigger != 'vpwlVisMenuTrigger list(ai->userMenuTrigger))
     copy(s->origMenuTrigList))
    kp = or(copy(ai->userPostInstallTrigList) when(ai->userPostInstallTrigger list(ai->userPostInstallTrigger)))
    when(isCallable('deUnRegUserTriggers) && isCallable('deRegUserTriggers)
     errset(deUnRegUserTriggers("schematic"))
     foreach(tr ka when(tr errset(deRegUserTriggers("schematic" tr nil nil))))
     foreach(tr km when(tr errset(deRegUserTriggers("schematic" nil tr nil))))
     foreach(tr kp when(tr errset(deRegUserTriggers("schematic" nil nil tr)))))))
  s->triggersSaved = nil s->origMenuTrig = nil s->origMenuTrigList = nil
  when(isCallable('hiGetWindowList) && isCallable('hiGetBannerMenus) && isCallable('hiDeleteBannerMenu)
   wins = car(errset(hiGetWindowList()))
   foreach(w wins
    menus = car(errset(hiGetBannerMenus(w)))
    when(listp(menus) && (idx = vpwlVisIdx('vpwlVisMenu menus))
     errset(hiDeleteBannerMenu(w idx))))) t))

procedure(vpwlVisRemoveStandaloneBindKeys()
 let((s cur)
  s = vpwlVisState
  when(isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
   foreach(e s->origBindKeys
    when(stringp(car(e)) && stringp(cadr(e))
     cur = car(errset(hiGetBindKey(car(e) "<Key>q")))
     when(cur == "vpwlVisEditPropOrVisual()"
      errset(hiSetBindKey(car(e) "<Key>q" cadr(e)))))))
  s->bindkeysSaved = nil s->origBindKeys = nil t))

procedure(vpwlVisInstall()
 let((s useAvsMenu useAvsQ menu ai curT curL origT r menus hIdx trimmed prefixes saved orig wins)
  s = vpwlVisState
  useAvsMenu = and(boundp('avsUnifiedMenuActive) avsUnifiedMenuActive isCallable('avsRegisterSkill))
  useAvsQ = and(boundp('avsUnifiedMenuActive) avsUnifiedMenuActive isCallable('avsRegisterQHandler))
  if(useAvsMenu then
   vpwlVisRemoveStandaloneMenu()
   s->useAvsMenu = t
   avsRegisterSkill(list(nil
    'id          'vpwl_visual_editor
    'label       "VPWL Visual Editor"
    'version     "3.0"
    'description "Interactive waveform editor for analogLib/vpwl and vpwlf"
    'itemsFn     'vpwlVisUnifiedMenuItems
    'enableFn    'vpwlVisEnable
    'disableFn   'vpwlVisDisable
    'helpText    vpwlVisHelpText()
    'viewTypes   list("schematic" "schematicSymbol")
    'enabled     t))
  else
   s->useAvsMenu = nil
   when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode()))
    menu = vpwlVisEnsureMenu()
    when(isCallable('deGetAppInfo) && isCallable('deRegUserTriggers) && (ai = car(errset(deGetAppInfo("schematic"))))
     curT = ai->userMenuTrigger curL = ai->userMenuTrigList
     unless(s->triggersSaved
      s->origMenuTrig = if(curT && curT != 'vpwlVisMenuTrigger then curT else nil)
      s->origMenuTrigList = remove('vpwlVisMenuTrigger copy(curL))
      s->triggersSaved = t)
     unless(curT == 'vpwlVisMenuTrigger || member('vpwlVisMenuTrigger curL)
      errset(deRegUserTriggers("schematic" nil 'vpwlVisMenuTrigger nil)))
     ai = car(errset(deGetAppInfo("schematic"))) origT = s->origMenuTrig
     s->multiMenuTriggers = if(origT then if(member(origT ai->userMenuTrigList) then t else nil) else t))
    when(menu && isCallable('hiGetWindowList) && isCallable('hiGetBannerMenus) && isCallable('hiInsertBannerMenu)
     wins = car(errset(hiGetWindowList()))
     foreach(w wins
      r = if(isCallable('deGetViewType) then errset(deGetViewType(w)) else nil)
      when((r && member(car(r) '("schematic" "schematicXL" "artist-schematic" "explorer-schematic" "maestro-schematic"))) ||
       (isCallable('hiGetAppType) && member(car(errset(hiGetAppType(w))) '("Schematics" "Schematics XL")))
       menus = car(errset(hiGetBannerMenus(w)))
       when(listp(menus) && !member('vpwlVisMenu menus)
        hIdx = vpwlVisIdx('ciwvHelpMenu menus)
        errset(hiInsertBannerMenu(w menu if(hIdx then hIdx else length(menus))))))))))
  if(useAvsQ then
   vpwlVisRemoveStandaloneBindKeys()
   s->useAvsQ = t
   avsRegisterQHandler('vpwl_visual_editor 'vpwlVisHandleQ 50)
  else
   s->useAvsQ = nil
   when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) &&
        isCallable('hiGetBindKeyPrefixList) && isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
    trimmed = mapcar('vpwlVisTrim setof(p car(errset(hiGetBindKeyPrefixList())) stringp(p)))
    prefixes = setof(c '("Schematics" "Schematics XL" "Schematics_XL") member(c trimmed))
    unless(s->bindkeysSaved
     foreach(pref prefixes
      orig = car(errset(hiGetBindKey(pref "<Key>q")))
      when(stringp(orig) && orig != "vpwlVisEditPropOrVisual()" saved = cons(list(pref orig) saved)))
     s->origBindKeys = reverse(saved) s->bindkeysSaved = t)
    foreach(pref prefixes errset(hiSetBindKey(pref "<Key>q" "vpwlVisEditPropOrVisual()")))))
  vpwlVisInstallCdfHook()
  s->installed = t
  printf("VPWL Visual Editor installed (%s).\n"
   if(useAvsMenu then "select vpwl/vpwlf + press 'q' or use AwesomeSkills menu"
    else "select vpwl/vpwlf + press 'q' or use VPWL Editor menu")) t))

procedure(vpwlVisEnable()
 vpwlVisInstall())

procedure(vpwlVisDisable()
 let((s)
  s = vpwlVisState vpwlVisStopGui() vpwlVisRemoveCdfHook()
  when(s->useAvsQ && isCallable('avsUnregisterQHandler)
   avsUnregisterQHandler('vpwl_visual_editor))
  vpwlVisRemoveStandaloneBindKeys()
  vpwlVisRemoveStandaloneMenu()
  when(s->useAvsMenu && isCallable('avsMarkSkillDisabled)
   avsMarkSkillDisabled('vpwl_visual_editor))
  s->useAvsQ = nil s->useAvsMenu = nil
  s->installed = nil s->switchPos = nil s->rawCdfTries = nil
  t))

procedure(vpwlVisUninstall()
 vpwlVisDisable()
 printf("VPWL Visual Editor uninstalled cleanly.\n") t)

vpwlVisInstall()
