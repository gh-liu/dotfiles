" Git output syntax extensions

let s:line1 = getline(1)
let s:is_stash_list = s:line1 =~# '^\x\{4,10\}\s\+\d\{4\}-\d\{2\}-\d\{2\}\s\+stash@{'
let s:is_custom_log = !s:is_stash_list && s:line1 =~# '^\x\{7,16\} '
let s:is_graph_log = s:line1 =~# '^[|\/\\_ ]\{-\}\*[|\/\\_ ]\{-\} \x\{7,\} '

" Highlight git stash list entries
" Git stash list format: hash date stash@{n} message
" Example: 83f296c 2026-01-07 stash@{0}  commit message
if s:is_stash_list
  syn match gitStashIndex   /stash@{\d\+}/ contains=gitStashBraces
  syn match gitStashDate    /\s\zs\d\{4\}-\d\{2\}-\d\{2\}\ze\s.*stash@{/
  syn match gitStashHash    /^\x\{4,10\}\ze\s.*stash@{/
  syn match gitStashBraces  /[{}]/       contained

  hi def link gitStashHash     Identifier
  hi def link gitStashDate     Number
  hi def link gitStashIndex    Function
  hi def link gitStashBraces   Delimiter
endif

" Fold each commit in custom pretty `git log` output (e.g.
"   git log --pretty="%h%d %s  %aN (%cr)" -L :func:file
" ), where each entry starts with an abbreviated hash instead of
" `commit <fullhash>` and is therefore not covered by the runtime
" gitHead fold region.
if s:is_custom_log
  syn region gitLogEntry matchgroup=gitHashAbbrev start=/^\x\{7,16\}\ze / end=/^\%(\x\{7,16\} \)\@=/ keepend fold contains=gitLogRefs,gitLogMeta,gitDiff,gitDiffMerge,@NoSpell
elseif s:is_graph_log
  syn match  gitLogGraph /^[|\/\\_ ]*\*[|\/\\_ ]*\ze\x\{7,\} / nextgroup=gitLogEntry contains=gitLogGraphStar,@NoSpell
  syn region gitLogEntry matchgroup=gitHashAbbrev start=/\x\{7,\}\ze / end=/^\%([|\/\\_ ]\{-\}\*[|\/\\_ ]\{-\} \x\{7,\} \)\@=/ contained keepend fold contains=gitLogGraph,gitLogRefs,gitLogMeta,gitGraph,gitDiff,gitDiffMerge,@NoSpell
  syn match  gitLogGraph /^[|\/\\_ ]\+\s*$/ contained contains=gitLogGraphStar,@NoSpell
  syn match  gitLogGraphStar /\*/ contained contains=@NoSpell
endif

if s:is_custom_log || s:is_graph_log
  syn region gitLogRefs matchgroup=gitLogRefsDelimiter start=/\%(\%(^[|\/\\_ ]*\*[|\/\\_ ]*\|^\)\x\{7,\} \)\@<=(/ end=/)/ oneline contained contains=gitLogHead,gitLogTag,gitLogRefSep,@NoSpell
  syn match  gitLogHead  /\<HEAD\%( -> \)\=/ contained contains=@NoSpell
  syn match  gitLogTag   /\<tag: [^,)]\+/ contained contains=@NoSpell
  syn match  gitLogRefSep /, / contained contains=@NoSpell

  syn match  gitLogMeta  /  \zs\%(\%(  \)\@!.\)\+ ([^()]\+)$/ contained contains=gitLogDate,@NoSpell
  syn region gitLogDate  matchgroup=gitLogDateDelimiter start=/(/ end=/)$/ oneline contained contains=@NoSpell

  hi def link gitLogGraph         Delimiter
  hi def link gitLogGraphStar     Special
  hi def link gitLogRefs          gitReference
  hi def link gitLogRefsDelimiter Delimiter
  hi def link gitLogHead          Keyword
  hi def link gitLogTag           Type
  hi def link gitLogRefSep        Delimiter
  hi def link gitLogMeta          gitIdentity
  hi def link gitLogDate          gitDate
  hi def link gitLogDateDelimiter Delimiter
endif

unlet s:line1 s:is_stash_list s:is_custom_log s:is_graph_log
