" fudiff.vim - Difftool/log quickfix helpers for vim-fugitive
" 1. Copies Fugitive's list-level context.items[].diff into per-item user_data
"    so peers survive :Cfilter, exposing FugitiveQfDiffTarget() for Ud.
" 2. Exposes <Plug>(fudiff-qf-difftool) and <Plug>(fudiff-commit-difftool) to prefill
"    :G difftool --name-status for the selected commit or commit range.
" 3. Shows commit, stage (index/conflict), and worktree sides of a Fugitive diff.

if exists('g:loaded_fudiff') || !exists('*FugitiveGitDir')
  finish
endif
let g:loaded_fudiff = 1
let s:sid = expand('<SID>')

function! s:RepoId(dir) abort
  return empty(a:dir) ? '' : resolve(FugitiveCommonDir(a:dir))
endfunction

function! s:ParsePeer(peer) abort
  if type(a:peer) != v:t_string || a:peer =~# '[\r\n]'
    return ['', '']
  endif
  if a:peer =~# '^fugitive://'
    let [object, dir] = fugitive#Parse(a:peer)
    if empty(dir)
      return ['', '']
    endif
    if object =~# '^\%(\x\{40}\|\x\{64}\):.'
      return ['commit', dir]
    elseif object =~# '^:0:.'
      return ['stage', dir]
    endif
    return ['', '']
  endif
  if a:peer =~# '^\%(/\|\a:[/\\]\)' && !isdirectory(a:peer)
    let dir = FugitiveExtractGitDir(a:peer)
    return empty(dir) ? ['', ''] : ['worktree', dir]
  endif
  return ['', '']
endfunction

function! s:ContextPeer(entry) abort
  let diff = type(a:entry) == v:t_dict ? get(a:entry, 'diff', []) : []
  if type(diff) != v:t_list || len(diff) != 1 || type(diff[0]) != v:t_dict
    return ''
  endif
  if get(diff[0], 'text', '') ==# 'U'
    return ''
  endif
  let peer = get(diff[0], 'filename', '')
  return empty(s:ParsePeer(peer)[1]) ? '' : peer
endfunction

function! s:ClearStalePeer(item) abort
  let data = get(a:item, 'user_data', v:null)
  if type(data) != v:t_dict || !has_key(data, 'fugitive_peer')
    return 0
  endif
  let cleaned = copy(data)
  call remove(cleaned, 'fugitive_peer')
  if empty(cleaned)
    call remove(a:item, 'user_data')
  else
    let a:item.user_data = cleaned
  endif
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
  let [peer_kind, peer_dir] = s:ParsePeer(peer)
  if empty(peer_dir)
    return ''
  endif
  let item_name = bufname(item.bufnr)
  let item_dir = getbufvar(item.bufnr, 'git_dir', '')
  if empty(item_dir)
    let item_dir = FugitiveExtractGitDir(item_name)
  endif
  if empty(item_dir)
    return ''
  endif
  let item_is_commit = item_name =~# '^fugitive://'
        \ && fugitive#Parse(item_name)[0] =~# '^\%(\x\{40}\|\x\{64}\):.'
  let same_repo = peer_kind ==# 'stage' || (peer_kind ==# 'worktree' && !item_is_commit)
        \ ? resolve(item_dir) ==# resolve(peer_dir)
        \ : s:RepoId(item_dir) ==# s:RepoId(peer_dir)
  if !same_repo
    return ''
  endif
  if peer_kind ==# 'stage'
    let [peer_object, _] = fugitive#Parse(peer)
    if fugitive#Execute([{'git_dir': peer_dir}, 'rev-parse', '-q', '--verify', peer_object]).exit_status != 0
      return ''
    endif
  endif
  return fnameescape(peer)
endfunction

function! s:QfCommit(items, lnum) abort
  let bufnr = get(get(a:items, a:lnum - 1, {}), 'bufnr', 0)
  if bufnr <= 0
    return ['', '']
  endif
  let name = bufname(bufnr)
  if name !~# '^fugitive://'
    return ['', '']
  endif
  let [object, dir] = fugitive#Parse(name)
  let hash = matchstr(object, '^\%(\x\{40}\|\x\{64}\)\ze\%(:\|$\)')
  return empty(hash) || empty(dir) ? ['', ''] : [hash, dir]
endfunction

function! s:ReviewBase(commit, dir) abort
  let prefix = [{'git_dir': a:dir}]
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

function! s:CommitDifftoolCmd() abort
  let cmd = ":\<C-U>G difftool --name-status "
  let [object, dir] = fugitive#Parse(@%)
  let commit = matchstr(object, '^\%(\x\{40}\|\x\{64}\)\ze\%(:\|$\)')
  if empty(commit) || empty(dir)
    return cmd
  endif
  let base = s:ReviewBase(commit, dir)
  return empty(base) ? s:RangeError('could not resolve the comparison base', 0) : cmd . base . '..' . commit
endfunction

function! s:EchoRangeError(message) abort
  echohl WarningMsg
  echomsg 'fudiff: ' . a:message
  echohl None
endfunction

function! s:RangeError(message, visual) abort
  return (a:visual ? "\<Esc>" : '')
        \ . "\<Cmd>call " . s:sid . 'EchoRangeError(' . string(a:message) . ")\<CR>"
endfunction

function! s:QfDifftoolCmd(visual) abort
  let cmd = ":\<C-U>G difftool --name-status "
  let items = getwininfo(win_getid())[0].loclist ? getloclist(0) : getqflist()
  let [first, first_dir] = s:QfCommit(items, a:visual ? line('v') : line('.'))
  let [last, last_dir] = a:visual ? s:QfCommit(items, line('.')) : [first, first_dir]
  if empty(first) || empty(last)
    return a:visual ? s:RangeError('select commits at both ends of the range', 1) : cmd
  endif
  let repo = s:RepoId(first_dir)
  if empty(repo) || repo !=# s:RepoId(last_dir)
    return s:RangeError('selected commits belong to different repositories', a:visual)
  endif
  if repo !=# s:RepoId(FugitiveGitDir())
    return s:RangeError('selected commits do not belong to the active repository', a:visual)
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
        return s:RangeError('could not determine commit ancestry', a:visual)
      endif
    elseif forward != 0
      return s:RangeError('could not determine commit ancestry', a:visual)
    endif
  endif
  let base = s:ReviewBase(first, dir)
  return empty(base) ? s:RangeError('could not resolve the comparison base', a:visual) : cmd . base . '..' . last
endfunction

let s:stage_labels = {
      \ ':0': 'INDEX',
      \ ':1': 'BASE',
      \ ':2': 'TARGET',
      \ ':3': 'MERGE',
      \ }

let s:ref_cache = {}
let s:ref_cache_ttl = 5.0

function! s:ClearRefCache() abort
  let s:ref_cache = {}
endfunction

function! s:OnDiffOption() abort
  if v:option_new
    let s:ref_cache = {}
  endif
endfunction

function! s:RepoRefs(dir) abort
  let key = resolve(a:dir)
  let cached = get(s:ref_cache, key, v:null)
  if type(cached) == v:t_dict && reltimefloat(reltime(cached.time)) < s:ref_cache_ttl
    return cached.refs
  endif

  let best = {}
  let has_head_branch = 0
  let res = fugitive#Execute([
        \ {'git_dir': a:dir},
        \ 'for-each-ref',
        \ '--format=%(HEAD)%09%(objectname)%09%(*objectname)%09%(symref)%09%(refname)',
        \ 'refs/heads', 'refs/tags', 'refs/remotes', 'refs/stash',
        \ ])
  if res.exit_status == 0
    for line in res.stdout
      let parts = split(line, "\t", 1)
      if len(parts) < 5
        continue
      endif
      let [head, obj, peeled, symref, refname] = parts[:4]
      if !empty(symref)
        continue
      endif
      let sha = empty(peeled) ? obj : peeled
      if sha !~# '^\%(\x\{40}\|\x\{64}\)$'
        continue
      endif
      if refname =~# '^refs/heads/'
        let prio = head ==# '*' ? 1 : 2
        let has_head_branch = has_head_branch || prio == 1
        let name = refname[11:]
      elseif refname =~# '^refs/tags/'
        let prio = 3
        let name = refname[10:]
      elseif refname =~# '^refs/remotes/'
        let prio = 4
        let name = refname[13:]
      elseif refname ==# 'refs/stash'
        let prio = 6
        let name = 'stash'
      else
        continue
      endif
      if !has_key(best, sha) || prio < best[sha][0]
        let best[sha] = [prio, name]
      endif
    endfor
  endif

  if !has_head_branch
    let head_res = fugitive#Execute([{'git_dir': a:dir}, 'rev-parse', '-q', '--verify', 'HEAD^{commit}'])
    if head_res.exit_status == 0
      let head_sha = get(head_res.stdout, 0, '')
      if head_sha =~# '^\%(\x\{40}\|\x\{64}\)$' && (!has_key(best, head_sha) || 5 < best[head_sha][0])
        let best[head_sha] = [5, 'HEAD']
      endif
    endif
  endif

  let refs = map(best, {_, v -> v[1]})
  let s:ref_cache[key] = {'time': reltime(), 'refs': refs}
  return refs
endfunction

function! s:CommitLabel(rev, dir) abort
  let short = a:rev[:6]
  let ref = get(s:RepoRefs(a:dir), a:rev, '')
  return empty(ref) ? short : substitute(ref, '%', '%%', 'g') . '(' . short . ')'
endfunction

function! s:DiffFlag() abort
  if !&diff
    return ''
  endif

  let current = winnr()
  let bufs = tabpagebuflist()
  let labels = []
  let repo_id = ''
  let has_fugitive = 0
  let has_stage = 0
  let local_dirs = []
  for i in range(len(bufs))
    if !getwinvar(i + 1, '&diff')
      continue
    endif
    let name = bufname(bufs[i])
    let dir = getbufvar(bufs[i], 'git_dir', '')
    if name =~# '^fugitive://'
      let [object, parsed_dir] = fugitive#Parse(name)
      let rev = matchstr(object, '^\%(\x\{40}\|\x\{64}\|:[0-3]\)\ze:.')
      if empty(rev)
        return ''
      endif
      let side_dir = empty(dir) ? parsed_dir : dir
      let side_repo = s:RepoId(side_dir)
      if empty(side_repo)
        return ''
      endif
      let has_fugitive = 1
      if has_key(s:stage_labels, rev)
        let label = s:stage_labels[rev]
        let has_stage = 1
        call add(local_dirs, resolve(side_dir))
      else
        let label = s:CommitLabel(rev, side_dir)
      endif
    elseif !empty(name) && name !~# '://' && !empty(dir) && empty(getbufvar(bufs[i], '&buftype'))
      let side_repo = s:RepoId(dir)
      if empty(side_repo)
        return ''
      endif
      let label = 'WORKTREE'
      call add(local_dirs, resolve(dir))
    else
      return ''
    endif
    if empty(repo_id)
      let repo_id = side_repo
    elseif repo_id !=# side_repo
      return ''
    endif
    call add(labels, i + 1 == current ? '%#Title#' . label . '%*' : label)
  endfor
  " Require at least two diff panes with a Fugitive revision/stage from the same repo,
  " and when any stage is present, require all stage/worktree panes to share one worktree git_dir.
  if len(labels) < 2 || !has_fugitive
    return ''
  endif
  if has_stage && len(local_dirs) > 1
    let expected_dir = local_dirs[0]
    for side_dir in local_dirs[1:]
      if side_dir !=# expected_dir
        return ''
      endif
    endfor
  endif
  let sep = len(labels) == 2 ? '->' : '|'
  return '[' . join(labels, sep) . ']'
endfunction

nnoremap <expr> <Plug>(fudiff-qf-difftool) <SID>QfDifftoolCmd(0)
xnoremap <expr> <Plug>(fudiff-qf-difftool) <SID>QfDifftoolCmd(1)
nnoremap <expr> <Plug>(fudiff-commit-difftool) <SID>CommitDifftoolCmd()

augroup Fudiff
  autocmd!
  autocmd QuickFixCmdPost cfugitive-difftool,cfugitive-log call <SID>ClearRefCache()
  autocmd QuickFixCmdPost cfugitive-difftool,cfugitive-log call <SID>PersistDifftoolPeers()
  autocmd User FugitiveChanged call <SID>ClearRefCache()
  autocmd FocusGained,ShellCmdPost * call <SID>ClearRefCache()
  autocmd OptionSet diff call <SID>OnDiffOption()
  autocmd User Flags call Hoist('window', '%{%' . s:sid . 'DiffFlag()%}')
augroup END
