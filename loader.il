;; ============================================================================
;; AwesomeVirtuosoSkills - Unified Loader, Skill Collection Manager & Menu
;; ============================================================================
;; Usage (in Virtuoso CIW or ~/.cdsinit):
;;   load("/path/to/AwesomeVirtuosoSkills/loader.il")
;;
;; Optional pre-load configuration (set before loading loader.il):
;;   avsDisabledSkills = '(vpwl_visual_editor)  ;; keep listed skills OFF at boot
;;
;; Compatible with Cadence Virtuoso IC6.1 / IC23.1 / IC25.1+ (zero IC25.1-only
;; APIs; 100% headless-safe; preserves Calibre and PDK menus/triggers).
;; ============================================================================

;; ----------------------------------------------------------------------------
;; 1. Reload-safe Global State
;; ----------------------------------------------------------------------------

unless(boundp('avsRootDir)
  avsRootDir = ""
)

unless(boundp('avsSkillCatalog)
  avsSkillCatalog = nil
)

unless(boundp('avsDisabledSkills)
  avsDisabledSkills = nil
)

unless(boundp('avsUnifiedMenuActive)
  avsUnifiedMenuActive = nil
)

unless(boundp('avsBatchLoading)
  avsBatchLoading = nil
)

unless(boundp('avsState) && listp(avsState)
  avsState = list(nil
    'initialized       nil
    'skillOrder        nil   ;; ordered list of skill id symbols
    'skillMap          nil   ;; table: idSym -> record DPL
    'busySkill         nil   ;; re-entrancy guard during enable/disable
    'qHandlers         nil   ;; ordered list of (id priority fn)
    'qBindKeysSaved    nil
    'qOrigBindKeys     nil   ;; alist of (prefix origCmd)
    'qInstalled        nil
    'triggersSaved     nil
    'origMenuTrigs     nil   ;; alist of (viewType origTrig origList multiP)
    'builtSubMenus     nil   ;; list of submenu objects created during build
    'itemMenuMap       nil   ;; table: itemSym -> parent menu object
    'subMenuCounter    0
  )
)

unless(tablep(avsState->skillMap)
  avsState->skillMap = makeTable('avsSkillMap nil)
)

unless(tablep(avsState->itemMenuMap)
  avsState->itemMenuMap = makeTable('avsItemMenuMap nil)
)

;; ----------------------------------------------------------------------------
;; 2. General Utilities (Pure SKILL, Headless-Safe)
;; ----------------------------------------------------------------------------

procedure(avsTrim(s)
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

procedure(avsNormSym(id)
  cond(
    (symbolp(id) id)
    (stringp(id) && strlen(id) > 0 stringToSymbol(id))
    (t nil)
  )
)

procedure(avsIdx(item lst)
  let((m)
    when((m = member(item lst))
      length(lst) - length(m)
    )
  )
)

procedure(avsSpecGet(spec key @optional defaultVal)
  prog((v pair)
    unless(listp(spec)
      return(defaultVal)
    )
    ;; Support DPL: (nil key1 val1 key2 val2 ...)
    when(null(car(spec))
      v = get(spec key)
      return(if(v != nil then v else defaultVal))
    )
    ;; Support alist: ((key1 val1) ...) or ((key1 . val1) ...)
    pair = assoc(key spec)
    if(pair then
      if(listp(cdr(pair)) then
        return(cadr(pair))
      else
        return(cdr(pair))
      )
    else
      return(defaultVal)
    )
  )
)

procedure(avsSpecHasKey(spec key)
  prog((p)
    unless(listp(spec)
      return(nil)
    )
    when(null(car(spec))
      p = cdr(spec)
      while(p && cdr(p)
        when(car(p) == key
          return(t)
        )
        p = cddr(p)
      )
      return(nil)
    )
    return(assoc(key spec) != nil)
  )
)

procedure(avsCallableP(fn)
  cond(
    (null(fn) nil)
    (symbolp(fn) isCallable(fn))
    (t t)
  )
)

procedure(avsUiReadyP()
  and(
    isCallable('hiGraphicMode)
    car(errset(hiGraphicMode()))
    isCallable('hiCreatePulldownMenu)
    isCallable('hiCreateMenuItem)
    isCallable('hiCreateSliderMenuItem)
  )
)

procedure(avsIsSchematicWindow(win)
  let((ciw r vt app)
    ciw = if(isCallable('hiGetCIWindow) then car(errset(hiGetCIWindow())) else nil)
    if(!win || win == ciw then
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

procedure(avsSupportedViewTypes()
  '("schematic" "schematicSymbol")
)

;; Defer a menu-triggered action by 0 ticks so Qt's QMenu callback unwinds
;; cleanly before any hiDeleteMenu / menu rebuild runs.
procedure(avsDefer(cmdStr)
  when(stringp(cmdStr) && strlen(cmdStr) > 0
    if(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) && isCallable('hiRegTimer) then
      errset(hiRegTimer(cmdStr 0))
    else
      errsetstring(cmdStr)
    )
  )
  t
)

procedure(avsDisabledByUserP(sid)
  let((nm)
    nm = symbolToString(sid)
    and(
      boundp('avsDisabledSkills)
      listp(avsDisabledSkills)
      or(member(sid avsDisabledSkills) member(nm avsDisabledSkills)) != nil
    )
  )
)

;; ----------------------------------------------------------------------------
;; 3. Shared <Key>q Bindkey Dispatcher
;; ----------------------------------------------------------------------------
;; Allows multiple skills (e.g. VPWL Visual Editor, CNote) to intercept <Key>q
;; cleanly in any load, enable, disable, or uninstall order without clobbering
;; each other or the user's stock Edit Object Properties binding.

procedure(avsQBindKeyPrefixes()
  prog((raw trimmed prefixes)
    unless(isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      return(nil)
    )
    if(isCallable('hiGetBindKeyPrefixList) then
      raw = car(errset(hiGetBindKeyPrefixList()))
      trimmed = mapcar('avsTrim setof(p raw stringp(p)))
      prefixes = setof(c '("Schematics" "Schematics XL" "Schematics_XL" "Symbol" "Symbol XL") member(c trimmed))
    else
      prefixes = '("Schematics")
    )
    when(null(prefixes)
      prefixes = '("Schematics")
    )
    return(prefixes)
  )
)

procedure(avsEnsureQDispatcher()
  prog((s prefixes saved orig)
    s = avsState
    unless(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) &&
           isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      return(nil)
    )
    prefixes = avsQBindKeyPrefixes()
    unless(prefixes
      return(nil)
    )
    unless(s->qBindKeysSaved
      saved = nil
      foreach(pref prefixes
        orig = car(errset(hiGetBindKey(pref "<Key>q")))
        when(stringp(orig) && orig != "avsDispatchQ()"
          saved = cons(list(pref orig) saved)
        )
      )
      s->qOrigBindKeys = reverse(saved)
      s->qBindKeysSaved = t
    )
    foreach(pref prefixes
      errset(hiSetBindKey(pref "<Key>q" "avsDispatchQ()"))
    )
    s->qInstalled = t
    return(t)
  )
)

procedure(avsRestoreQBindKeys()
  prog((s cur pref orig)
    s = avsState
    when(isCallable('hiGetBindKey) && isCallable('hiSetBindKey)
      foreach(e s->qOrigBindKeys
        pref = car(e)
        orig = cadr(e)
        when(stringp(pref) && stringp(orig)
          cur = car(errset(hiGetBindKey(pref "<Key>q")))
          when(cur == "avsDispatchQ()"
            errset(hiSetBindKey(pref "<Key>q" orig))
          )
        )
      )
    )
    s->qInstalled = nil
    s->qBindKeysSaved = nil
    s->qOrigBindKeys = nil
    return(t)
  )
)

procedure(avsCallOrigQ()
  let((win app e orig)
    win = if(isCallable('hiGetCurrentWindow) then car(errset(hiGetCurrentWindow())) else nil)
    app = if(win && isCallable('hiGetAppType) then car(errset(hiGetAppType(win))) else nil)
    e = or(
      app && assoc(app avsState->qOrigBindKeys)
      assoc("Schematics" avsState->qOrigBindKeys)
    )
    orig = if(e then cadr(e) else nil)
    if(!stringp(orig) || orig == "" || orig == "avsDispatchQ()" || orig == "schHiObjectProperty()" then
      when(isCallable('schHiObjectProperty)
        schHiObjectProperty()
      )
    else
      errsetstring(orig)
    )
  )
)

procedure(avsDispatchQ()
  prog((win sel handled r fn al)
    win = if(isCallable('hiGetCurrentWindow) then car(errset(hiGetCurrentWindow())) else nil)
    sel = if(win && isCallable('geGetSelSet) then car(errset(geGetSelSet(win))) else nil)
    handled = nil
    foreach(entry avsState->qHandlers
      unless(handled
        fn = caddr(entry)
        when(avsCallableP(fn)
          al = if(symbolp(fn) && isCallable('arglist) then car(errset(arglist(fn))) else t)
          r = if(null(al) then errset(funcall(fn)) else errset(funcall(fn win sel)))
          when(r && car(r)
            handled = t
          )
        )
      )
    )
    unless(handled
      avsCallOrigQ()
    )
    return(t)
  )
)

procedure(avsInsertQHandlerSorted(entries newEntry)
  let((prio res inserted)
    prio = cadr(newEntry)
    res = nil
    inserted = nil
    foreach(e entries
      when(!inserted && prio < cadr(e)
        res = cons(newEntry res)
        inserted = t
      )
      res = cons(e res)
    )
    unless(inserted
      res = cons(newEntry res)
    )
    reverse(res)
  )
)

;; Register a <Key>q handler: fn(win sel) -> non-nil if handled, nil to pass through.
;; Lower priority runs first (default 50). Idempotent per id.
procedure(avsRegisterQHandler(id fn @optional (priority 50))
  prog((sym prio filtered)
    sym = avsNormSym(id)
    unless(sym && fn
      return(nil)
    )
    prio = if(numberp(priority) then priority else 50)
    filtered = setof(e avsState->qHandlers car(e) != sym)
    avsState->qHandlers = avsInsertQHandlerSorted(filtered list(sym prio fn))
    avsEnsureQDispatcher()
    return(t)
  )
)

procedure(avsUnregisterQHandler(id)
  prog((sym)
    sym = avsNormSym(id)
    unless(sym
      return(nil)
    )
    avsState->qHandlers = setof(e avsState->qHandlers car(e) != sym)
    when(null(avsState->qHandlers) && avsState->qInstalled
      avsRestoreQBindKeys()
    )
    return(t)
  )
)

;; ----------------------------------------------------------------------------
;; 4. Skill Catalog & Per-Skill Enable / Disable Lifecycle
;; ----------------------------------------------------------------------------

procedure(avsGetSkillRecord(id)
  let((sym)
    sym = avsNormSym(id)
    if(sym && tablep(avsState->skillMap) then
      avsState->skillMap[sym]
    else
      nil
    )
  )
)

procedure(avsEnsureSkillOrder(sid)
  unless(member(sid avsState->skillOrder)
    avsState->skillOrder = append(avsState->skillOrder list(sid))
  )
  t
)

procedure(avsSeedCatalogEntry(entry)
  prog((sid slabel spath sdef sdesc rec initEnabled)
    sid = avsNormSym(avsSpecGet(entry 'id nil))
    slabel = avsSpecGet(entry 'label nil)
    spath = avsSpecGet(entry 'path nil)
    sdef = if(avsSpecHasKey(entry 'defaultEnabled) then avsSpecGet(entry 'defaultEnabled nil) else t)
    sdesc = avsSpecGet(entry 'description "")
    unless(sid && stringp(slabel)
      return(nil)
    )
    rec = avsGetSkillRecord(sid)
    if(rec then
      rec->label = slabel
      when(stringp(spath) && strlen(spath) > 0
        rec->path = spath
      )
      rec->defaultEnabled = (sdef != nil)
      when(stringp(sdesc) && strlen(sdesc) > 0 && (!stringp(rec->description) || strlen(rec->description) == 0)
        rec->description = sdesc
      )
      rec->inCatalog = t
    else
      initEnabled = and(sdef != nil !avsDisabledByUserP(sid))
      rec = list(nil
        'id             sid
        'label          slabel
        'path           spath
        'version        ""
        'description    sdesc
        'items          nil
        'itemsFn        nil
        'enableFn       nil
        'disableFn      nil
        'helpText       nil
        'helpFn         nil
        'viewTypes      avsSupportedViewTypes()
        'defaultEnabled (sdef != nil)
        'inCatalog      t
        'loaded         nil
        'enabled        initEnabled
      )
      avsState->skillMap[sid] = rec
    )
    avsEnsureSkillOrder(sid)
    return(rec)
  )
)

;; Register or update a skill in the AwesomeSkills collection.
;; spec DPL/alist keys:
;;   id, label, version, description, items, itemsFn, enableFn, disableFn, viewTypes, enabled
procedure(avsRegisterSkill(spec)
  prog((sid slabel rec enVal)
    sid = avsNormSym(avsSpecGet(spec 'id nil))
    slabel = avsSpecGet(spec 'label nil)
    unless(sid && stringp(slabel)
      warn("AwesomeVirtuosoSkills: avsRegisterSkill requires 'id and 'label.\n")
      return(nil)
    )
    rec = avsGetSkillRecord(sid)
    unless(rec
      rec = list(nil
        'id             sid
        'label          slabel
        'path           nil
        'version        ""
        'description    ""
        'items          nil
        'itemsFn        nil
        'enableFn       nil
        'disableFn      nil
        'helpText       nil
        'helpFn         nil
        'viewTypes      avsSupportedViewTypes()
        'defaultEnabled t
        'inCatalog      nil
        'loaded         t
        'enabled        t
      )
      avsState->skillMap[sid] = rec
    )
    rec->label = slabel
    when(avsSpecHasKey(spec 'version)     rec->version = avsSpecGet(spec 'version ""))
    when(avsSpecHasKey(spec 'description) rec->description = avsSpecGet(spec 'description ""))
    when(avsSpecHasKey(spec 'items)       rec->items = avsSpecGet(spec 'items nil))
    when(avsSpecHasKey(spec 'itemsFn)     rec->itemsFn = avsSpecGet(spec 'itemsFn nil))
    when(avsSpecHasKey(spec 'enableFn)    rec->enableFn = avsSpecGet(spec 'enableFn nil))
    when(avsSpecHasKey(spec 'disableFn)   rec->disableFn = avsSpecGet(spec 'disableFn nil))
    when(avsSpecHasKey(spec 'helpText)    rec->helpText = avsSpecGet(spec 'helpText nil))
    when(avsSpecHasKey(spec 'helpFn)      rec->helpFn = avsSpecGet(spec 'helpFn nil))
    when(avsSpecHasKey(spec 'viewTypes)   rec->viewTypes = avsSpecGet(spec 'viewTypes avsSupportedViewTypes()))
    rec->loaded = t
    enVal = if(avsSpecHasKey(spec 'enabled) then avsSpecGet(spec 'enabled nil) else t)
    rec->enabled = (enVal != nil)
    avsEnsureSkillOrder(sid)
    unless(avsBatchLoading || avsState->busySkill == sid
      avsRefreshMenus()
    )
    return(t)
  )
)

;; Mark a skill disabled without invoking its disableFn (safe to call from
;; inside a skill's own uninstall/disable procedure without recursion).
procedure(avsMarkSkillDisabled(id)
  prog((sid rec)
    sid = avsNormSym(id)
    rec = avsGetSkillRecord(sid)
    unless(rec
      return(nil)
    )
    rec->enabled = nil
    avsUnregisterQHandler(sid)
    unless(avsBatchLoading || avsState->busySkill == sid
      avsRefreshMenus()
    )
    return(t)
  )
)

;; Backward-compatible unregister: keeps catalog skills toggleable in Manage
;; Skills (as [OFF]), and removes ad-hoc non-catalog skills completely.
procedure(avsUnregisterSkill(id)
  prog((sid rec)
    sid = avsNormSym(id)
    rec = avsGetSkillRecord(sid)
    unless(rec
      return(nil)
    )
    avsUnregisterQHandler(sid)
    if(rec->inCatalog then
      rec->enabled = nil
    else
      remove(sid avsState->skillMap)
      avsState->skillOrder = setof(x avsState->skillOrder x != sid)
    )
    unless(avsBatchLoading || avsState->busySkill == sid
      avsRefreshMenus()
    )
    return(t)
  )
)

procedure(avsLoadSkillFile(rec)
  prog((fullPath r)
    unless(rec && stringp(rec->path) && strlen(rec->path) > 0
      return(nil)
    )
    fullPath = strcat(avsRootDir rec->path)
    unless(isFile(fullPath)
      warn("AwesomeVirtuosoSkills: skill file not found: %s\n" fullPath)
      return(nil)
    )
    r = errset(load(fullPath) t)
    return(r != nil)
  )
)

procedure(avsEnableSkill(id)
  prog((sid rec prevBusy ok)
    sid = avsNormSym(id)
    rec = avsGetSkillRecord(sid)
    unless(rec
      warn("AwesomeVirtuosoSkills: unknown skill '%L'.\n" id)
      return(nil)
    )
    when(rec->enabled && rec->loaded
      return(t)
    )
    prevBusy = avsState->busySkill
    avsState->busySkill = sid
    ok = nil
    cond(
      (!rec->loaded && stringp(rec->path) && strlen(rec->path) > 0
        ok = avsLoadSkillFile(rec)
      )
      (avsCallableP(rec->enableFn)
        ok = (errset(funcall(rec->enableFn) t) != nil)
      )
      (stringp(rec->path) && strlen(rec->path) > 0
        ok = avsLoadSkillFile(rec)
      )
      (t
        ok = t
      )
    )
    when(ok
      rec->loaded = t
      rec->enabled = t
      printf("AwesomeVirtuosoSkills: enabled %s.\n" rec->label)
    )
    avsState->busySkill = prevBusy
    unless(avsBatchLoading
      avsRefreshMenus()
    )
    return(ok)
  )
)

procedure(avsDisableSkill(id)
  prog((sid rec prevBusy)
    sid = avsNormSym(id)
    rec = avsGetSkillRecord(sid)
    unless(rec
      warn("AwesomeVirtuosoSkills: unknown skill '%L'.\n" id)
      return(nil)
    )
    unless(rec->enabled
      return(t)
    )
    prevBusy = avsState->busySkill
    avsState->busySkill = sid
    when(avsCallableP(rec->disableFn)
      errset(funcall(rec->disableFn) t)
    )
    avsUnregisterQHandler(sid)
    rec->enabled = nil
    avsState->busySkill = prevBusy
    printf("AwesomeVirtuosoSkills: disabled %s.\n" rec->label)
    unless(avsBatchLoading
      avsRefreshMenus()
    )
    return(t)
  )
)

procedure(avsToggleSkill(id)
  let((rec)
    rec = avsGetSkillRecord(id)
    cond(
      (null(rec)
        warn("AwesomeVirtuosoSkills: unknown skill '%L'.\n" id)
        nil
      )
      (rec->enabled avsDisableSkill(id))
      (t            avsEnableSkill(id))
    )
  )
)

procedure(avsEnableAllSkills()
  let((prevBatch)
    prevBatch = avsBatchLoading
    avsBatchLoading = t
    foreach(sid avsState->skillOrder
      avsEnableSkill(sid)
    )
    avsBatchLoading = prevBatch
    unless(avsBatchLoading
      avsRefreshMenus()
    )
    t
  )
)

procedure(avsDisableAllSkills()
  let((prevBatch)
    prevBatch = avsBatchLoading
    avsBatchLoading = t
    foreach(sid avsState->skillOrder
      avsDisableSkill(sid)
    )
    avsBatchLoading = prevBatch
    unless(avsBatchLoading
      avsRefreshMenus()
    )
    t
  )
)

procedure(avsReloadEnabledSkills()
  let((prevBatch rec count)
    prevBatch = avsBatchLoading
    avsBatchLoading = t
    count = 0
    foreach(sid avsState->skillOrder
      rec = avsGetSkillRecord(sid)
      when(rec && rec->enabled
        if(stringp(rec->path) && strlen(rec->path) > 0 then
          when(avsLoadSkillFile(rec)
            count = count + 1
          )
        else
          when(avsCallableP(rec->enableFn)
            errset(funcall(rec->enableFn) t)
            count = count + 1
          )
        )
      )
    )
    avsBatchLoading = prevBatch
    unless(avsBatchLoading
      avsRefreshMenus()
    )
    printf("AwesomeVirtuosoSkills: reloaded %d enabled skill(s).\n" count)
    t
  )
)

;; ----------------------------------------------------------------------------
;; 5. Declarative Hierarchical Menu Builder (2-level & 3-level Slider Menus)
;; ----------------------------------------------------------------------------

procedure(avsNextSubMenuSym(baseSym)
  let((n nm)
    n = if(fixp(avsState->subMenuCounter) then avsState->subMenuCounter else 0) + 1
    avsState->subMenuCounter = n
    nm = if(symbolp(baseSym) then symbolToString(baseSym) else "sub")
    stringToSymbol(sprintf(nil "avsSub_%s_%d" nm n))
  )
)

procedure(avsBuildMenuItems(itemSpecs parentMenuSym)
  let((objs idx itemSym label cb childSpecs subMenuSym subMenuObj obj)
    objs = nil
    idx = 0
    foreach(spec itemSpecs
      idx = idx + 1
      cond(
        ;; Separator: 'sep or '(sep) or '(mySepSym)
        (spec == 'sep || (listp(spec) && null(cdr(spec)))
          itemSym = if(listp(spec) && symbolp(car(spec)) && car(spec) != 'sep then
            car(spec)
          else
            stringToSymbol(sprintf(nil "%s_sep_%d" symbolToString(parentMenuSym) idx))
          )
          when(isCallable('hiCreateSeparatorMenuItem)
            obj = hiCreateSeparatorMenuItem(?name itemSym)
            when(obj objs = cons(obj objs))
          )
        )
        ;; Nested submenu: ('submenu sliderSym "Label" childItems)
        (listp(spec) && car(spec) == 'submenu && length(spec) >= 4
          itemSym = avsNormSym(nth(1 spec))
          label = nth(2 spec)
          childSpecs = nth(3 spec)
          when(itemSym && stringp(label) && listp(childSpecs)
            subMenuSym = avsNextSubMenuSym(itemSym)
            subMenuObj = avsBuildPulldown(subMenuSym "" childSpecs)
            when(subMenuObj
              avsState->builtSubMenus = cons(subMenuObj avsState->builtSubMenus)
              obj = hiCreateSliderMenuItem(
                ?name     itemSym
                ?itemText label
                ?subMenu  subMenuObj
              )
              when(obj objs = cons(obj objs))
            )
          )
        )
        ;; Leaf action: (itemSym "Label" "callbackStr")
        (listp(spec) && length(spec) >= 3
          itemSym = avsNormSym(nth(0 spec))
          label = nth(1 spec)
          cb = nth(2 spec)
          when(itemSym && stringp(label) && stringp(cb)
            obj = hiCreateMenuItem(
              ?name     itemSym
              ?itemText label
              ?callback cb
            )
            when(obj
              objs = cons(obj objs)
            )
          )
        )
      )
    )
    reverse(objs)
  )
)

procedure(avsRecordItemOwners(itemSpecs menuObj)
  let((itemSym)
    foreach(spec itemSpecs
      when(listp(spec) && car(spec) != 'submenu && length(spec) >= 3
        itemSym = avsNormSym(car(spec))
        when(itemSym && tablep(avsState->itemMenuMap)
          avsState->itemMenuMap[itemSym] = menuObj
        )
      )
    )
  )
)

procedure(avsBuildPulldown(menuSym title itemSpecs)
  prog((built menuObj)
    unless(avsUiReadyP()
      return(nil)
    )
    built = avsBuildMenuItems(itemSpecs menuSym)
    when(null(built)
      built = list(hiCreateMenuItem(
        ?name     stringToSymbol(sprintf(nil "%s_empty" symbolToString(menuSym)))
        ?itemText "(No items)"
        ?callback "nil"
        ?disable  t
      ))
    )
    menuObj = car(errset(hiCreatePulldownMenu(menuSym title built)))
    when(menuObj
      avsRecordItemOwners(itemSpecs menuObj)
    )
    return(menuObj)
  )
)

procedure(avsDestroyBuiltMenus()
  let((sub)
    when(isCallable('hiDeleteMenu) && isCallable('hiIsMenu)
      foreach(sub avsState->builtSubMenus
        when(sub && car(errset(hiIsMenu(sub)))
          errset(hiDeleteMenu(sub))
        )
      )
      when(boundp('avsBannerMenu) && avsBannerMenu && car(errset(hiIsMenu(avsBannerMenu)))
        errset(hiDeleteMenu(avsBannerMenu))
      )
    )
    avsState->builtSubMenus = nil
    avsState->itemMenuMap = makeTable('avsItemMenuMap nil)
    avsState->subMenuCounter = 0
    when(boundp('avsBannerMenu)
      avsBannerMenu = nil
    )
    t
  )
)

procedure(avsResolveSkillItems(rec)
  let((fn r items)
    fn = rec->itemsFn
    items = if(avsCallableP(fn) then
      r = errset(funcall(fn))
      if(r && listp(car(r)) then car(r) else nil)
    else
      rec->items
    )
    if(listp(items) then items else nil)
  )
)

procedure(avsBuildManageSpecs()
  let((items rec sym lbl cb)
    items = nil
    foreach(sid avsState->skillOrder
      rec = avsGetSkillRecord(sid)
      when(rec
        sym = stringToSymbol(sprintf(nil "avsToggle_%s" symbolToString(sid)))
        lbl = strcat(if(rec->enabled then "[ON]  " else "[OFF] ") rec->label)
        cb = sprintf(nil "avsDefer(\"avsToggleSkill('%s)\")" symbolToString(sid))
        items = cons(list(sym lbl cb) items)
      )
    )
    items = reverse(items)
    when(items
      items = append(items list('sep))
    )
    append(items list(
      list('avsManageEnableAll  "Enable All Skills"  "avsDefer(\"avsEnableAllSkills()\")")
      list('avsManageDisableAll "Disable All Skills" "avsDefer(\"avsDisableAllSkills()\")")
    ))
  )
)

procedure(avsBuildTopMenuSpecs()
  let((topSpecs rec sItems sliderSym helpSym manageSpecs settingsSpecs)
    topSpecs = nil
    foreach(sid avsState->skillOrder
      rec = avsGetSkillRecord(sid)
      when(rec && rec->enabled
        sItems = avsResolveSkillItems(rec)
        when((stringp(rec->helpText) && strlen(rec->helpText) > 0) || avsCallableP(rec->helpFn)
          helpSym = stringToSymbol(sprintf(nil "avsHelpItem_%s" symbolToString(sid)))
          sItems = append(
            sItems
            append(
              if(sItems then list('sep) else nil)
              list(list(helpSym "Help / About..." sprintf(nil "avsShowSkillHelp('%s)" symbolToString(sid))))
            )
          )
        )
        sliderSym = stringToSymbol(sprintf(nil "avsSkill_%s" symbolToString(sid)))
        topSpecs = cons(list('submenu sliderSym rec->label sItems) topSpecs)
      )
    )
    topSpecs = reverse(topSpecs)
    when(topSpecs
      topSpecs = append(topSpecs list('sep))
    )
    manageSpecs = avsBuildManageSpecs()
    settingsSpecs = list(
      list('avsItemStatus    "Loaded Skills Status..." "avsShowStatus()")
      list('avsItemReload    "Reload Enabled Skills"   "avsDefer(\"avsReloadEnabledSkills()\")")
      'sep
      list('avsItemUninstall "Uninstall AwesomeSkills" "avsDefer(\"avsUninstall()\")")
    )
    append(topSpecs list(
      list('submenu 'avsManageSlider   "Manage Skills"          manageSpecs)
      list('submenu 'avsSettingsSlider "AwesomeSkills Settings" settingsSpecs)
      'sep
      list('avsItemAbout "About AwesomeSkills (Help)..." "avsShowAbout()")
    ))
  )
)

procedure(avsEnsureMenu()
  prog((topSpecs)
    unless(avsUiReadyP()
      return(nil)
    )
    when(boundp('avsBannerMenu) && avsBannerMenu && isCallable('hiIsMenu) && car(errset(hiIsMenu(avsBannerMenu)))
      return(avsBannerMenu)
    )
    avsDestroyBuiltMenus()
    topSpecs = avsBuildTopMenuSpecs()
    avsBuildPulldown('avsBannerMenu "AwesomeSkills" topSpecs)
    return(if(boundp('avsBannerMenu) then avsBannerMenu else nil))
  )
)

procedure(avsAttachMenuToOpenWindows()
  prog((menu wins menus hIdx)
    unless(avsUiReadyP() && isCallable('hiGetWindowList) &&
           isCallable('hiGetBannerMenus) && isCallable('hiInsertBannerMenu)
      return(0)
    )
    menu = avsEnsureMenu()
    unless(menu
      return(0)
    )
    wins = car(errset(hiGetWindowList()))
    foreach(w wins
      when(avsIsSchematicWindow(w)
        menus = car(errset(hiGetBannerMenus(w)))
        when(listp(menus) && !member('avsBannerMenu menus)
          hIdx = avsIdx('ciwvHelpMenu menus)
          errset(hiInsertBannerMenu(w menu if(hIdx then hIdx else length(menus))))
        )
      )
    )
    return(t)
  )
)

procedure(avsDetachMenuFromOpenWindows()
  let((wins menus idx)
    when(isCallable('hiGetWindowList) && isCallable('hiGetBannerMenus) && isCallable('hiDeleteBannerMenu)
      wins = car(errset(hiGetWindowList()))
      foreach(w wins
        menus = car(errset(hiGetBannerMenus(w)))
        when(listp(menus) && (idx = avsIdx('avsBannerMenu menus))
          errset(hiDeleteBannerMenu(w idx))
        )
      )
    )
    t
  )
)

procedure(avsRefreshMenus()
  prog(()
    unless(avsUiReadyP() && avsUnifiedMenuActive
      return(nil)
    )
    avsDetachMenuFromOpenWindows()
    avsDestroyBuiltMenus()
    avsEnsureMenu()
    avsAttachMenuToOpenWindows()
    return(t)
  )
)

;; Live update a menu item's text in place without rebuilding the banner menu.
procedure(avsSetMenuItemText(itemSym newText)
  prog((sym parent)
    sym = avsNormSym(itemSym)
    unless(sym && stringp(newText) && isCallable('hiSetMenuItemText) && tablep(avsState->itemMenuMap)
      return(nil)
    )
    parent = avsState->itemMenuMap[sym]
    when(parent && isCallable('hiIsMenu) && car(errset(hiIsMenu(parent)))
      errset(hiSetMenuItemText(parent sym newText))
      return(t)
    )
    return(nil)
  )
)

;; ----------------------------------------------------------------------------
;; 6. Calibre-Preserving DE Menu Triggers & Built-in Status / Uninstall
;; ----------------------------------------------------------------------------

procedure(avsMenuTrigger(args)
  let((menu vt saved orig multi origMenus)
    if(!avsUnifiedMenuActive then
      nil
    else
      menu = avsEnsureMenu()
      vt = if(listp(args) && stringp(args->viewType) then args->viewType else "schematic")
      saved = assoc(vt avsState->origMenuTrigs)
      orig = if(saved then cadr(saved) else nil)
      multi = if(saved then cadddr(saved) else t)
      if(!multi && orig && orig != 'avsMenuTrigger && isCallable(orig) then
        origMenus = funcall(orig args)
        cond(
          (!listp(origMenus) list(menu))
          (member(menu origMenus) || member('avsBannerMenu origMenus) origMenus)
          (t append(origMenus list(menu)))
        )
      else
        if(menu then list(menu) else nil)
      )
    )
  )
)

procedure(avsRegisterDeTriggers()
  prog((ai curT curL origT multi)
    unless(isCallable('deGetAppInfo) && isCallable('deRegUserTriggers)
      return(nil)
    )
    foreach(vt avsSupportedViewTypes()
      ai = car(errset(deGetAppInfo(vt)))
      when(ai
        curT = ai->userMenuTrigger
        curL = ai->userMenuTrigList
        unless(assoc(vt avsState->origMenuTrigs)
          origT = if(curT && curT != 'avsMenuTrigger then curT else nil)
          avsState->origMenuTrigs = cons(
            list(vt origT remove('avsMenuTrigger copy(curL)) t)
            avsState->origMenuTrigs
          )
        )
        unless(curT == 'avsMenuTrigger || member('avsMenuTrigger curL)
          errset(deRegUserTriggers(vt nil 'avsMenuTrigger nil))
        )
        ai = car(errset(deGetAppInfo(vt)))
        origT = cadr(assoc(vt avsState->origMenuTrigs))
        multi = if(origT then (member(origT ai->userMenuTrigList) != nil) else t)
        avsState->origMenuTrigs = cons(
          list(vt origT caddr(assoc(vt avsState->origMenuTrigs)) multi)
          setof(e avsState->origMenuTrigs car(e) != vt)
        )
      )
    )
    avsState->triggersSaved = t
    return(t)
  )
)

procedure(avsUnregisterDeTriggers()
  prog((ai ka km kp saved)
    unless(isCallable('deGetAppInfo) && isCallable('deUnRegUserTriggers) && isCallable('deRegUserTriggers)
      return(nil)
    )
    foreach(vt avsSupportedViewTypes()
      ai = car(errset(deGetAppInfo(vt)))
      when(ai && (ai->userMenuTrigger == 'avsMenuTrigger || member('avsMenuTrigger ai->userMenuTrigList))
        saved = assoc(vt avsState->origMenuTrigs)
        ka = or(copy(ai->userAppTrigList) when(ai->userAppTrigger list(ai->userAppTrigger)))
        km = or(
          remove('avsMenuTrigger copy(ai->userMenuTrigList))
          when(ai->userMenuTrigger && ai->userMenuTrigger != 'avsMenuTrigger list(ai->userMenuTrigger))
          when(saved copy(caddr(saved)))
        )
        kp = or(copy(ai->userPostInstallTrigList) when(ai->userPostInstallTrigger list(ai->userPostInstallTrigger)))
        errset(deUnRegUserTriggers(vt))
        foreach(tr ka when(tr errset(deRegUserTriggers(vt tr nil nil))))
        foreach(tr km when(tr errset(deRegUserTriggers(vt nil tr nil))))
        foreach(tr kp when(tr errset(deRegUserTriggers(vt nil nil tr))))
      )
    )
    avsState->triggersSaved = nil
    avsState->origMenuTrigs = nil
    return(t)
  )
)

procedure(avsStatusText()
  let((lines rec enabledCnt ver desc qIds)
    enabledCnt = 0
    foreach(sid avsState->skillOrder
      rec = avsGetSkillRecord(sid)
      when(rec && rec->enabled
        enabledCnt = enabledCnt + 1
      )
    )
    lines = list(
      sprintf(nil "AwesomeVirtuosoSkills (%d enabled / %d total)" enabledCnt length(avsState->skillOrder))
      sprintf(nil "Loader Root: %s" avsRootDir)
    )
    if(null(avsState->skillOrder) then
      lines = append(lines list("  (no skills in catalog)"))
    else
      foreach(sid avsState->skillOrder
        rec = avsGetSkillRecord(sid)
        when(rec
          ver = rec->version
          desc = rec->description
          lines = append(lines list(sprintf(nil "  %s %s%s%s"
            if(rec->enabled then "[ON] " else "[OFF]")
            rec->label
            if(stringp(ver) && strlen(ver) > 0 then sprintf(nil " (v%s)" ver) else "")
            if(stringp(desc) && strlen(desc) > 0 then sprintf(nil ": %s" desc) else "")
          )))
        )
      )
    )
    qIds = mapcar('symbolToString mapcar('car avsState->qHandlers))
    lines = append(lines list(sprintf(nil "Shared <Key>q Handlers: %s"
      if(qIds then buildString(qIds ", ") else "(none)"))))
    buildString(lines "\n")
  )
)

procedure(avsShowHelpBox(nameSym banner text)
  when(stringp(text) && strlen(text) > 0
    printf("\n=== %s ===\n%s\n\n" banner text)
    when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) && isCallable('hiDisplayAppDBox)
      errset(hiDisplayAppDBox(
        ?name         nameSym
        ?dboxBanner   banner
        ?dboxText     text
        ?dialogType   if(boundp('hicInformationDialog) then hicInformationDialog else 3)
        ?dialogStyle  'modeless
        ?buttonLayout 'Close
      ))
    )
  )
  t
)

procedure(avsShowSkillHelp(id)
  prog((sid rec r txt banner boxSym)
    sid = avsNormSym(id)
    rec = avsGetSkillRecord(sid)
    unless(rec
      warn("AwesomeVirtuosoSkills: unknown skill '%L'.\n" id)
      return(nil)
    )
    banner = sprintf(nil "%s - Help" rec->label)
    boxSym = stringToSymbol(sprintf(nil "avsHelpBox_%s" symbolToString(sid)))
    when(avsCallableP(rec->helpFn)
      r = errset(funcall(rec->helpFn) t)
      when(r && stringp(car(r))
        avsShowHelpBox(boxSym banner car(r))
      )
      return(t)
    )
    txt = if(stringp(rec->helpText) && strlen(rec->helpText) > 0 then
      rec->helpText
    else
      sprintf(nil "%s%s\n\n%s"
        rec->label
        if(stringp(rec->version) && strlen(rec->version) > 0 then sprintf(nil " (v%s)" rec->version) else "")
        if(stringp(rec->description) && strlen(rec->description) > 0 then rec->description else "No help text provided."))
    )
    avsShowHelpBox(boxSym banner txt)
    return(t)
  )
)

procedure(avsAboutText()
  let((enabledCnt totalCnt rec lines)
    enabledCnt = 0
    totalCnt = length(avsState->skillOrder)
    foreach(sid avsState->skillOrder
      rec = avsGetSkillRecord(sid)
      when(rec && rec->enabled
        enabledCnt = enabledCnt + 1
      )
    )
    lines = list(
      "AwesomeVirtuosoSkills - Unified Cadence Virtuoso SKILL Collection"
      ""
      "Provides a single unified top-bar menu (AwesomeSkills) and shared"
      "<Key>q dispatcher for schematic productivity plugins while preserving"
      "existing menus, PDK triggers, and stock Cadence hotkeys."
      ""
      "Quick Guide:"
      "  - Native Virtuoso hotkeys (q, N, Shift+N, m, c, Del, u) remain primary."
      "  - Use 'Manage Skills' to enable or disable any plugin live in-session."
      "  - Open any skill's 'Help / About...' for plugin-specific shortcuts."
      "  - Run avsUninstall() in CIW or Settings -> Uninstall to restore stock UI."
      ""
      sprintf(nil "Active Skills: %d enabled / %d in catalog" enabledCnt totalCnt)
    )
    buildString(lines "\n")
  )
)

procedure(avsShowAbout()
  avsShowHelpBox('avsAboutBox "About AwesomeSkills" avsAboutText())
)

procedure(avsShowStatus()
  let((txt)
    txt = avsStatusText()
    printf("%s\n" txt)
    when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) && isCallable('hiDisplayAppDBox)
      errset(hiDisplayAppDBox(
        ?name         'avsStatusBox
        ?dboxBanner   "AwesomeSkills Status"
        ?dboxText     txt
        ?dialogType   if(boundp('hicInformationDialog) then hicInformationDialog else 3)
        ?dialogStyle  'modeless
        ?buttonLayout 'Close
      ))
    )
    t
  )
)

procedure(avsUninstall()
  avsUnifiedMenuActive = nil
  avsBatchLoading = t
  avsDisableAllSkills()
  avsBatchLoading = nil
  avsDetachMenuFromOpenWindows()
  avsDestroyBuiltMenus()
  avsUnregisterDeTriggers()
  avsState->qHandlers = nil
  avsRestoreQBindKeys()
  avsState->skillOrder = nil
  avsState->skillMap = makeTable('avsSkillMap nil)
  avsState->initialized = nil
  printf("AwesomeVirtuosoSkills: uninstalled all skills, menu, and <Key>q dispatcher cleanly.\n")
  t
)

;; ----------------------------------------------------------------------------
;; 7. Skill Collection Catalog & Startup Bootstrap
;; ----------------------------------------------------------------------------

let((selfPath parts dir entry rec enabledCnt)
  selfPath = simplifyFilename(get_filename(piport))
  parts = parseString(selfPath "/")
  dir = if(equal(substring(selfPath 1 1) "/") "/" "")
  when(cdr(parts)
    dir = strcat(dir buildString(reverse(cdr(reverse(parts))) "/") "/")
  )
  avsRootDir = dir

  ;; Built-in skill collection catalog.
  ;; Set 'defaultEnabled to nil on any skill to keep it OFF at startup
  ;; (it remains available to turn ON anytime under AwesomeSkills -> Manage Skills).
  avsSkillCatalog = list(
    list(nil
      'id             'vpwl_visual_editor
      'label          "VPWL Visual Editor"
      'path           "skills/vpwl_visual_editor/vpwl_visual_editor.il"
      'defaultEnabled t
      'description    "Interactive waveform editor for analogLib/vpwl and vpwlf"
    )
    list(nil
      'id             'cn_note
      'label          "CNote"
      'path           "skills/cn_note/cn_note.il"
      'defaultEnabled t
      'description    "Unified IC25.1+ Native TrueType / Pre-IC25.1 External TTF Chinese notes"
    )
    list(nil
      'id             'property_plus
      'label          "Property+"
      'path           "skills/property_plus/property_plus.il"
      'defaultEnabled t
      'description    "In-place geQuerySelSet() toggle inside standard 'q' properties"
    )
  )

  avsUnifiedMenuActive = t
  avsBatchLoading = t
  avsRegisterDeTriggers()

  foreach(entry avsSkillCatalog
    avsSeedCatalogEntry(entry)
  )

  enabledCnt = 0
  foreach(sid avsState->skillOrder
    rec = avsGetSkillRecord(sid)
    when(rec && rec->enabled
      if(stringp(rec->path) && strlen(rec->path) > 0 then
        when(avsLoadSkillFile(rec)
          rec->loaded = t
          enabledCnt = enabledCnt + 1
        )
      else
        when(avsCallableP(rec->enableFn)
          errset(funcall(rec->enableFn) t)
        )
        enabledCnt = enabledCnt + 1
      )
    )
  )

  avsState->initialized = t
  avsBatchLoading = nil
  when(avsUiReadyP()
    avsRefreshMenus()
  )
  printf("AwesomeVirtuosoSkills: active (%d enabled / %d in catalog).\n"
    enabledCnt length(avsState->skillOrder))
  t
)
