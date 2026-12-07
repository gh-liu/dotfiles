" fudiff.vim - Difftool/log quickfix helpers for vim-fugitive
" 1. Persists Fugitive's difftool peers into per-item user_data so they survive :Cfilter.
" 2. Exposes <Plug>(fudiff-qf-difftool) & <Plug>(fudiff-commit-difftool) to prefill :G difftool.
" 3. Shows commit/stage/worktree sides in flagship statusline and highlights the older diff pane.

if exists('g:loaded_fudiff') || !exists('*FugitiveGitDir')
  finish
endif
let g:loaded_fudiff = 1
let s:sid = expand('<SID>')
let s:sha_pat = '^\%(\x\{40}\|\x\{64}\)'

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
    elseif object =~# s:sha_pat . ':.'
      return ['commit', dir]
    elseif object =~# '^:0:.'
      return ['stage', dir]
    endif
  elseif a:peer =~# '^\%(/\|\a:[/\\]\)' && !isdirectory(a:peer)
    let dir = FugitiveExtractGitDir(a:peer)
    return empty(dir) ? ['', ''] : ['worktree', dir]
  endif
  return ['', '']
endfunction

function! s:ContextPeer(entry) abort
  let diff = type(a:entry) == v:t_dict ? get(a:entry, 'diff', []) : []
  if type(diff) != v:t_list || len(diff) != 1 || type(diff[0]) != v:t_dict || get(diff[0], 'text', '') ==# 'U'
    return ''
  endif
  let peer = get(diff[0], 'filename', '')
  return empty(s:ParsePeer(peer)[1]) ? '' : peer
endfunction

function! s:IsDifftoolTitle(title) abort
  return type(a:title) == v:t_string && a:title =~# '^:Git\s\+.*\<\%(difftool\|mergetool\)\>'
endfunction

function! s:ClearStaleMeta(item) abort
  let data = get(a:item, 'user_data', v:null)
  if type(data) != v:t_dict || (!has_key(data, 'fugitive_peer') && !has_key(data, 'fugitive_difftool'))
    return 0
  endif
  let cleaned = copy(data)
  silent! call remove(cleaned, 'fugitive_peer')
  silent! call remove(cleaned, 'fugitive_difftool')
  if empty(cleaned)
    call remove(a:item, 'user_data')
  else
    let a:item.user_data = cleaned
  endif
  return 1
endfunction

function! s:PersistDifftoolPeers() abort
  let qf = getqflist({'id': 0, 'idx': 0, 'title': 1, 'context': 1, 'items': 1})
  let contexts = type(qf.context) == v:t_dict ? get(qf.context, 'items', v:null) : v:null
  if type(contexts) != v:t_list
    return
  endif
  let is_difftool = s:IsDifftoolTitle(get(qf, 'title', ''))
  let changed = 0
  if len(contexts) != len(qf.items)
    for item in qf.items
      let changed = s:ClearStaleMeta(item) || changed
    endfor
  else
    for i in range(len(qf.items))
      let peer = s:ContextPeer(contexts[i])
      if empty(peer) && !is_difftool
        let changed = s:ClearStaleMeta(qf.items[i]) || changed
        continue
      endif
      let raw = get(qf.items[i], 'user_data', v:null)
      if raw is v:null || (type(raw) == v:t_string && empty(raw))
        let next = {}
      elseif type(raw) != v:t_dict
        continue
      else
        let next = copy(raw)
      endif
      if !empty(peer)
        let next.fugitive_peer = peer
      else
        silent! call remove(next, 'fugitive_peer')
      endif
      if is_difftool
        let next.fugitive_difftool = 1
      else
        silent! call remove(next, 'fugitive_difftool')
      endif
      if type(raw) != v:t_dict || next !=# raw
        let qf.items[i].user_data = next
        let changed = 1
      endif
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
  let item_is_commit = item_name =~# '^fugitive://' && fugitive#Parse(item_name)[0] =~# s:sha_pat . ':.'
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
  let item = get(a:items, a:lnum - 1, {})
  let data = get(item, 'user_data', v:null)
  if type(data) == v:t_dict && get(data, 'fugitive_difftool', 0)
    return ['', '']
  endif
  let bufnr = get(item, 'bufnr', 0)
  let name = bufnr > 0 ? bufname(bufnr) : ''
  if name !~# '^fugitive://'
    return ['', '']
  endif
  let [object, dir] = fugitive#Parse(name)
  let hash = matchstr(object, s:sha_pat . '\ze\%(:\|$\)')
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

function! s:EchoRangeError(message) abort
  echohl WarningMsg | echomsg 'fudiff: ' . a:message | echohl None
endfunction

function! s:RangeError(message, visual) abort
  return (a:visual ? "\<Esc>" : '') . "\<Cmd>call " . s:sid . 'EchoRangeError(' . string(a:message) . ")\<CR>"
endfunction

function! s:CommitDifftoolCmd() abort
  let cmd = ":\<C-U>G difftool --name-status "
  let [object, dir] = fugitive#Parse(@%)
  let commit = matchstr(object, s:sha_pat . '\ze\%(:\|$\)')
  if empty(commit) || empty(dir)
    return cmd
  endif
  let base = s:ReviewBase(commit, dir)
  return empty(base) ? s:RangeError('could not resolve the comparison base', 0) : cmd . base . '..' . commit
endfunction

function! s:QfDifftoolCmd(visual) abort
  let cmd = ":\<C-U>G difftool --name-status "
  let is_loc = getwininfo(win_getid())[0].loclist
  let list = is_loc ? getloclist(0, {'title': 1, 'items': 1}) : getqflist({'title': 1, 'items': 1})
  if s:IsDifftoolTitle(get(list, 'title', ''))
    return a:visual ? s:RangeError('select commits at both ends of the range', 1) : cmd
  endif
  let items = get(list, 'items', [])
  let [first, first_dir] = s:QfCommit(items, a:visual ? line('v') : line('.'))
  let [last, last_dir] = a:visual ? s:QfCommit(items, line('.')) : [first, first_dir]
  if empty(first) || empty(last)
    return a:visual ? s:RangeError('select commits at both ends of the range', 1) : cmd
  endif
  let repo = s:RepoId(first_dir)
  if empty(repo) || repo !=# s:RepoId(last_dir)
    return s:RangeError('selected commits belong to different repositories', a:visual)
  elseif repo !=# s:RepoId(FugitiveGitDir())
    return s:RangeError('selected commits do not belong to the active repository', a:visual)
  endif
  if first !=# last
    let forward = fugitive#Execute([{'git_dir': first_dir}, 'merge-base', '--is-ancestor', first, last]).exit_status
    if forward == 1
      let reverse = fugitive#Execute([{'git_dir': first_dir}, 'merge-base', '--is-ancestor', last, first]).exit_status
      if reverse == 0
        let [first, last] = [last, first]
      elseif reverse == 1
        return cmd . first . '..' . last
      else
        return s:RangeError('could not determine commit ancestry', a:visual)
      endif
    elseif forward != 0
      return s:RangeError('could not determine commit ancestry', a:visual)
    endif
  endif
  let base = s:ReviewBase(first, first_dir)
  return empty(base) ? s:RangeError('could not resolve the comparison base', a:visual) : cmd . base . '..' . last
endfunction

let s:stage_labels = {':0': 'INDEX', ':1': 'BASE', ':2': 'TARGET', ':3': 'MERGE'}
let s:ref_cache = {}
let s:ref_cache_ttl = 5.0
let s:old_side_hl = ['DiffAdd:DiffDeleteLine', 'DiffTextAdd:DiffTextDelete']
let s:old_hl_wins = {}

function! s:ClearRefCache() abort
  let s:ref_cache = {}
endfunction

function! s:OnDiffOption() abort
  if v:option_new
    let s:ref_cache = {}
  endif
  call s:SyncDiffWinHighlight()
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
        \ {'git_dir': a:dir}, 'for-each-ref',
        \ '--format=%(HEAD)%09%(objectname)%09%(*objectname)%09%(symref)%09%(refname)',
        \ 'refs/heads', 'refs/tags', 'refs/remotes', 'refs/stash',
        \ ])
  if res.exit_status == 0
    for line in res.stdout
      let parts = split(line, "\t", 1)
      if len(parts) < 5 || !empty(parts[3])
        continue
      endif
      let [head, obj, peeled, _, refname] = parts[:4]
      let sha = empty(peeled) ? obj : peeled
      if sha !~# s:sha_pat . '$'
        continue
      endif
      if refname =~# '^refs/heads/'
        let prio = head ==# '*' ? 1 : 2
        let has_head_branch = has_head_branch || prio == 1
        let [kind, name] = ['branch', refname[11:]]
      elseif refname =~# '^refs/tags/'
        let [prio, kind, name] = [3, 'tag', refname[10:]]
      elseif refname =~# '^refs/remotes/'
        let [prio, kind, name] = [4, 'remote', refname[13:]]
      elseif refname ==# 'refs/stash'
        let [prio, kind, name] = [6, 'stash', 'stash']
      else
        continue
      endif
      if !has_key(best, sha) || prio < best[sha][0]
        let best[sha] = [prio, {'name': name, 'kind': kind}]
      endif
    endfor
  endif

  if !has_head_branch
    let head_res = fugitive#Execute([{'git_dir': a:dir}, 'rev-parse', '-q', '--verify', 'HEAD^{commit}'])
    let head_sha = head_res.exit_status == 0 ? get(head_res.stdout, 0, '') : ''
    if head_sha =~# s:sha_pat . '$' && (!has_key(best, head_sha) || 5 < best[head_sha][0])
      let best[head_sha] = [5, {'name': 'HEAD', 'kind': 'head'}]
    endif
  endif

  let refs = map(best, {_, v -> v[1]})
  let s:ref_cache[key] = {'time': reltime(), 'refs': refs}
  return refs
endfunction

function! FugitiveRepoRefs(dir) abort
  return type(a:dir) == v:t_string && !empty(a:dir) ? s:RepoRefs(a:dir) : {}
endfunction

function! s:CommitLabel(rev, dir) abort
  let ref = get(get(s:RepoRefs(a:dir), a:rev, {}), 'name', '')
  return empty(ref) ? a:rev[:6] : substitute(ref, '%', '%%', 'g')
endfunction

function! s:DiffPanes(exclude_winid, with_labels) abort
  let [panes, repo_id, has_fugitive, has_stage, local_dirs] = [[], '', 0, 0, []]
  for winid in get(get(gettabinfo(tabpagenr()), 0, {}), 'windows', [])
    if winid == a:exclude_winid || !getwinvar(winid, '&diff')
      continue
    endif
    let bufnr = winbufnr(winid)
    let name = bufname(bufnr)
    let dir = getbufvar(bufnr, 'git_dir', '')
    let [kind, rev, label] = ['', '', '']
    if name =~# '^fugitive://'
      let [object, parsed_dir] = fugitive#Parse(name)
      let rev = matchstr(object, '^\%(\x\{40}\|\x\{64}\|:[0-3]\)\ze:.')
      let side_dir = empty(dir) ? parsed_dir : dir
      let side_repo = empty(rev) ? '' : s:RepoId(side_dir)
      if empty(side_repo)
        return []
      endif
      let has_fugitive = 1
      if has_key(s:stage_labels, rev)
        let [kind, label, has_stage] = ['stage', a:with_labels ? s:stage_labels[rev] : '', 1]
        call add(local_dirs, resolve(side_dir))
      else
        let [kind, label] = ['commit', a:with_labels ? s:CommitLabel(rev, side_dir) : '']
      endif
    elseif !empty(name) && name !~# '://' && !empty(dir) && empty(getbufvar(bufnr, '&buftype'))
      let side_repo = s:RepoId(dir)
      if empty(side_repo)
        return []
      endif
      let [kind, label] = ['worktree', a:with_labels ? 'WORKTREE' : '']
      call add(local_dirs, resolve(dir))
    else
      return []
    endif
    if empty(repo_id)
      let repo_id = side_repo
    elseif repo_id !=# side_repo
      return []
    endif
    call add(panes, {'winid': winid, 'kind': kind, 'rev': rev, 'label': label})
  endfor
  if len(panes) < 2 || !has_fugitive
    return []
  endif
  if has_stage && len(local_dirs) > 1
    for side_dir in local_dirs[1:]
      if side_dir !=# local_dirs[0]
        return []
      endif
    endfor
  endif
  return panes
endfunction

function! s:OldDiffWinId(panes) abort
  if len(a:panes) != 2
    return 0
  endif
  let [p0, p1] = a:panes
  if (p0.kind ==# 'stage' && p0.rev !=# ':0') || (p1.kind ==# 'stage' && p1.rev !=# ':0')
    return 0
  endif
  if p0.kind ==# 'worktree' && p1.kind !=# 'worktree'
    return p1.winid
  elseif p1.kind ==# 'worktree' && p0.kind !=# 'worktree'
    return p0.winid
  elseif p0.kind ==# 'stage' && p1.kind ==# 'commit'
    return p1.winid
  elseif p1.kind ==# 'stage' && p0.kind ==# 'commit'
    return p0.winid
  elseif p0.kind ==# 'commit' && p1.kind ==# 'commit'
    return p0.winid
  endif
  return 0
endfunction

function! s:SetOldSideWinHighlight(winid, enable) abort
  let cur = getwinvar(a:winid, '&winhighlight', '')
  let entries = filter(split(cur, ','), '!empty(v:val) && index(s:old_side_hl, v:val) < 0')
  if a:enable
    call extend(entries, s:old_side_hl)
    let s:old_hl_wins[a:winid] = 1
  else
    silent! call remove(s:old_hl_wins, a:winid)
  endif
  let updated = join(entries, ',')
  if updated !=# cur
    call setwinvar(a:winid, '&winhighlight', updated)
  endif
endfunction

function! s:HasDiffBg(group) abort
  let id = synIDtrans(hlID(a:group))
  return id > 0 && (!empty(synIDattr(id, 'bg#')) || !empty(synIDattr(id, 'bg')))
endfunction

function! s:SyncDiffWinHighlight(...) abort
  let exclude = a:0 ? a:1 : 0
  if exclude
    silent! call remove(s:old_hl_wins, exclude)
  endif
  let winids = get(get(gettabinfo(tabpagenr()), 0, {}), 'windows', [])
  let active = 0
  for winid in winids
    if winid != exclude && (getwinvar(winid, '&diff') || has_key(s:old_hl_wins, winid))
      let active = 1
      break
    endif
  endfor
  if !active
    return
  endif
  let old_winid = s:HasDiffBg('DiffDeleteLine') && s:HasDiffBg('DiffTextDelete')
        \ ? s:OldDiffWinId(s:DiffPanes(exclude, 0)) : 0
  for winid in winids
    if winid != exclude
      call s:SetOldSideWinHighlight(winid, winid == old_winid)
    endif
  endfor
endfunction

function! s:QfProgress(panes) abort
  let qf = getqflist({'idx': 0, 'size': 0})
  if qf.idx < 1 || qf.idx > qf.size
    return ''
  endif
  let item = get(getqflist({'idx': qf.idx, 'items': 1}).items, 0, {})
  if !get(item, 'valid', 0) || get(item, 'bufnr', 0) <= 0
    return ''
  endif
  for p in a:panes
    if winbufnr(p.winid) == item.bufnr
      return qf.idx . '/' . qf.size
    endif
  endfor
  return ''
endfunction

function! s:DiffFlag() abort
  if !&diff
    return ''
  endif
  let panes = s:DiffPanes(0, 1)
  if empty(panes)
    return ''
  endif
  let current = win_getid()
  let progress = s:QfProgress(panes)
  let narrow = &columns < 80
  let title_hl = hlexists('StatusLineTitle') ? 'StatusLineTitle' : 'Title'
  let dim_hl = hlexists('StatusLineDim') ? 'StatusLineDim' : 'NonText'
  let labels = map(panes, {_, p -> p.winid == current ? '%#' . title_hl . '#' . p.label . '%*' : p.label})
  let sep = len(labels) == 2
        \ ? (narrow ? '%#' . dim_hl . '#→%*' : ' %#' . dim_hl . '#→%* ')
        \ : '%#' . dim_hl . '#|%*'
  let prefix = empty(progress) ? ''
        \ : (narrow ? progress . '%#' . dim_hl . '#│%*' : progress . ' %#' . dim_hl . '#│%* ')
  return '[' . prefix . join(labels, sep) . ']'
endfunction

nnoremap <expr> <Plug>(fudiff-qf-difftool) <SID>QfDifftoolCmd(0)
xnoremap <expr> <Plug>(fudiff-qf-difftool) <SID>QfDifftoolCmd(1)
nnoremap <expr> <Plug>(fudiff-commit-difftool) <SID>CommitDifftoolCmd()

augroup Fudiff
  autocmd!
  autocmd QuickFixCmdPost cfugitive-difftool,cfugitive-log call <SID>ClearRefCache() | call <SID>PersistDifftoolPeers()
  autocmd User FugitiveChanged call <SID>ClearRefCache()
  autocmd FocusGained,ShellCmdPost * call <SID>ClearRefCache()
  autocmd OptionSet diff call <SID>OnDiffOption()
  autocmd BufWinEnter,WinEnter,TabEnter,ColorScheme * call <SID>SyncDiffWinHighlight()
  autocmd User FugitiveObject,FugitiveStageBlob call <SID>SyncDiffWinHighlight()
  autocmd WinClosed * call <SID>SyncDiffWinHighlight(str2nr(expand('<amatch>')))
  autocmd User Flags call Hoist('window', '%{%' . s:sid . 'DiffFlag()%}')
augroup END
