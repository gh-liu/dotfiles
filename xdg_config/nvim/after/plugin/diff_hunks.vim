" Diff/conflict hunk navigation and textobject (adapted from tpope/vim-unimpaired).
" Mapped to [x/]x to leave Neovim 0.13 Visual [n/]n treesitter node selection intact.
if exists('g:loaded_diff_hunks')
  finish
endif
let g:loaded_diff_hunks = 1

nnoremap <silent> [x :<C-U>call <SID>Context(1)<CR>
nnoremap <silent> ]x :<C-U>call <SID>Context(0)<CR>
xnoremap <silent> [x :<C-U>exe 'normal! gv'<Bar>call <SID>Context(1)<CR>
xnoremap <silent> ]x :<C-U>exe 'normal! gv'<Bar>call <SID>Context(0)<CR>
onoremap <silent> [x :<C-U>call <SID>ContextMotion(1)<CR>
onoremap <silent> ]x :<C-U>call <SID>ContextMotion(0)<CR>

function! s:Context(reverse) abort
  let flags = a:reverse ? 'bW' : 'W'
  let pat = '^\(@@ .* @@\|[<=>|]\{7}[<=>|]\@!\)'
  if mode() ==# 'n' && search(pat, flags . 'n') > 0
    normal! m'
  endif
  for _ in range(v:count1)
    call search(pat, flags)
  endfor
endfunction

function! s:ContextMotion(reverse) abort
  if a:reverse
    -
  endif
  call search('^@@ .* @@\|^diff \|^[<=>|]\{7}[<=>|]\@!', 'bWc')
  let line = getline('.')
  if line =~# '^diff '
    let end = search('^diff ', 'Wn') - 1
  elseif line =~# '^@@ '
    let end = search('^@@ .* @@\|^diff ', 'Wn') - 1
  elseif line =~# '^=\{7\}'
    +
    let end = search('^>\{7}>\@!', 'Wnc')
  elseif line =~# '^[<=>|]\{7\}'
    let end = search('^[<=>|]\{7}[<=>|]\@!', 'Wn') - 1
  else
    return
  endif
  if end <= 0
    let end = line('$')
  endif
  if end > line('.')
    execute 'normal! V' . (end - line('.')) . 'j'
  elseif end == line('.')
    normal! V
  endif
endfunction
