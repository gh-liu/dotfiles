" Syntax highlighting for quickfix/loclist formatted by after/plugin/quickfixtextfunc.lua.
if exists('b:current_syntax')
  syntax clear
endif

" Prefix region: everything before ` |lnum:col|`, ` │ `, or end of line (status-only / bare path).
" Anchoring path/stage/hash/status rules here prevents highlighting code text like `a/b` or URLs.
syn match qfPrefix /^\%(\a\+:\/\/\)\@!.\{-}\ze\(\s\+|\s*\d\+:\d\+\s*|\|\s\+│\s\+\|$\)/ transparent contains=qfFile,qfDir,qfHash,qfStage,qfStatusA,qfStatusD,qfStatusM,qfStatusR,qfStatusU,qfStatusW

" Bare/root-level filename inside prefix (defined before more specific prefix groups)
syn match qfFile /[^/ │:|]\+/ contained

" File directory inside prefix (chains to qfFile for basename)
syn match qfDir /\f\+\// contained nextgroup=qfFile

" Fugitive stage / hash markers (inside prefix)
syn match qfStage /\<\(INDEX\|BASE\|TARGET\|MERGE\)\ze:/ contained
syn match qfHash /\<\x\{7,12}\ze\([:~^]\|)\|\s\|$\)/ contained

" Fugitive status badges (line start inside prefix)
syn match qfStatusA /^A\ze\s\{2,}/ contained
syn match qfStatusD /^D\ze\s\{2,}/ contained
syn match qfStatusM /^[MT]\ze\s\{2,}/ contained
syn match qfStatusR /^[RC]\ze\s\{2,}/ contained
syn match qfStatusU /^U\ze\s\{2,}/ contained
syn match qfStatusW /^[BX]\ze\s\{2,}/ contained

" Line:col block produced by quickfixtextfunc (` |lnum:col| [E|W|I|N|H] text`)
syn match qfPosBlock /|\s*\d\+:\d\+\s*|/ contains=qfPipe,qfPos nextgroup=qfSeverityE,qfSeverityW,qfSeverityI,qfSeverityH,qfSymbolKind skipwhite
syn match qfPipe /|/ contained
syn match qfPos /\d\+:\d\+/ contained

" Severity letter immediately after |lnum:col| (ambiguous with code starting with single-letter var)
syn match qfSeverityE /E\ze\s/ contained
syn match qfSeverityW /W\ze\s/ contained
syn match qfSeverityI /I\ze\s/ contained
syn match qfSeverityH /[NH]\ze\s/ contained

" Text-only separator (`prefix │ body`)
syn match qfSep /│/ nextgroup=qfSymbolKind,qfDiffStat,qfDiffBin,qfDate skipwhite

" Fugitive log / stash metadata & diffstat (anchored after separator)
syn match qfDate /\<\d\{4}-\d\{2}-\d\{2}\>/ contained nextgroup=qfStash skipwhite
syn match qfStash /\<stash@{\d\+}/ contained nextgroup=qfUntracked skipwhite
syn match qfUntracked /\[+u\]/ contained
syn match qfLogRefs /(\%(HEAD\|tag: \|[^,()]\+\)\%(,\s*\%(HEAD\|tag: \|[^,()]\+\)\)*)$/
syn match qfLogHunk /\s@@\+.\{-}\%(\s*@@\+\)\?$/

" Rename / copy hint (`  ← old (95%)`), kept top-level so filenames containing ` │ ` do not split it
syn match qfRenameHint /\s\{2,}←\s.*$/

syn match qfDiffStat /\(+\d\+\s\+-\d\+\|\d\+\s\+[+-]\+\)$/ contained transparent contains=qfDiffCount,qfDiffPlus,qfDiffMinus
syn match qfDiffCount /\d\+\ze\s\+[+-]\+$/ contained
syn match qfDiffPlus /+\d\+\|++*/ contained
syn match qfDiffMinus /-\d\+\|--*/ contained
syn match qfDiffBin /\(Binary file\|Bin \d\+ -> \d\+ bytes\)$/ contained

" LSP symbol kind prefix
syn match qfSymbolKind /\[\a\+\]/ contained

hi def link qfPipe Delimiter
hi def link qfSep Delimiter
hi def link qfPos LineNr
hi def link qfSeverityE DiagnosticError
hi def link qfSeverityW DiagnosticWarn
hi def link qfSeverityI DiagnosticInfo
hi def link qfSeverityH DiagnosticHint
hi def link qfStage Title
hi def link qfHash Number
hi def link qfStash Title
hi def link qfUntracked DiagnosticWarn
hi def link qfDir NonText
hi def link qfFile Directory
hi def link qfStatusA Added
hi def link qfStatusD Removed
hi def link qfStatusM Changed
hi def link qfStatusR DiagnosticInfo
hi def link qfStatusU DiagnosticError
hi def link qfStatusW DiagnosticWarn
hi def link qfRenameHint Comment
hi def link qfDate Number
hi def link qfLogRefs Function
hi def link qfLogHunk Comment
hi def link qfDiffCount Number
hi def link qfDiffPlus Added
hi def link qfDiffMinus Removed
hi def link qfDiffBin Comment
hi def link qfSymbolKind Special

let b:current_syntax = 'qf'
