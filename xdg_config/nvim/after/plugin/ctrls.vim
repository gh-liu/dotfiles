" Global singleton :shell terminal toggler (Vim 9+ and Neovim).
" <C-s>      Jump between :shell and the previous window (new tab on first use).
" [N]<C-s>   Open :shell as a horizontal split N lines high in the current tab.

if exists('g:loaded_ctrls')
  finish
endif
let g:loaded_ctrls = 1

let s:term_buf = -1
let s:prevwid = 0

func! s:IsAlive(b) abort
  if a:b <= 0 || !bufexists(a:b)
    return v:false
  endif
  if has('nvim')
    let l:jid = getbufvar(a:b, 'terminal_job_id', -1)
    return l:jid > 0 && jobwait([l:jid], 0)[0] == -1
  endif
  return term_getstatus(a:b) =~# 'running'
endfunc

" Open a new window for :shell. cnt==0 -> new tab; otherwise full-width
" N-line split anchored to the bottom of the screen.
func! s:OpenWin(cnt) abort
  exe (a:cnt == 0 ? 'tab split' : 'botright ' . a:cnt . 'split')
  if a:cnt == 0 && has('nvim')
    setlocal cmdheight=0
  endif
endfunc

" Section: Restore or reuse the shell window

" Jump back to the previous window if currently inside :shell.
" Returns v:true when handled.
func! s:JumpBack(b) abort
  if a:b <= 0 || bufnr('%') != a:b
    return v:false
  endif
  if s:prevwid > 0 && win_gotoid(s:prevwid)
    return v:true
  endif
  if winnr('$') > 1
    wincmd p
  elseif tabpagenr('$') > 1
    tabprevious
  endif
  return v:true
endfunc

" Jump to an existing :shell buffer; open a new window if not displayed.
" Returns v:true when handled.
func! s:JumpTo(b, cnt) abort
  if !s:IsAlive(a:b)
    return v:false
  endif
  let ws = win_findbuf(a:b)
  if !empty(ws) && a:cnt == 0
    let cur_tab = tabpagenr()
    let target = ws[0]
    for w in ws
      if win_id2tabwin(w)[0] == cur_tab
        let target = w
        break
      endif
    endfor
    call win_gotoid(target)
  else
    call s:OpenWin(a:cnt)
    exe 'buffer' a:b
  endif
  return v:true
endfunc

" Section: Start a shell and handle the toggle

" Create a new :shell terminal.
func! s:Create(cnt) abort
  let stale = bufnr('^:shell$')
  if stale > 0 && !s:IsAlive(stale)
    silent! execute 'bwipeout!' stale
  endif
  call s:OpenWin(a:cnt)
  if has('nvim')
    terminal
    setlocal scrollback=-1 nobuflisted statusline=%f
    file :shell
    if bufname('#') =~# '^term://'
      bwipeout! #
    endif
  else
    terminal ++curwin
    setlocal nobuflisted statusline=%f
  endif
  let s:term_buf = bufnr('%')
  tnoremap <buffer> <C-s> <C-\><C-n><cmd>call <SID>CtrlS(0)<CR>
  return v:true
endfunc

func! s:CtrlS(cnt) abort
  if !s:IsAlive(s:term_buf)
    let existing = bufnr('^:shell$')
    let s:term_buf = s:IsAlive(existing) ? existing : -1
  endif

  if s:JumpBack(s:term_buf)
    return
  endif

  let s:prevwid = win_getid()

  if s:JumpTo(s:term_buf, a:cnt)
    return
  endif

  call s:Create(a:cnt)
endfunc

nnoremap <C-s> <cmd>call <SID>CtrlS(v:count)<CR>
