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
;; Embedded vpwl_gui.py (zlib9+b64; raw=217926B, z=54799B, b64=73068B, chunks=457, sha256=2aa085835b70de828bd4063f34f5dd2eb4ab550f55c055814f81f225db5fe524)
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
