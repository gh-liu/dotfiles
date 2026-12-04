" fudiff.vim - Difftool/log quickfix helpers for vim-fugitive
" 1. Copies Fugitive's list-level context.items[].diff into per-item user_data
"    so peers survive :Cfilter, exposing FugitiveQfDiffTarget() for Ud.
" 2. Maps Us in quickfix (Normal/Visual) and commit/blob buffers to prefill
"    :G difftool --name-status for the selected commit or commit range.
" 3. Shows commit, index, and worktree sides of a two-way Fugitive diff.

if exists('g:loaded_fudiff') || !exists('*FugitiveGitDir')
  finish
endif
let g:loaded_fudiff = 1

function! s:RepoId(dir) abort
  return empty(a:dir) ? '' : resolve(FugitiveCommonDir(a:dir))
endfunction

function! s:PeerGitDir(peer) abort
  if type(a:peer) != v:t_string || a:peer =~# '[\r\n]'
    return ''
  endif
  if a:peer =~# '^fugitive://'
    let [object, dir] = fugitive#Parse(a:peer)
    return object =~# '^\%(\x\{40}\|\x\{64}\|:[0-3]\):.' ? dir : ''
  endif
  return a:peer =~# '^\%(/\|\a:[/\\]\)' && !isdirectory(a:peer)
        \ ? FugitiveExtractGitDir(a:peer) : ''
endfunction

function! s:ContextPeer(entry) abort
  let diff = type(a:entry) == v:t_dict ? get(a:entry, 'diff', []) : []
  if type(diff) != v:t_list || len(diff) != 1 || type(diff[0]) != v:t_dict
    return ''
  endif
  let peer = get(diff[0], 'filename', '')
  return empty(s:PeerGitDir(peer)) ? '' : peer
endfunction

function! s:ClearStalePeer(item) abort
  let data = get(a:item, 'user_data', v:null)
  if type(data) != v:t_dict || !has_key(data, 'fugitive_peer')
    return 0
  endif
  let cleaned = copy(data)
  call remove(cleaned, 'fugitive_peer')
  let a:item.user_data = empty(cleaned) ? '' : cleaned
  return 1
endfunction

function! s:PersistDifftoolPeers() abort
  let qf = getqflist({'id': 0, 'idx': 0, 'context': 1, 'items': 1})
  let contexts = type(qf.context) == v:t_dict ? get(qf.context, 'items', v:null) : v:null
  if type(contexts) != v:t_list
    return
  endif
  let changed = 0
  if len(contexts) != len(qf.items)
    for item in qf.items
      let changed = s:ClearStalePeer(item) || changed
    endfor
  else
    for i in range(len(qf.items))
      let peer = s:ContextPeer(contexts[i])
      if empty(peer)
        let changed = s:ClearStalePeer(qf.items[i]) || changed
        continue
      endif
      let data = get(qf.items[i], 'user_data', v:null)
      if data is v:null || (type(data) == v:t_string && empty(data))
        let data = {}
      elseif type(data) != v:t_dict || get(data, 'fugitive_peer', '') is# peer
        continue
      endif
      let qf.items[i].user_data = extend(copy(data), {'fugitive_peer': peer})
      let changed = 1
    endfor
  endif
  if changed
    call setqflist([], 'r', {'id': qf.id, 'idx': qf.idx, 'items': qf.items})
  endif
endfunction

function! FugitiveQfDiffTarget() abort
  let qf = getqflist({'idx': 0, 'context': 1, 'items': 1})
  if qf.idx < 1 || qf.idx > len(qf.items)
    return ''
  endif
  let item = qf.items[qf.idx - 1]
  if !item.valid || item.bufnr != bufnr('')
    return ''
  endif
  if type(qf.context) == v:t_dict && has_key(qf.context, 'items')
    if type(qf.context.items) != v:t_list || len(qf.context.items) != len(qf.items)
      return ''
    endif
    let peer = s:ContextPeer(qf.context.items[qf.idx - 1])
  else
    let data = get(item, 'user_data', {})
    let peer = type(data) == v:t_dict ? get(data, 'fugitive_peer', '') : ''
  endif
  let peer_dir = s:PeerGitDir(peer)
  if empty(peer_dir)
    return ''
  endif
  let item_dir = getbufvar(item.bufnr, 'git_dir', '')
  if empty(item_dir)
    let item_dir = FugitiveExtractGitDir(bufname(item.bufnr))
  endif
  if empty(item_dir)
    return ''
  endif
  let is_stage_peer = peer =~# '^fugitive://.*//[0-3]/'
  let same_repo = is_stage_peer
        \ ? resolve(item_dir) ==# resolve(peer_dir)
        \ : s:RepoId(item_dir) ==# s:RepoId(peer_dir)
  if !same_repo
    return ''
  endif
  return fnameescape(peer)
endfunction

function! s:QfCommit(items, lnum) abort
  let name = bufname(get(get(a:items, a:lnum - 1, {}), 'bufnr', -1))
  if name !~# '^fugitive://'
    return ['', '']
  endif
  let [object, dir] = fugitive#Parse(name)
  let hash = matchstr(object, '^\%(\x\{40}\|\x\{64}\)\ze\%(:\|$\)')
  return empty(hash) || empty(dir) ? ['', ''] : [hash, dir]
endfunction

function! s:ReviewBase(commit, ...) abort
  let prefix = a:0 && !empty(a:1) ? [{'git_dir': a:1}] : []
  let object = fugitive#Execute(prefix + ['cat-file', 'commit', a:commit])
  if object.exit_status != 0
    return ''
  endif
  for line in object.stdout
    if line =~# '^parent '
      return line[7:]
    elseif empty(line)
      break
    endif
  endfor
  let tree = fugitive#Execute(prefix + ['hash-object', '-t', 'tree', '--stdin'])
  return tree.exit_status == 0 ? get(tree.stdout, 0, '') : ''
endfunction

function! s:CommitUsCmd() abort
  let cmd = ":\<C-U>G difftool --name-status "
  let [object, dir] = fugitive#Parse(@%)
  let commit = matchstr(object, '^\%(\x\{40}\|\x\{64}\)\ze\%(:\|$\)')
  if empty(commit) || empty(dir)
    return cmd
  endif
  let base = s:ReviewBase(commit, dir)
  return empty(base) ? s:RangeError('could not resolve the comparison base') : cmd . base . '..' . commit
endfunction

function! s:RangeError(message) abort
  echohl WarningMsg
  echomsg 'Us: ' . a:message
  echohl None
  return ''
endfunction

function! s:QfUsCmd(visual) abort
  let cmd = ":\<C-U>G difftool --name-status "
  let items = getwininfo(win_getid())[0].loclist ? getloclist(0) : getqflist()
  let [first, first_dir] = s:QfCommit(items, a:visual ? line('v') : line('.'))
  let [last, last_dir] = a:visual ? s:QfCommit(items, line('.')) : [first, first_dir]
  if empty(first) || empty(last)
    return a:visual ? s:RangeError('select commits at both ends of the range') : cmd
  endif
  let repo = s:RepoId(first_dir)
  if empty(repo) || repo !=# s:RepoId(last_dir)
    return s:RangeError('selected commits belong to different repositories')
  endif
  if repo !=# s:RepoId(FugitiveGitDir())
    return s:RangeError('selected commits do not belong to the active repository')
  endif
  let dir = first_dir
  if first !=# last
    let forward = fugitive#Execute([{'git_dir': dir}, 'merge-base', '--is-ancestor', first, last]).exit_status
    if forward == 1
      let reverse = fugitive#Execute([{'git_dir': dir}, 'merge-base', '--is-ancestor', last, first]).exit_status
      if reverse == 0
        let [first, last] = [last, first]
      elseif reverse == 1
        " Diverged histories: compare the selected endpoints in selection order.
        return cmd . first . '..' . last
      else
        return s:RangeError('could not determine commit ancestry')
      endif
    elseif forward != 0
      return s:RangeError('could not determine commit ancestry')
    endif
  endif
  let base = s:ReviewBase(first, dir)
  return empty(base) ? s:RangeError('could not resolve the comparison base') : cmd . base . '..' . last
endfunction

function! s:SetupQfBuffer() abort
  nnoremap <buffer><expr> Us <SID>QfUsCmd(0)
  nmap <buffer> US Us
  xnoremap <buffer><expr> Us <SID>QfUsCmd(1)
  xmap <buffer> US Us
endfunction

function! s:DiffFlag() abort
  if !&diff
    return ''
  endif

  let current = winnr()
  let bufs = tabpagebuflist()
  let labels = []
  let revision_dir = ''
  let worktree_dir = ''
  for i in range(len(bufs))
    if !getwinvar(i + 1, '&diff')
      continue
    endif
    let name = bufname(bufs[i])
    let rev = matchstr(name, '^fugitive://.*//\zs\%(\x\{40}\|\x\{64}\|0\)\ze/')
    let dir = getbufvar(bufs[i], 'git_dir', '')
    if !empty(rev)
      let label = rev ==# '0' ? 'INDEX' : rev[:6]
      let revision_dir = dir
    elseif !empty(name) && name !~# '://' && !empty(dir) && empty(getbufvar(bufs[i], '&buftype'))
      let label = 'WORKTREE'
      let worktree_dir = dir
    else
      return ''
    endif
    call add(labels, i + 1 == current ? '%#Title#' . label . '%*' : label)
  endfor
  " A plain file is a worktree side only when paired with a revision from its repo.
  if len(labels) != 2 || (!empty(worktree_dir) && (empty(revision_dir) || s:RepoId(worktree_dir) !=# s:RepoId(revision_dir)))
    return ''
  endif
  return '[' . join(labels, '->') . ']'
endfunction

augroup Fudiff
  autocmd!
  autocmd QuickFixCmdPost cfugitive-difftool,cfugitive-log call <SID>PersistDifftoolPeers()
  autocmd FileType qf call <SID>SetupQfBuffer()
  autocmd User FugitiveCommit,FugitiveBlob nnoremap <buffer><expr> Us <SID>CommitUsCmd()
  autocmd User Flags call Hoist('window', '%{%' . expand('<SID>') . 'DiffFlag()%}')
augroup END
