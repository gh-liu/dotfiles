" Run Just recipes through vim-dispatch (:Just <recipe> [args] with recipe completion).
if exists('g:loaded_just') || exists(':Dispatch') != 2
  finish
endif
let g:loaded_just = 1

function! s:CompleteRecipe(arglead, cmdline, cursorpos) abort
  if !executable('just')
    return []
  endif
  let before = strpart(a:cmdline, 0, a:cursorpos)
  if len(split(before, '\s\+', 1)) > 2
    return []
  endif
  let out = system(['just', '--summary', '--unsorted'])
  if v:shell_error
    return []
  endif
  return filter(split(out), 'stridx(v:val, a:arglead) == 0')
endfunction

command! -nargs=+ -complete=customlist,s:CompleteRecipe Just Dispatch just <args>
