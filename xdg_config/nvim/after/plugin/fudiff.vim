" fudiff.vim - Review Git changes from Fugitive lists
"
" Build comparisons: <Plug>(fudiff-commit-difftool) prefills :Git difftool
" for the commit behind a commit, blob, or tag buffer. <Plug>(fudiff-qf-difftool)
" prefills it from one commit or a Visual range in either list type.
"
" Open comparisons: keep the diff peer on log and difftool entries so
" :Cfilter, :Lfilter, and list history preserve it. Ud and @:/@@ resolve
" peers from the current entries, ask when the two lists disagree, and
" wait for confirmation of the native diff when no peer is available.
" A location-list review that loses its peer does not borrow from quickfix.
"
" Read comparisons: Flagship shows the diff sides, Git refs, and progress
" from the selected list. Two-way diffs highlight the older side.
"
" See lua/liu/pack.lua for key bindings and review workflows.

if exists('g:loaded_fudiff') || !exists('*FugitiveGitDir')
  finish
endif
let g:loaded_fudiff = 1
let s:sid = expand('<SID>')
let s:sha_pat = '^\%(\x\{40}\|\x\{64}\)'

" Section: Shared repository and list helpers

function! s:RepoId(dir) abort
  return empty(a:dir) ? '' : resolve(FugitiveCommonDir(a:dir))
endfunction

function! s:IsDifftoolTitle(title) abort
  return type(a:title) == v:t_string && a:title =~# '^:Git\s\+.*\<\%(difftool\|mergetool\)\>'
endfunction

function! s:IsDifftoolItem(item) abort
  let data = get(a:item, 'user_data', v:null)
  return type(data) == v:t_dict && get(data, 'fugitive_difftool', 0)
endfunction

function! s:ReadList(winid, what) abort
  return a:winid ? getloclist(a:winid, a:what) : getqflist(a:what)
endfunction

" Section: Build comparisons

function! s:QfCommit(items, lnum) abort
  let item = get(a:items, a:lnum - 1, {})
  if s:IsDifftoolItem(item)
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

" [count] selects quickfix. With no count, a file window uses its own
" location list and a location-list window uses its filewinid owner.
" A quickfix window has no filewinid. Keep its results in quickfix so Ud
" can find them from the file window and [f can return to the input list.
function! s:DifftoolListPrefix() abort
  if v:count || (&buftype ==# 'quickfix' && !getloclist(0, {'filewinid': 0}).filewinid)
    return ''
  endif
  return '0'
endfunction

function! s:CommitDifftoolCmd() abort
  let cmd = ":\<C-U>" . s:DifftoolListPrefix() . 'G! difftool --name-status '
  let [object, dir] = fugitive#Parse(@%)
  let commit = matchstr(object, s:sha_pat . '\ze\%(:\|$\)')
  if empty(commit) || empty(dir)
    return cmd
  endif
  if get(b:, 'fugitive_type', '') ==# 'tag'
    let result = fugitive#Execute([{'git_dir': dir}, 'rev-parse', '--verify', commit . '^{commit}'])
    if result.exit_status != 0
      return s:RangeError('tag does not point to a commit', 0)
    endif
    let commit = result.stdout[0]
  endif
  let base = s:ReviewBase(commit, dir)
  return empty(base) ? s:RangeError('could not resolve the comparison base', 0) : cmd . base . '..' . commit
endfunction

function! s:QfDifftoolCmd(visual) abort
  let cmd = ":\<C-U>" . s:DifftoolListPrefix() . 'G! difftool --name-status '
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

" Section: Open and repeat comparisons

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
  return type(peer) == v:t_string ? peer : ''
endfunction

function! s:ClearStaleMeta(item) abort
  let data = get(a:item, 'user_data', v:null)
  if type(data) != v:t_dict || (!has_key(data, 'fugitive_peer') && !has_key(data, 'fugitive_difftool'))
    return 0
  endif
  let cleaned = filter(copy(data), 'v:key !=# "fugitive_peer" && v:key !=# "fugitive_difftool"')
  if empty(cleaned)
    call remove(a:item, 'user_data')
  else
    let a:item.user_data = cleaned
  endif
  return 1
endfunction

function! s:PersistDifftoolPeers(winid) abort
  " :Cfilter and :Lfilter keep item user_data, but not the list context.
  let list = s:ReadList(a:winid, {'id': 0, 'idx': 0, 'title': 1, 'context': 1, 'items': 1})
  let contexts = type(list.context) == v:t_dict ? get(list.context, 'items', v:null) : v:null
  if type(contexts) != v:t_list
    return
  endif
  let is_difftool = s:IsDifftoolTitle(get(list, 'title', ''))
  let changed = 0
  if len(contexts) != len(list.items)
    for item in list.items
      let changed = s:ClearStaleMeta(item) || changed
    endfor
  else
    for i in range(len(list.items))
      let peer = s:ContextPeer(contexts[i])
      if !empty(peer) && empty(s:ParsePeer(peer)[1])
        let peer = ''
      endif
      if empty(peer) && !is_difftool
        let changed = s:ClearStaleMeta(list.items[i]) || changed
        continue
      endif
      let raw = get(list.items[i], 'user_data', v:null)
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
        let list.items[i].user_data = next
        let changed = 1
      endif
    endfor
  endif
  if changed
    let what = {'id': list.id, 'idx': list.idx, 'items': list.items}
    if a:winid
      call setloclist(a:winid, [], 'r', what)
    else
      call setqflist([], 'r', what)
    endif
  endif
endfunction

function! s:OnReviewList(event) abort
  call s:ClearRefCache()
  " A missing local peer must not silently hand the review back to quickfix.
  let local = a:event =~# '^l'
  let win = getloclist(0, {'filewinid': 0}).filewinid
  let owner = win ? win : win_getid()
  call setwinvar(owner, 'fudiff_loclist', local)
  call s:PersistDifftoolPeers(local ? owner : 0)
endfunction

function! s:ReviewSnapshot(owner) abort
  return s:ReadList(a:owner, {'idx': 0, 'context': 1, 'items': 1})
endfunction

function! s:SnapshotPeer(list, bufnr) abort
  let idx = a:list.idx - 1
  let item = idx >= 0 ? get(a:list.items, idx, {}) : {}
  if !get(item, 'valid', 0) || item.bufnr != a:bufnr
    return ''
  endif
  let context = a:list.context
  if type(context) == v:t_dict && has_key(context, 'items')
    if type(context.items) != v:t_list || len(context.items) != len(a:list.items)
      return ''
    endif
    return s:ContextPeer(context.items[idx])
  endif
  let data = get(item, 'user_data', v:null)
  let peer = type(data) == v:t_dict ? get(data, 'fugitive_peer', '') : ''
  return type(peer) == v:t_string ? peer : ''
endfunction

function! s:ReviewPeer(owner, bufnr) abort
  let peer = s:SnapshotPeer(s:ReviewSnapshot(a:owner), a:bufnr)
  let [peer_kind, peer_dir] = s:ParsePeer(peer)
  if empty(peer_dir)
    return ''
  endif
  let item_name = bufname(a:bufnr)
  let item_dir = getbufvar(a:bufnr, 'git_dir', '')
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
  return peer
endfunction

function! s:ReviewChoices() abort
  let win = win_getid()
  let buf = bufnr('')
  let local = s:ReviewPeer(win, buf)
  let qf = empty(local) && get(w:, 'fudiff_loclist', 0) ? '' : s:ReviewPeer(0, buf)
  if empty(qf) && !empty(local) && !get(w:, 'fudiff_loclist', 0)
    let idx = getqflist({'idx': 0}).idx
    let item = idx > 0 ? get(getqflist({'idx': idx, 'items': 1}).items, 0, {}) : {}
    if get(item, 'valid', 0) && item.bufnr == buf && item.text ==# 'U' && s:IsDifftoolItem(item)
      " An unmerged tool entry requests Fugitive's native multi-way diff.
      return []
    endif
  endif
  let choices = []
  if !empty(qf)
    call add(choices, {'owner': 0, 'peer': qf, 'bufnr': buf})
  endif
  if !empty(local) && local !=# qf
    call add(choices, {'owner': win, 'peer': local, 'bufnr': buf})
  endif
  return choices
endfunction

function! s:PeerLabel(peer) abort
  if a:peer !~# '^fugitive://'
    return 'WORKTREE  ' . strtrans(a:peer)
  endif
  let [object, _] = fugitive#Parse(a:peer)
  if object =~# '^:0:'
    return 'INDEX  ' . strtrans(object[3:])
  endif
  return strtrans(substitute(object, '^\x\{7}\zs\x\+\ze:', '', ''))
endfunction

function! s:ResolveReviewDiff() abort
  let choices = s:ReviewChoices()
  if empty(choices)
    return {'action': 'prompt-native'}
  endif
  let choice = choices[0]
  if len(choices) == 2
    let win = win_getid()
    try
      let i = inputlist([
            \ 'Diff against (Enter cancels):',
            \ '1. Quickfix       ' . s:PeerLabel(choices[0].peer),
            \ '2. Location list  ' . s:PeerLabel(choices[1].peer),
            \ ])
    catch /^Vim:Interrupt$/
      return {'action': 'cancel'}
    endtry
    if i < 1 || i > 2 || win != win_getid()
      return {'action': 'cancel'}
    endif
    let choice = choices[i - 1]
    if index(s:ReviewChoices(), choice) < 0
      return {'action': 'cancel'}
    endif
  endif
  return {'action': 'open', 'candidate': choice}
endfunction

function! FugitiveQfDiffTarget(...) abort
  if !a:0
    let choices = s:ReviewChoices()
    return len(choices) == 1 ? fnameescape(choices[0].peer) : ''
  endif
  if &diff
    diffupdate
    echo 'diff updated'
    return
  endif
  if a:1 ==# 'invoke'
    let result = s:ResolveReviewDiff()
    if result.action ==# 'open'
      " Record a dynamic command in @: only after a successful selection.
      let w:fudiff_pending = result.candidate
      call feedkeys(":call FugitiveQfDiffTarget('repeat')\<CR>", 'nti')
    elseif result.action ==# 'prompt-native'
      call feedkeys(':Gvdiffsplit! ', 'ni')
    endif
    return
  endif
  if exists('w:fudiff_pending')
    let choice = remove(w:, 'fudiff_pending')
    let result = index(s:ReviewChoices(), choice) >= 0 ? {'action': 'open', 'candidate': choice} : {'action': 'cancel'}
  else
    let result = s:ResolveReviewDiff()
  endif
  if result.action ==# 'open'
    let win = win_getid()
    execute 'Gvdiffsplit! ' . fnameescape(result.candidate.peer)
    if getwinvar(win, '&diff')
      call setwinvar(win, 'fudiff_active', result.candidate)
    endif
  elseif result.action ==# 'prompt-native'
    call feedkeys(':Gvdiffsplit! ', 'ni')
  endif
endfunction

" Section: Display comparisons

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
  else
    unlet! w:fudiff_active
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

let s:kind_rank = {'commit': 1, 'stage': 2, 'worktree': 3}

function! s:OldDiffWinId(panes) abort
  if len(a:panes) != 2
    return 0
  endif
  let [p0, p1] = a:panes
  if (p0.kind ==# 'stage' && p0.rev !=# ':0') || (p1.kind ==# 'stage' && p1.rev !=# ':0')
    return 0
  endif
  let [r0, r1] = [s:kind_rank[p0.kind], s:kind_rank[p1.kind]]
  return r0 != r1 ? (r0 < r1 ? p0.winid : p1.winid) : (p0.kind ==# 'commit' ? p0.winid : 0)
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

function! s:ReviewProgress(panes) abort
  let active = {}
  let local_review = 0
  for pane in a:panes
    let local_review = local_review || getwinvar(pane.winid, 'fudiff_loclist', 0)
    let choice = getwinvar(pane.winid, 'fudiff_active', {})
    if get(choice, 'bufnr', 0) == winbufnr(pane.winid)
      let active = choice
      break
    endif
  endfor
  if !empty(active)
    let list = s:ReviewSnapshot(active.owner)
    return s:SnapshotPeer(list, active.bufnr) ==# active.peer ? list.idx . '/' . len(list.items) : ''
  endif
  if local_review
    return ''
  endif
  let qf = getqflist({'idx': 0, 'size': 0})
  if qf.idx < 1 || qf.idx > qf.size
    return ''
  endif
  let item = get(getqflist({'idx': qf.idx, 'items': 1}).items, 0, {})
  if !get(item, 'valid', 0) || get(item, 'bufnr', 0) <= 0
    return ''
  endif
  for pane in a:panes
    if winbufnr(pane.winid) == item.bufnr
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
  let progress = s:ReviewProgress(panes)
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

" Section: Mappings and autocommands

nnoremap <expr> <Plug>(fudiff-qf-difftool) <SID>QfDifftoolCmd(0)
xnoremap <expr> <Plug>(fudiff-qf-difftool) <SID>QfDifftoolCmd(1)
nnoremap <expr> <Plug>(fudiff-commit-difftool) <SID>CommitDifftoolCmd()

augroup Fudiff
  autocmd!
  autocmd QuickFixCmdPost cfugitive-difftool,lfugitive-difftool,cfugitive-log,lfugitive-log call <SID>OnReviewList(expand('<amatch>'))
  autocmd User FugitiveChanged call <SID>ClearRefCache()
  autocmd FocusGained,ShellCmdPost * call <SID>ClearRefCache()
  autocmd OptionSet diff call <SID>OnDiffOption()
  autocmd BufWinEnter,WinEnter,TabEnter,ColorScheme * call <SID>SyncDiffWinHighlight()
  autocmd User FugitiveObject,FugitiveStageBlob call <SID>SyncDiffWinHighlight()
  autocmd WinClosed * call <SID>SyncDiffWinHighlight(str2nr(expand('<amatch>')))
  autocmd User Flags call Hoist('window', '%{%' . s:sid . 'DiffFlag()%}')
augroup END
