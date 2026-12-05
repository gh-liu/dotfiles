" ============================================================================
" Compiler: buf_build
" Purpose: Parse `buf build` / `buf lint` output for quickfix navigation
" Optimized for: buf build, buf lint
" ============================================================================

if exists("current_compiler")
  finish
endif
let current_compiler = "buf_build"

if exists(":CompilerSet") != 2
  command -nargs=* CompilerSet setlocal <args>
endif

let s:cpo_save = &cpo
set cpo-=C

" Build command: `buf build` validates and compiles proto files
CompilerSet makeprg=buf\ build

" Pattern 1: Primary error format with line and column
" Matches: "api/rpc.proto:414:11:cannot find `foo.bar` in this scope"
CompilerSet errorformat=%E%f:%l:%c:%m

" Pattern 2: Error with only line number (no column)
" Matches: "api/foo.proto:7:imported file does not exist"
CompilerSet errorformat+=%E%f:%l:%m

let &cpo = s:cpo_save
unlet s:cpo_save

" vim: set ft=vim
