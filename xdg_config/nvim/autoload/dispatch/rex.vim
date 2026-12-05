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

function! s:block_id(output) abort
  " Rex can return formatted JSON alongside a diagnostic on stderr.
  let first = stridx(a:output, '{')
  let last = strridx(a:output, '}')
  let document = first >= 0 && last > first ? strpart(a:output, first, last - first + 1) : ''
  for candidate in [a:output, document] + reverse(split(a:output, "\n"))
    try
      let parsed = json_decode(candidate)
    catch
      continue
    endtry
    let ids = type(parsed) == v:t_dict ? get(parsed, 'block_ids', []) : []
    if type(ids) == v:t_list && !empty(ids) && type(ids[0]) == v:t_string && !empty(ids[0])
      return ids[0]
    endif
  endfor
  return ''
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
  let a:request.rex_block = s:block_id(output)
  if empty(a:request.rex_block)
    echohl WarningMsg
    echomsg 'Rex dispatch started without a readable block ID'
    echohl None
  endif
  if a:request.action ==# 'start'
    call filter(s:waiting, '!filereadable(v:key . ".complete")')
    if !empty(a:request.rex_block)
      let s:waiting[a:request.file] = a:request
    endif
  elseif !dispatch#has_callback()
    call timer_start(1000, function('s:poll', [a:request, reltime()]), {'repeat': -1})
  endif
  return 1
endfunction

function! s:poll(request, started, timer) abort
  if get(a:request, 'aborted', 0) || dispatch#completed(a:request.id)
    call timer_stop(a:timer)
    return
  endif
  if !filereadable(a:request.file . '.complete')
    if !empty(a:request.rex_block)
      let blocks = systemlist('rex --autostart=false --timeout=500ms block ls --all --quiet --short=false')
      if v:shell_error || index(blocks, a:request.rex_block) >= 0
        return
      endif
    else
      let pid = dispatch#pid(a:request)
      if pid > 0
        call system('kill -0 ' . pid . ' 2>/dev/null')
        if !v:shell_error
          return
        endif
      elseif reltimefloat(reltime(a:started)) < 10
        return
      endif
    endif
  endif
  call timer_stop(a:timer)
  call dispatch#complete(a:request)
endfunction

function! dispatch#rex#activate(pid) abort
  if a:pid <= 0
    return 0
  endif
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
