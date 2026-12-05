function! s:CtrlG() abort
  let msg = []

  let path = expand("%:p")
  let oldmsg = trim(execute("norm! 2\<C-g>"))
  let ftime = empty(path) ? -1 : getftime(path)
  let mtime = ftime > 0 ? strftime("%Y-%m-%d %H:%M", ftime) : ""
  call insert(msg, empty(mtime) ? oldmsg : printf("%s %s", oldmsg, mtime))

  let m = matchlist(execute("verbose pwd"), '\[\(\w\+\)\]\_s*\([^\r\n]*\n\?\s*[^\r\n]*\)')
  if !empty(m)
    call insert(msg, printf("dir: %s [%s]", fnamemodify(trim(m[2]), ":~"), m[1]))
  else
    call insert(msg, printf("dir: %s", fnamemodify(getcwd(), ":~")))
  endif

  if exists("*FugitiveHead")
    call insert(msg, printf("branch: %s", FugitiveHead(7)))
  endif

  let session = "?"
  if !empty(v:this_session)
    let session = fnamemodify(v:this_session, ":~")
  endif
  call insert(msg, printf("sess: %s", session))

  call insert(msg, printf("PID: %s", getpid()))

  let linenr = search("\\v^[[:alpha:]$_]", "bn", 1, 100)
  if linenr > 0
    call insert(msg, printf("%d: %s", linenr, getline(linenr)))
  endif

  call foreach(reverse(msg), "echomsg v:val")
endfunction

nnoremap <c-g> <cmd> call <SID>CtrlG() <cr>
