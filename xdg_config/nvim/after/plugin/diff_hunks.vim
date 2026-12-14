" Diff/conflict hunk navigation and textobject (adapted from tpope/vim-unimpaired).
" Intentionally overrides Neovim 0.13 Visual [n/]n treesitter sibling selection.
if exists('g:loaded_diff_hunks')
  finish
endif
let g:loaded_diff_hunks = 1

nnoremap <silent> [n :<C-U>call <SID>Context(1)<CR>
nnoremap <silent> ]n :<C-U>call <SID>Context(0)<CR>
xnoremap <silent> [n :<C-U>exe 'normal! gv'<Bar>call <SID>Context(1)<CR>
xnoremap <silent> ]n :<C-U>exe 'normal! gv'<Bar>call <SID>Context(0)<CR>
onoremap <silent> [n :<C-U>call <SID>ContextMotion(1)<CR>
onoremap <silent> ]n :<C-U>call <SID>ContextMotion(0)<CR>

function! s:Context(reverse) abort
  for _ in range(v:count1)
    call search('^\(@@ .* @@\|[<=>|]\{7}[<=>|]\@!\)', a:reverse ? 'bW' : 'W')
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
