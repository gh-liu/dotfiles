" Enhanced <C-g>: prints file info + mtime, cwd scope, git branch, session, PID, and nearest top-level line.
if exists('g:loaded_ctrlg')
  finish
endif
let g:loaded_ctrlg = 1

function! s:CtrlG() abort
  let msg = []

  let path = expand('%:p')
  let oldmsg = trim(execute("norm! 2\<C-g>"))
  let ftime = empty(path) ? -1 : getftime(path)
  let mtime = ftime > 0 ? strftime('%Y-%m-%d %H:%M', ftime) : ''
  call add(msg, empty(mtime) ? oldmsg : printf('%s %s', oldmsg, mtime))

  let scope = matchstr(execute('verbose pwd'), '\[\zs\w\+\ze\]')
  let cwd = fnamemodify(getcwd(), ':~')
  call add(msg, empty(scope) ? printf('dir: %s', cwd) : printf('dir: %s [%s]', cwd, scope))

  if exists('*FugitiveHead')
    let head = FugitiveHead(7)
    if !empty(head)
      call add(msg, printf('branch: %s', head))
    endif
  endif

  call add(msg, printf('sess: %s', empty(v:this_session) ? '?' : fnamemodify(v:this_session, ':~')))
  call add(msg, printf('PID: %s', getpid()))

  let linenr = search('\v^[[:alpha:]$_]', 'bn', 1, 100)
  if linenr > 0
    call add(msg, printf('%d: %s', linenr, getline(linenr)))
  endif

  for line in msg
    echomsg line
  endfor
endfunction

nnoremap <c-g> <cmd>call <SID>CtrlG()<cr>
