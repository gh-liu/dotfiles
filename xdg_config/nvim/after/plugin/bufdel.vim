" Delete the current buffer without closing windows (Vim 8.2+ and Neovim).
" Provides :BufDelete[!] and d<leader>.
function! s:BufDelete(bang) abort
  let cur = bufnr('%')
  if !a:bang && &modified
    echohl ErrorMsg | echomsg 'E89: No write since last change for buffer ' . cur | echohl None
    return
  endif
  let alt = bufnr('#')
  let target = (alt > 0 && alt != cur && buflisted(alt)) ? alt : get(filter(range(1, bufnr('$')), 'v:val != cur && buflisted(v:val)'), 0, 0)
  for win in win_findbuf(cur)
    if target > 0
      call win_execute(win, 'buffer ' . target)
    else
      call win_execute(win, 'enew')
      let target = winbufnr(win)
    endif
  endfor
  if bufexists(cur)
    silent! execute 'bdelete' . (a:bang ? '!' : '') . ' ' . cur
  endif
endfunction

command! -bang BufDelete call s:BufDelete(<bang>0)
nnoremap <silent> d<leader> <Cmd>call <SID>BufDelete(0)<CR>
