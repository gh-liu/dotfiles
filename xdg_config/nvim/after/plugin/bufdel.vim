" Delete the current buffer without closing windows (Vim 8.2+ and Neovim).
" Provides :BufDelete[!] and d<leader>.
if exists('g:loaded_bufdel')
  finish
endif
let g:loaded_bufdel = 1

function! s:BufDelete(bang) abort
  let cur = bufnr('%')
  if !a:bang && &buftype ==# 'terminal'
    let running = has('nvim') ? jobwait([&channel], 0)[0] == -1 : term_getstatus(cur) =~# '\<running\>'
    if running
      echohl ErrorMsg | echomsg 'Terminal job is still running (add ! to end the job)' | echohl None
      return
    endif
  endif
  if !a:bang && &modified
    echohl ErrorMsg | echomsg 'E89: No write since last change for buffer ' . cur | echohl None
    return
  endif
  let wins = win_findbuf(cur)
  if !a:bang && exists('+winfixbuf')
    for win in wins
      if getwinvar(win, '&winfixbuf', 0)
        echohl ErrorMsg | echomsg "E1513: Cannot switch buffer. 'winfixbuf' is enabled" | echohl None
        return
      endif
    endfor
  endif
  let alt = bufnr('#')
  let target = (alt > 0 && alt != cur && buflisted(alt)) ? alt : get(filter(range(1, bufnr('$')), 'v:val != cur && buflisted(v:val)'), 0, 0)
  let bang = a:bang ? '!' : ''
  for win in wins
    if target > 0
      call win_execute(win, 'buffer' . bang . ' ' . target)
    else
      call win_execute(win, 'enew' . bang)
      let target = winbufnr(win)
    endif
  endfor
  if bufexists(cur)
    silent execute 'bdelete' . bang . ' ' . cur
  endif
endfunction

command! -bang BufDelete call s:BufDelete(<bang>0)
nnoremap <silent> d<leader> <Cmd>call <SID>BufDelete(0)<CR>
