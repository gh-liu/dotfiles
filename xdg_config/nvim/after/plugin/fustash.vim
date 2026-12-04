" fustash.vim - Unified Quickfix stash workflow for vim-fugitive
"
" Commands:
"   :GStashList   Open repository stashes in the Quickfix list
"   :LGStashList  Open repository stashes in the current window's Location list
"
" Mappings in Fugitive status buffer:
"   czl           Open :GStashList
"   czm           Prefill :G stash push -m ""
"
" Mappings in a fustash Quickfix / Location list:
"   cza           git stash apply --index
"   czA           git stash apply
"   czo           git stash pop --index
"   czO           git stash pop
"   czd           git stash drop (echoes full SHA for `git stash store`)
"   czb           Prefill :G stash branch <name> <ref>
"   czp           Show full patch including untracked files
"   czr           Refresh stash list in place

if exists('g:loaded_fustash') || !exists('*FugitiveGitDir')
  finish
endif
let g:loaded_fustash = 1

let s:stash_format = '%H%x09%as%x09%gd%x09%P%x09%s'

function! s:Echo(msg, hl) abort
  if !empty(a:hl)
    execute 'echohl ' . a:hl
  endif
  echomsg '[fustash] ' . a:msg
  if !empty(a:hl)
    echohl None
  endif
endfunction

function! s:GitExecute(dir, args) abort
  return fugitive#Execute([{'git_dir': a:dir}] + a:args)
endfunction

function! s:FormatGitError(res, fallback) abort
  let lines = []
  for key in ['stderr', 'stdout']
    let src = get(a:res, key, [])
    if type(src) == v:t_list
      for line in src
        if !empty(line)
          call add(lines, line)
        endif
      endfor
    endif
  endfor
  return empty(lines) ? a:fallback : join(lines, "\n")
endfunction

function! s:ParseStashLines(lines, dir) abort
  let items = []
  for line in a:lines
    if empty(line)
      continue
    endif
    let parts = split(line, "\t", 1)
    if len(parts) < 5
      continue
    endif
    let sha = parts[0]
    let date = parts[1]
    let ref = parts[2]
    let parents = split(parts[3], ' \+')
    let subject = join(parts[4:], "\t")
    if sha !~# '^\%(\x\{40}\|\x\{64}\)$' || ref !~# '^stash@{\d\+}$'
      continue
    endif
    let has_untracked = len(parents) >= 3
    let ref_col = printf('%-10s', ref)
    let marker = has_untracked ? '[+u] ' : ''
    call add(items, {
          \ 'filename': printf('fugitive://%s//%s', a:dir, sha),
          \ 'module': sha,
          \ 'text': printf('%s %s %s%s', date, ref_col, marker, subject),
          \ 'valid': 1,
          \ 'user_data': {
          \   'fustash': {
          \     'dir': a:dir,
          \     'sha': sha,
          \     'ref': ref,
          \     'subject': subject,
          \     'has_untracked': has_untracked,
          \   },
          \ },
          \ })
  endfor
  return items
endfunction

function! s:FetchStashes(dir) abort
  let res = s:GitExecute(a:dir, ['stash', 'list', '--format=' . s:stash_format])
  if res.exit_status != 0
    return [v:null, s:FormatGitError(res, 'stash list failed')]
  endif
  return [s:ParseStashLines(get(res, 'stdout', []), a:dir), '']
endfunction

function! s:ResolveGitDir() abort
  let dir = FugitiveGitDir()
  if !empty(dir)
    return dir
  endif
  if exists('*FugitiveExtractGitDir')
    let dir = FugitiveExtractGitDir(getcwd())
    if !empty(dir)
      return dir
    endif
  endif
  return ''
endfunction

function! s:GetListInfo(...) abort
  let winid = a:0 ? a:1 : win_getid()
  let wininfo = get(getwininfo(winid), 0, {})
  if empty(wininfo) || !get(wininfo, 'quickfix', 0)
    return {}
  endif
  let loclist = get(wininfo, 'loclist', 0)
  let what = {'id': 0, 'idx': 0, 'title': 0, 'context': 1, 'items': 1}
  let list = loclist ? getloclist(winid, what) : getqflist(what)
  return {
        \ 'loclist': loclist,
        \ 'winid': winid,
        \ 'id': get(list, 'id', 0),
        \ 'idx': get(list, 'idx', 0),
        \ 'title': get(list, 'title', ''),
        \ 'context': get(list, 'context', v:null),
        \ 'items': get(list, 'items', []),
        \ }
endfunction

function! s:ItemMeta(info) abort
  let lnum = line('.', a:info.winid)
  if lnum < 1 || lnum > len(a:info.items)
    return {}
  endif
  let item = a:info.items[lnum - 1]
  let data = type(item) == v:t_dict ? get(item, 'user_data', v:null) : v:null
  if type(data) != v:t_dict
    return {}
  endif
  let meta = get(data, 'fustash', v:null)
  if type(meta) != v:t_dict
        \ || type(get(meta, 'dir', v:null)) != v:t_string
        \ || type(get(meta, 'sha', v:null)) != v:t_string
        \ || type(get(meta, 'ref', v:null)) != v:t_string
    return {}
  endif
  return meta
endfunction

function! s:ListDir(info) abort
  let meta = s:ItemMeta(a:info)
  if !empty(meta)
    return meta.dir
  endif
  if type(a:info.context) == v:t_dict
    let ctx = get(a:info.context, 'fustash', v:null)
    if type(ctx) == v:t_dict && type(get(ctx, 'dir', v:null)) == v:t_string
      return ctx.dir
    endif
  endif
  return ''
endfunction

function! s:SetList(loclist, winid, action, opts) abort
  if a:loclist
    call setloclist(a:winid, [], a:action, a:opts)
  else
    call setqflist([], a:action, a:opts)
  endif
endfunction

function! s:OpenStashList(loclist) abort
  let dir = s:ResolveGitDir()
  if empty(dir)
    call s:Echo('not a git repository', 'ErrorMsg')
    return
  endif
  let [items, err] = s:FetchStashes(dir)
  if items is v:null
    call s:Echo(err, 'ErrorMsg')
    return
  endif
  if empty(items)
    call s:Echo('no stashes', '')
    return
  endif

  let winid = win_getid()
  let title = a:loclist ? ':LGStashList' : ':GStashList'
  call s:SetList(a:loclist, winid, ' ', {
        \ 'title': title,
        \ 'context': {'fustash': {'dir': dir}},
        \ 'items': items,
        \ })
  execute a:loclist ? 'lopen' : 'copen'
endfunction

function! s:RefreshList(info, dir, ...) abort
  let quiet_empty = a:0 ? a:1 : 0
  let [items, err] = s:FetchStashes(a:dir)
  if items is v:null
    call s:Echo(err, 'ErrorMsg')
    return 0
  endif

  let valid_win = win_id2win(a:info.winid) > 0
  let prev_lnum = valid_win ? line('.', a:info.winid) : 1
  let next_idx = empty(items) ? 0 : min([prev_lnum, len(items)])
  let title = a:info.loclist ? ':LGStashList' : ':GStashList'
  let opts = {
        \ 'id': a:info.id,
        \ 'title': title,
        \ 'context': {'fustash': {'dir': a:dir}},
        \ 'items': items,
        \ }
  if next_idx > 0
    let opts.idx = next_idx
  endif
  call s:SetList(a:info.loclist, a:info.winid, 'r', opts)

  if empty(items)
    if valid_win
      call win_execute(a:info.winid, a:info.loclist ? 'lclose' : 'cclose')
    endif
    if !quiet_empty
      call s:Echo('no stashes', '')
    endif
    return 1
  endif

  if valid_win
    call win_execute(a:info.winid, 'call cursor(' . next_idx . ', 1)')
  endif
  return 0
endfunction

function! s:GitCmdPrefix(dir) abort
  let active = FugitiveGitDir()
  if !empty(active) && resolve(active) ==# resolve(a:dir)
    return 'G '
  endif
  if exists('*FugitiveWorkTree')
    let wt = FugitiveWorkTree(a:dir)
    if !empty(wt)
      return 'G -C ' . fnameescape(wt) . ' '
    endif
  endif
  return 'G '
endfunction

function! s:SyncWorktree() abort
  silent! checktime
  if exists('*fugitive#ReloadStatus')
    silent! call fugitive#ReloadStatus()
  endif
endfunction

function! s:VerifyStashUnchanged(info, meta) abort
  let check = s:GitExecute(a:meta.dir, ['rev-parse', '-q', '--verify', a:meta.ref . '^{commit}'])
  let actual = check.exit_status == 0 ? get(check.stdout, 0, '') : ''
  if actual ==# a:meta.sha
    return 1
  endif
  call s:RefreshList(a:info, a:meta.dir, 1)
  let actual_label = empty(actual) ? 'missing' : actual[:6]
  call s:Echo(printf('%s changed externally (expected %s, got %s); refreshed list',
        \ a:meta.ref, a:meta.sha[:6], actual_label), 'WarningMsg')
  return 0
endfunction

function! s:OpStash(action, with_index) abort
  let info = s:GetListInfo()
  if empty(info)
    return
  endif
  let meta = s:ItemMeta(info)
  if empty(meta)
    return
  endif
  if !s:VerifyStashUnchanged(info, meta)
    return
  endif

  let args = ['stash', a:action]
  if a:with_index
    call add(args, '--index')
  endif
  call add(args, meta.ref)

  let res = s:GitExecute(meta.dir, args)
  call s:SyncWorktree()

  if res.exit_status != 0
    let label = a:with_index ? a:action . ' --index' : a:action
    call s:Echo(s:FormatGitError(res, 'stash ' . label . ' failed'), 'ErrorMsg')
    return
  endif

  call s:RefreshList(info, meta.dir, 1)

  let short = meta.sha[:6]
  if a:action ==# 'drop'
    call s:Echo(printf('Dropped %s (%s): %s — restore: git stash store %s',
          \ meta.ref, short, meta.subject, meta.sha), '')
  elseif a:action ==# 'pop'
    call s:Echo(printf('Popped %s (%s)', meta.ref, short), '')
  else
    call s:Echo(printf('Applied %s (%s)', meta.ref, short), '')
  endif
endfunction

function! s:PrefillBranch() abort
  let info = s:GetListInfo()
  if empty(info)
    return
  endif
  let meta = s:ItemMeta(info)
  if empty(meta)
    return
  endif
  if !s:VerifyStashUnchanged(info, meta)
    return
  endif

  let lefts = repeat("\<Left>", len(meta.ref) + 1)
  call feedkeys(':' . s:GitCmdPrefix(meta.dir) . 'stash branch  ' . meta.ref . lefts, 'n')
endfunction

function! s:ShowPatch() abort
  let info = s:GetListInfo()
  if empty(info)
    return
  endif
  let meta = s:ItemMeta(info)
  if empty(meta)
    return
  endif
  if !s:VerifyStashUnchanged(info, meta)
    return
  endif

  let args = ['--paginate', 'stash', 'show', '-p']
  if meta.has_untracked
    call add(args, '--include-untracked')
  endif
  call add(args, meta.ref)
  execute s:GitCmdPrefix(meta.dir) . join(args, ' ')
endfunction

function! s:RefreshCurrent() abort
  let info = s:GetListInfo()
  if empty(info)
    return
  endif
  let dir = s:ListDir(info)
  if empty(dir)
    return
  endif
  call s:RefreshList(info, dir, 0)
endfunction

function! s:SetupFugitiveBuffer() abort
  nnoremap <silent><buffer> czl <Cmd>GStashList<CR>
  nnoremap <nowait><buffer> czm :<C-U>G stash push -m ""<Left>
endfunction

function! s:SetupQfBuffer() abort
  nnoremap <silent><buffer> cza <Cmd>call <SID>OpStash('apply', 1)<CR>
  nnoremap <silent><buffer> czA <Cmd>call <SID>OpStash('apply', 0)<CR>
  nnoremap <silent><buffer> czo <Cmd>call <SID>OpStash('pop', 1)<CR>
  nnoremap <silent><buffer> czO <Cmd>call <SID>OpStash('pop', 0)<CR>
  nnoremap <silent><buffer> czd <Cmd>call <SID>OpStash('drop', 0)<CR>
  nnoremap <silent><buffer> czb <Cmd>call <SID>PrefillBranch()<CR>
  nnoremap <silent><buffer> czp <Cmd>call <SID>ShowPatch()<CR>
  nnoremap <silent><buffer> czr <Cmd>call <SID>RefreshCurrent()<CR>
endfunction

augroup Fustash
  autocmd!
  autocmd FileType fugitive call <SID>SetupFugitiveBuffer()
  autocmd FileType qf call <SID>SetupQfBuffer()
augroup END

command! -nargs=0 GStashList call <SID>OpenStashList(0)
command! -nargs=0 LGStashList call <SID>OpenStashList(1)
