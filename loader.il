;; ============================================================================
;; AwesomeVirtuosoSkills — Unified Loader
;; ============================================================================
;; Usage (in Virtuoso CIW or ~/.cdsinit):
;;   load("/path/to/AwesomeVirtuosoSkills/loader.il")
;;
;; Comment out any entry in `enabledSkills` below to disable it.
;; ============================================================================

let((selfPath parts dir relPath fullPath enabledSkills)
  selfPath = simplifyFilename(get_filename(piport))
  parts = parseString(selfPath "/")
  dir = if(equal(substring(selfPath 1 1) "/") "/" "")
  when(cdr(parts)
    dir = strcat(dir buildString(reverse(cdr(reverse(parts))) "/") "/")
  )

  enabledSkills = list(
    "skills/vpwl_visual_editor/vpwl_visual_editor.il"
  )

  foreach(relPath enabledSkills
    fullPath = strcat(dir relPath)
    if(isFile(fullPath) then
      load(fullPath)
    else
      warn("AwesomeVirtuosoSkills: skill file not found: %s\n" fullPath)
    )
  )
  t
)
