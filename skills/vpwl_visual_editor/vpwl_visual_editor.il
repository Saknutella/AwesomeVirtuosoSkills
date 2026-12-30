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
;; Embedded vpwl_gui.py (zlib9+b64; raw=217926B, z=54669B, b64=72892B, chunks=456, sha256=2aa085835b70de828bd4063f34f5dd2eb4ab550f55c055814f81f225db5fe524)
procedure(vpwlVisGuiPayloadChunks()
  '(
  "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"
  )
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
procedure(vpwlVisSyncQ()
 let((lbl)
  lbl = if(vpwlVisInterceptQ then "Toggle 'q' Interception for vpwl/vpwlf [ON]"
   else "Toggle 'q' Interception for vpwl/vpwlf [OFF]")
  when(boundp('vpwlVisMenu) && vpwlVisMenu && isCallable('hiSetMenuItemText)
   errset(hiSetMenuItemText(vpwlVisMenu 'vpwlVisItemToggleQ lbl)))
  when(isCallable('avsSetMenuItemText)
   errset(avsSetMenuItemText('vpwlVisItemToggleQ lbl)))
  lbl))

procedure(vpwlVisHelpText()
 buildString(
  list(
   "VPWL Visual Editor (v3.0)"
   ""
   "Interactive graphical waveform editor for analogLib/vpwl (inline CDF)"
   "and analogLib/vpwlf (unlimited external .pwl files) with 14 Spectre"
   "modifiers, parametric presets, and inline ? hover help."
   ""
   "How to Use:"
   "  - Select any vpwl or vpwlf instance and press 'q' to open visually."
   "  - Click 'Raw CDF...' inside the editor or 'Visual PWL Editor...' in"
   "    Edit Object Properties to switch seamlessly between both views."
   "  - Toggle 'q' interception or disable anytime under Settings."
   "  - Pressing 'q' on all other objects runs stock Edit Object Properties."
  )
  "\n"))

procedure(vpwlVisUnifiedMenuItems()
 list(
  list('vpwlVisItemOpen "Open Visual Editor for Selected vpwl/vpwlf" "vpwlVisOpenSelected()")
  list('vpwlVisItemRawCdf "Standard Edit Object Properties (Raw CDF)" "vpwlVisOpenRawCDF()")
  'sep
  list('submenu 'vpwlVisSettingsSub "Settings"
   list(
    list('vpwlVisItemToggleQ vpwlVisSyncQ() "vpwlVisToggleInterceptQ()")
    'sep
    list('vpwlVisItemDisable "Disable VPWL Visual Editor" "avsDefer(\"avsDisableSkill('vpwl_visual_editor)\")")))))

procedure(vpwlVisEnsureMenu()
 when(isCallable('hiCreatePulldownMenu) && isCallable('hiCreateMenuItem)
  unless(boundp('vpwlVisMenu) && vpwlVisMenu
   hiCreatePulldownMenu('vpwlVisMenu "VPWL Editor"
    mapcar(lambda((x)
      if(cdr(x) then hiCreateMenuItem(?name car(x) ?itemText cadr(x) ?callback caddr(x))
      else hiCreateSeparatorMenuItem(?name car(x))))
     list('(vpwlVisItemOpen "Open Visual Editor for Selected vpwl/vpwlf" "vpwlVisOpenSelected()")
          '(vpwlVisItemRawCdf "Standard Edit Object Properties (q)" "vpwlVisOpenRawCDF()")
          '(vpwlVisSep1)
          list('vpwlVisItemToggleQ vpwlVisSyncQ() "vpwlVisToggleInterceptQ()")
          '(vpwlVisSep2)
          '(vpwlVisItemUninstall "Uninstall VPWL Visual Editor" "vpwlVisUninstall()")))))
  when(boundp('vpwlVisMenu) && vpwlVisMenu && isCallable('hiSetMenuItemText)
   errset(hiSetMenuItemText(vpwlVisMenu 'vpwlVisItemOpen "Open Visual Editor for Selected vpwl/vpwlf"))))
 vpwlVisSyncQ()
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
