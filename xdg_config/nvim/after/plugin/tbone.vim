" vim-tbone operators: send lines to a tmux pane.
" gz{motion} / gzz / {Visual}gz   :Twrite the lines
" gZ{motion} / gZZ / {Visual}gZ   send-keys line by line
" [count] re-prompts the target pane (remembered per buffer in b:tbone_write_pane).
if exists('g:loaded_tbone_operators') || exists(':Twrite') != 2
  finish
endif
let g:loaded_tbone_operators = 1

function! s:TboneTarget(count) abort
  let l:target = get(b:, 'tbone_write_pane', '')
  if a:count > 0 || empty(l:target)
    " vim-tbone exposes commands only; completion and raw send-keys live in autoload/tbone.vim.
    let l:target = input('Twrite target: ', l:target, 'custom,tbone#complete_panes')
    if empty(l:target) | return '' | endif
    let b:tbone_write_pane = l:target
  endif
  return l:target
endfunction
function! s:TboneRun(kind, count, l1, l2) abort
  let l:target = s:TboneTarget(a:count)
  if empty(l:target) | return | endif
  if a:kind ==# 'twrite'
    execute a:l1 . ',' . a:l2 . 'Twrite ' . l:target
  else
    call tbone#send_keys(l:target, join(getline(a:l1, a:l2), "\r") . "\r")
  endif
endfunction
" v:count is captured here because it is gone by the time 'operatorfunc' runs.
function! s:TboneSetup(kind) abort
  let s:tbone_kind = a:kind
  let s:tbone_count = v:count
  set operatorfunc=<SID>TboneOp
endfunction
function! s:TboneOp(type) abort
  call s:TboneRun(s:tbone_kind, s:tbone_count, line("'["), line("']"))
endfunction
nnoremap <silent> gz  :<C-U>call <SID>TboneSetup('twrite')<CR>g@
nnoremap <silent> gzz :<C-U>call <SID>TboneSetup('twrite')<CR>g@_
nnoremap <silent> gZ  :<C-U>call <SID>TboneSetup('keys')<CR>g@
nnoremap <silent> gZZ :<C-U>call <SID>TboneSetup('keys')<CR>g@_
xnoremap <silent> gz  :<C-U>call <SID>TboneRun('twrite', v:count, line("'<"), line("'>"))<CR>
xnoremap <silent> gZ  :<C-U>call <SID>TboneRun('keys', v:count, line("'<"), line("'>"))<CR>
