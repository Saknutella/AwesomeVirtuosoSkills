;;; ============================================================================
;;; cnv2_hooks.il - Idempotent pre-IC25.1 lifecycle hooks & lightweight
;;;                 modifiedCounter watcher for automatic Chinese overlay sync.
;;;                 100% headless-safe; ZERO IC25.1 APIs.
;;; ============================================================================

unless(boundp('cnV2SyncState) && tablep(cnV2SyncState)
  cnV2SyncState = makeTable('cnV2SyncState nil)
)

unless(boundp('cnV2TrackedWins) && tablep(cnV2TrackedWins)
  cnV2TrackedWins = makeTable('cnV2TrackedWins nil)
)

unless(boundp('cnV2WatcherRunning)
  cnV2WatcherRunning = nil
)

unless(boundp('cnV2WatcherInterval) && fixp(cnV2WatcherInterval)
  cnV2WatcherInterval = 2  ;; 2 tenths of a second = 200 ms (instant native m/c/Del/u sync)
)

unless(boundp('cnV2HooksRegistered)
  cnV2HooksRegistered = nil
)

unless(boundp('cnV2Active)
  cnV2Active = t
)

;; ----------------------------------------------------------------------------
;; Window / CellView Filtering & Fast Fingerprinting
;; ----------------------------------------------------------------------------

procedure(cnV2IsSchematicWindow(win)
  let((ciw vt)
    ciw = if(isCallable('hiGetCIWindow) then car(errset(hiGetCIWindow())) else nil)
    if(win && win != ciw && isCallable('deGetViewType) then
      vt = car(errset(deGetViewType(win)))
      or(vt == "schematic" vt == "schematicSymbol")
    else
      nil
    )
  )
)

procedure(cnV2CellViewNoteFingerprint(cv)
  let((items p)
    items = nil
    when(cv && isCallable('dbobjectp) && dbobjectp(cv)
      foreach(s car(errset(cv~>shapes))
        when(cnV2IsV2Label(s)
          p = cnV2ReadNoteProps(s)
          when(p
            items = cons(
              list(s p->backend p->xy p->orient p->justify p->height
                   p->text p->font p->style p->color p->lineSpacing p->fallback)
              items
            )
          )
        )
      )
    )
    items
  )
)

;; Sync overlays for a single cellView.
;; Fast O(1) path skips work unless force=t, modifiedCounter/shapes count changed,
;; or preview state flipped. Even when modifiedCounter changes (e.g. wire edit),
;; skips re-rendering if the v2 note fingerprint is unchanged.
procedure(cnV2SyncCellView(cv @optional (force nil) (allowIpc t))
  prog((curMod curLen curPrev curEng prev prevMod prevLen prevFp prevPrev prevEng fp)
    unless(cv && isCallable('dbobjectp) && dbobjectp(cv)
      return(nil)
    )
    curMod = car(errset(cv~>modifiedCounter))
    curLen = length(car(errset(cv~>shapes)))
    curPrev = (cnV2PreviewFallback != nil)
    curEng = if(isCallable('cnV2ResolveEngine) then cnV2ResolveEngine(cnV2RenderEngine) else 'overlay)
    prev = cnV2SyncState[cv]

    when(prev && !force
      prevMod = nth(0 prev)
      prevLen = nth(1 prev)
      prevFp = nth(2 prev)
      prevPrev = nth(3 prev)
      prevEng = nth(4 prev)
      when(curMod == prevMod && curLen == prevLen && curPrev == prevPrev && curEng == prevEng
        return(nil)
      )
    )

    fp = cnV2CellViewNoteFingerprint(cv)
    when(prev && !force
      prevFp = nth(2 prev)
      prevPrev = nth(3 prev)
      prevEng = nth(4 prev)
      when(equal(fp prevFp) && curPrev == prevPrev && curEng == prevEng
        cnV2SyncState[cv] = list(curMod curLen fp curPrev curEng)
        return(nil)
      )
    )

    cnV2SyncState[cv] = list(curMod curLen fp curPrev curEng)
    when(isCallable('cnV2RenderCellView)
      car(errset(cnV2RenderCellView(cv allowIpc)))
    )
    cnV2RedrawCellViewWindows(cv)
    return(t)
  )
)

procedure(cnV2SyncWindow(win @optional (force nil) (allowIpc t))
  prog((cv)
    unless(win && isCallable('geGetWindowCellView)
      return(nil)
    )
    when(cnV2IsSchematicWindow(win)
      unless(cnV2TrackedWins[win]
        cnV2TrackedWins[win] = t
        when(isCallable('hiRegCloseProc)
          errset(hiRegCloseProc(win 'cnV2WinCloseCB))
        )
      )
      cv = car(errset(geGetWindowCellView(win)))
      when(cv
        return(cnV2SyncCellView(cv force allowIpc))
      )
    )
    return(nil)
  )
)

;; ----------------------------------------------------------------------------
;; Lifecycle Trigger Callbacks
;; ----------------------------------------------------------------------------

procedure(cnV2PostInstallTrig(args)
  prog((win act)
    unless(cnV2Active
      return(t)
    )
    win = if(listp(args) then args->window else nil)
    act = if(listp(args) then args->action else nil)
    cond(
      (act == 'close
        when(win
          cnV2WinCloseCB(win)
        )
      )
      (win
        ;; Force sync on install/pop/swap/reset/change/copyInstall; normal sync otherwise
        when(isCallable('cnV2EnsureNoteFormButtons)
          car(errset(cnV2EnsureNoteFormButtons()))
        )
        when(isCallable('cnV2InstallNoteBindKeys)
          car(errset(cnV2InstallNoteBindKeys()))
        )
        when(isCallable('cnV2VersionAtLeast) && car(errset(cnV2VersionAtLeast(25 1))) &&
             isCallable('cnV2NativeIsReady) && car(errset(cnV2NativeIsReady())) &&
             isCallable('cnV2ApplyMaxLabelSize)
          car(errset(cnV2ApplyMaxLabelSize(win)))
        )
        cnV2SyncWindow(win
          or(act == 'install act == 'pop act == 'swap act == 'reset
             act == 'change act == 'copyInstall act == 'push act == 'save)
          t)
      )
    )
    return(t)
  )
)

procedure(cnV2CurWinCB(winNum)
  let((w)
    when(cnV2Active && fixp(winNum) && winNum > 0 && isCallable('window)
      w = car(errset(window(winNum)))
      when(w && cnV2IsSchematicWindow(w)
        cnV2SyncWindow(w nil t)
      )
    )
    t
  )
)

procedure(cnV2WinCloseCB(win)
  when(win && boundp('cnV2GhostWin) && cnV2GhostWin == win && isCallable('cnV2GhostStop)
    car(errset(cnV2GhostStop()))
  )
  when(win && tablep(cnV2TrackedWins)
    remove(win cnV2TrackedWins)
  )
  when(win && boundp('cnV2SavedWinMaxLabelSize) && tablep(cnV2SavedWinMaxLabelSize)
    remove(win cnV2SavedWinMaxLabelSize)
  )
  t
)

procedure(cnV2PurgeCB(cv)
  when(cv
    when(boundp('cnV2GhostCv) && cnV2GhostCv == cv && isCallable('cnV2GhostStop)
      car(errset(cnV2GhostStop()))
    )
    when(isCallable('cnV2ClearCellView)
      errset(cnV2ClearCellView(cv))
    )
    when(tablep(cnV2SyncState)
      remove(cv cnV2SyncState)
    )
  )
  t
)

procedure(cnV2PostSaveCB(cv)
  when(cnV2Active && cv
    cnV2SyncCellView(cv nil t)
  )
  t
)

procedure(cnV2PreCheckCB(cv)
  when(cnV2Active && cv
    cnV2SyncCellView(cv nil nil)
  )
  t
)

;; ----------------------------------------------------------------------------
;; Lightweight Active-Window Watcher (catches Move/Copy/Delete/Undo/Redo)
;; ----------------------------------------------------------------------------

procedure(cnV2WatcherTick()
  when(cnV2WatcherRunning && cnV2Active
    let((w)
      when(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) && isCallable('hiGetCurrentWindow)
        w = car(errset(hiGetCurrentWindow()))
        when(w && cnV2IsSchematicWindow(w)
          car(errset(cnV2SyncWindow(w nil t)))
          when(isCallable('cnV2EnsureNoteFormButtons)
            car(errset(cnV2EnsureNoteFormButtons()))
          )
        )
      )
    )
    when(cnV2WatcherRunning && cnV2Active && isCallable('hiRegTimer)
      errset(hiRegTimer("cnV2WatcherTick()" cnV2WatcherInterval))
    )
  )
  t
)

procedure(cnV2StartWatcher()
  prog(()
    unless(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) && isCallable('hiRegTimer)
      return(nil)
    )
    when(cnV2WatcherRunning
      return(t)
    )
    cnV2WatcherRunning = t
    errset(hiRegTimer("cnV2WatcherTick()" cnV2WatcherInterval))
    return(t)
  )
)

procedure(cnV2StopWatcher()
  cnV2WatcherRunning = nil
  t
)

;; ----------------------------------------------------------------------------
;; Registration, Selective Unregistration, Open-Window Attach, Clean Uninstall
;; ----------------------------------------------------------------------------

procedure(cnV2WantBannerMenuP()
  and(
    boundp('cnV2EnableBannerMenu)
    cnV2EnableBannerMenu
    !(boundp('avsUnifiedMenuActive) && avsUnifiedMenuActive)
  )
)

procedure(cnV2RegisterDeTriggersFor(viewType)
  prog((info menuTrigs postTrigs needMenu needPost)
    unless(isCallable('deRegUserTriggers) && isCallable('deGetAppInfo)
      return(nil)
    )
    info = car(errset(deGetAppInfo(viewType)))
    unless(info return(nil))
    menuTrigs = info->userMenuTrigList
    postTrigs = info->userPostInstallTrigList
    needMenu = cnV2WantBannerMenuP() && !member('cnV2MenuTrig menuTrigs)
    needPost = !member('cnV2PostInstallTrig postTrigs)
    cond(
      (needMenu && needPost
        errset(deRegUserTriggers(viewType nil 'cnV2MenuTrig 'cnV2PostInstallTrig))
      )
      (needMenu
        errset(deRegUserTriggers(viewType nil 'cnV2MenuTrig nil))
      )
      (needPost
        errset(deRegUserTriggers(viewType nil nil 'cnV2PostInstallTrig))
      )
    )
    return(t)
  )
)

;; Selectively remove ONLY 'cnV2MenuTrig and 'cnV2PostInstallTrig for viewType
;; without clobbering v1 ('cnSchMenuTrigger) or PDK triggers.
procedure(cnV2UnregisterDeTriggersFor(viewType)
  prog((info appTrigs menuTrigs postTrigs newMenu newPost hasOurs checkInfo)
    unless(isCallable('deGetAppInfo)
      return(nil)
    )
    info = car(errset(deGetAppInfo(viewType)))
    unless(info return(nil))
    appTrigs = copy(info->userAppTrigList)
    menuTrigs = copy(info->userMenuTrigList)
    postTrigs = copy(info->userPostInstallTrigList)
    hasOurs = or(member('cnV2MenuTrig menuTrigs) member('cnV2PostInstallTrig postTrigs))
    unless(hasOurs return(t))

    newMenu = remq('cnV2MenuTrig menuTrigs)
    newPost = remq('cnV2PostInstallTrig postTrigs)

    ;; Try direct DPL mutation first
    info->userMenuTrigList = newMenu
    info->userPostInstallTrigList = newPost

    ;; Verify against deGetAppInfo: if it returned a snapshot copy, use 1-arg
    ;; deUnRegUserTriggers and immediately restore all non-cnV2 triggers in order.
    checkInfo = car(errset(deGetAppInfo(viewType)))
    when(checkInfo &&
         (member('cnV2MenuTrig checkInfo->userMenuTrigList) ||
          member('cnV2PostInstallTrig checkInfo->userPostInstallTrigList))
      when(isCallable('deUnRegUserTriggers) && isCallable('deRegUserTriggers)
        errset(deUnRegUserTriggers(viewType))
        foreach(tr appTrigs
          when(tr errset(deRegUserTriggers(viewType tr nil nil)))
        )
        foreach(tr newMenu
          when(tr errset(deRegUserTriggers(viewType nil tr nil)))
        )
        foreach(tr newPost
          when(tr errset(deRegUserTriggers(viewType nil nil tr)))
        )
      )
    )
    return(t)
  )
)

procedure(cnV2AttachToOpenWindows()
  prog((wins cnt)
    unless(isCallable('hiGraphicMode) && car(errset(hiGraphicMode())) && isCallable('hiGetWindowList)
      return(0)
    )
    wins = car(errset(hiGetWindowList()))
    cnt = 0
    foreach(w wins
      when(cnV2IsSchematicWindow(w)
        when(isCallable('cnV2AttachMenuToWindow)
          car(errset(cnV2AttachMenuToWindow(w)))
        )
        when(isCallable('cnV2VersionAtLeast) && car(errset(cnV2VersionAtLeast(25 1))) &&
             isCallable('cnV2NativeIsReady) && car(errset(cnV2NativeIsReady())) &&
             isCallable('cnV2ApplyMaxLabelSize)
          car(errset(cnV2ApplyMaxLabelSize(w)))
        )
        cnV2SyncWindow(w t t)
        cnt = cnt + 1
      )
    )
    when(isCallable('cnV2EnsureNoteFormButtons)
      car(errset(cnV2EnsureNoteFormButtons()))
    )
    return(cnt)
  )
)

procedure(cnV2RegisterHooks()
  prog(()
    cnV2Active = t
    unless(isCallable('hiGraphicMode) && car(errset(hiGraphicMode()))
      return(nil)
    )
    cnV2RegisterDeTriggersFor("schematic")
    cnV2RegisterDeTriggersFor("schematicSymbol")

    unless(cnV2HooksRegistered
      when(isCallable('hiRegCurWindowTrigger)
        errset(hiRegCurWindowTrigger('cnV2CurWinCB))
      )
      when(isCallable('dbRegPurgeTrigger)
        errset(dbRegPurgeTrigger('cnV2PurgeCB))
      )
      when(isCallable('dbRegPostSaveTrigger)
        errset(dbRegPostSaveTrigger('cnV2PostSaveCB))
      )
      when(isCallable('schRegPreCheckTrigger)
        errset(schRegPreCheckTrigger('cnV2PreCheckCB))
      )
      cnV2HooksRegistered = t
    )

    when(isCallable('cnV2EnsureNoteFormButtons)
      car(errset(cnV2EnsureNoteFormButtons()))
    )
    when(isCallable('cnV2InstallNoteBindKeys)
      car(errset(cnV2InstallNoteBindKeys()))
    )
    when(isCallable('cnV2InstallQHook)
      car(errset(cnV2InstallQHook()))
    )
    cnV2StartWatcher()
    return(t)
  )
)

;; Idempotent re-enable entrypoint (used by AwesomeVirtuosoSkills loader & CIW).
procedure(cnV2EnablePlugin()
  cnV2Active = t
  when(isCallable('cnV2EnsureBundledTools)
    car(errset(cnV2EnsureBundledTools()))
  )
  when(isCallable('cnV2InitDefaultFonts) && null(cnV2ListFonts())
    car(errset(cnV2InitDefaultFonts()))
  )
  when(isCallable('cnV2VersionAtLeast) && car(errset(cnV2VersionAtLeast(25 1))) && isCallable('cnV2NativeAutoInit)
    car(errset(cnV2NativeAutoInit()))
    when(isCallable('cnV2NativeIsReady) && car(errset(cnV2NativeIsReady())) && isCallable('cnV2ApplyMaxLabelSize)
      car(errset(cnV2ApplyMaxLabelSize()))
    )
  )
  cnV2RegisterHooks()
  cnV2AttachToOpenWindows()
  when(isCallable('cnV2RegisterWithLoader)
    car(errset(cnV2RegisterWithLoader()))
  )
  t
)

procedure(cnV2Uninstall()
  let((wins cv cvsToClear preTrigs)
    cnV2Active = nil
    cnV2StopWatcher()
    when(isCallable('cnV2GhostStop)
      car(errset(cnV2GhostStop()))
    )

    when(isCallable('hiUnregCurWindowTrigger)
      errset(hiUnregCurWindowTrigger('cnV2CurWinCB))
    )
    when(isCallable('dbUnregPurgeTrigger)
      errset(dbUnregPurgeTrigger('cnV2PurgeCB))
    )
    when(isCallable('dbUnregPostSaveTrigger)
      errset(dbUnregPostSaveTrigger('cnV2PostSaveCB))
    )
    when(isCallable('schUnregPreCheckTrigger)
      preTrigs = if(isCallable('schGetPreCheckTriggers) then car(errset(schGetPreCheckTriggers())) else nil)
      when(null(preTrigs) || member("cnV2PreCheckCB" preTrigs) || member('cnV2PreCheckCB preTrigs)
        errset(schUnregPreCheckTrigger('cnV2PreCheckCB))
      )
    )

    cnV2UnregisterDeTriggersFor("schematic")
    cnV2UnregisterDeTriggersFor("schematicSymbol")
    when(isCallable('cnV2DetachMenuFromOpenWindows)
      car(errset(cnV2DetachMenuFromOpenWindows()))
    )
    when(isCallable('cnV2RemoveNoteFormButtons)
      car(errset(cnV2RemoveNoteFormButtons()))
    )
    when(isCallable('cnV2RestoreNoteBindKeys)
      car(errset(cnV2RestoreNoteBindKeys()))
    )
    when(isCallable('cnV2UninstallQHook)
      car(errset(cnV2UninstallQHook()))
    )
    cnV2HooksRegistered = nil

    ;; Collect ALL cellViews (both open graphic windows AND headless/tracked hilight sets)
    cvsToClear = nil
    when(isCallable('hiGetWindowList) && isCallable('geGetWindowCellView)
      wins = car(errset(hiGetWindowList()))
      foreach(w wins
        when(cnV2IsSchematicWindow(w)
          cv = car(errset(geGetWindowCellView(w)))
          when(cv && !member(cv cvsToClear)
            cvsToClear = cons(cv cvsToClear)
          )
        )
      )
    )
    when(boundp('cnV2HilightSets) && tablep(cnV2HilightSets)
      foreach(cv copy(cnV2HilightSets->?)
        when(cv && !member(cv cvsToClear)
          cvsToClear = cons(cv cvsToClear)
        )
      )
    )
    when(tablep(cnV2SyncState)
      foreach(cv copy(cnV2SyncState->?)
        when(cv && !member(cv cvsToClear)
          cvsToClear = cons(cv cvsToClear)
        )
      )
    )
    foreach(cv cvsToClear
      when(isCallable('cnV2ClearCellView)
        errset(cnV2ClearCellView(cv))
      )
    )

    cnV2SyncState = makeTable('cnV2SyncState nil)
    cnV2TrackedWins = makeTable('cnV2TrackedWins nil)
    when(boundp('cnV2BBoxTable) && tablep(cnV2BBoxTable)
      cnV2BBoxTable = makeTable('cnV2BBoxTable nil)
    )

    ;; Restore IC25.1+ fontsOverride* / FONTCONFIG_FILE if we modified them
    when(isCallable('cnV2NativeRestoreEnvironment)
      car(errset(cnV2NativeRestoreEnvironment()))
    )
    ;; Restore fallback LPP visibility so stock fallback notices reappear cleanly
    when(isCallable('cnV2RestoreAllFallbackVisibility)
      car(errset(cnV2RestoreAllFallbackVisibility()))
    )
    cnV2RedrawCellViewWindows(nil)
    when(isCallable('avsMarkSkillDisabled)
      car(errset(avsMarkSkillDisabled("cn_note")))
    )
    printf("[cnfont_v2] Disabled overlays, hooks, and restored stock fallback label visibility.\n")
    t
  )
)
