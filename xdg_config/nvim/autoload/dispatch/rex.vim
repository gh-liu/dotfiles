" dispatch.vim Rex strategy

if exists('g:autoloaded_dispatch_rex')
  finish
endif
let g:autoloaded_dispatch_rex = 1

let s:waiting = {}

function! s:shquote(value) abort
  return "'" . join(split(a:value, "'", 1), "'\"'\"'") . "'"
endfunction

function! s:write_launcher(directory, script) abort
  let launcher = a:directory . '/launch.sh'
  " The launcher removes its private copy before starting the dispatch shell.
  let lines = ['set -e', '/bin/rm -f -- "$0"', '/bin/rmdir -- "${0%/*}"']
  for [name, value] in items(environ())
    if name =~# '^[A-Za-z_][A-Za-z0-9_]*$' && name !~# '^REX_'
      call extend(lines, split('export ' . name . '=' . s:shquote(value), "\n", 1))
    endif
  endfor
  call extend(lines, split('exec ' . s:shquote(&shell) . ' ' . &shellcmdflag . ' ' . s:shquote(a:script), "\n", 1))
  if writefile(lines, launcher) != 0
    throw 'Rex dispatch: could not write launcher'
  endif
  return launcher
endfunction

function! dispatch#rex#handle(request) abort
  if empty($REX_BLOCK) || !executable('rex')
    return 0
  endif
  if a:request.action ==# 'make'
    let script = dispatch#prepare_make(a:request)
  elseif a:request.action ==# 'start'
    let script = dispatch#prepare_start(a:request)
  else
    return 0
  endif

  " Pass a pathname to Rex so editor environment values stay out of argv.
  let directory = tempname()
  if !mkdir(directory, '', 0700)
    return 0
  endif
  let failed = 1
  try
    let launcher = s:write_launcher(directory, script)
    let output = system('rex --autostart=false run --json --split=below'
          \ . ' --block ' . shellescape($REX_BLOCK)
          \ . ' --cwd ' . shellescape(a:request.directory)
          \ . ' --label ' . shellescape(a:request.title)
          \ . (a:request.action ==# 'make' || a:request.background ? ' --focus=false' : '')
          \ . ' --shell=none -- /bin/sh ' . shellescape(launcher))
    let failed = v:shell_error
  finally
    if failed
      call delete(directory, 'rf')
    endif
  endtry
  if failed
    echohl WarningMsg
    echomsg 'Rex dispatch failed: ' . trim(output)
    echohl None
    return 0
  endif
  let a:request.rex_block = json_decode(output).block_ids[0]
  if a:request.action ==# 'start'
    call filter(s:waiting, '!filereadable(v:key . ".complete")')
    let s:waiting[a:request.file] = a:request
  elseif !dispatch#has_callback()
    call timer_start(1000, function('s:poll', [a:request]), {'repeat': -1})
  endif
  return 1
endfunction

function! s:poll(request, timer) abort
  if get(a:request, 'aborted', 0) || dispatch#completed(a:request.id)
    call timer_stop(a:timer)
    return
  endif
  if !filereadable(a:request.file . '.complete')
    let blocks = systemlist('rex --autostart=false --timeout=500ms block ls --all --quiet --short=false')
    if v:shell_error || index(blocks, a:request.rex_block) >= 0
      return
    endif
  endif
  call timer_stop(a:timer)
  call dispatch#complete(a:request)
endfunction

function! dispatch#rex#activate(pid) abort
  for [file, request] in items(copy(s:waiting))
    if filereadable(file . '.complete')
      call remove(s:waiting, file)
    elseif dispatch#pid(request) == a:pid
      call system('rex --autostart=false focus ' . shellescape(request.rex_block))
      return !v:shell_error
    endif
  endfor
  return 0
endfunction
