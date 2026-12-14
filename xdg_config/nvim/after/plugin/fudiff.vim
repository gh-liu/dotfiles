" fudiff.vim - Review Git changes from Fugitive lists
"
" Build comparisons: <Plug>(fudiff-commit-difftool) prefills :Git difftool
" for the commit behind a commit, blob, or tag buffer. <Plug>(fudiff-qf-difftool)
" prefills it from one commit or a Visual range in either list type.
"
" Open comparisons: Ud and @:/@@ match the current buffer against the
" current location-list and quickfix entries. Prefer the local entry on
" ties, ask for different comparisons, and confirm native diffs explicitly.
"
" Read comparisons: Flagship shows Git objects and the current position
" of a matching list entry. Two-way diffs highlight the comparison base.
"
" Public API: FudiffQfDiffTarget([mode]) resolves/opens the current review diff
" peer; FudiffRepoRefs(dir) returns cached branch/tag/remote/stash ref labels.
"
" See lua/liu/pack.lua for key bindings and review workflows.

if exists('g:loaded_fudiff') || !exists('*FugitiveGitDir')
  finish
endif
let g:loaded_fudiff = 1
let s:sid = expand('<SID>')
let s:sha_pat = '^\%(\x\{40}\|\x\{64}\)'

" Section: Shared repository and list helpers

function! s:ParseFugitive(path) abort
  try
    return FugitiveParse(a:path)
  catch /^fugitive:/
    return ['', '']
  endtry
endfunction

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
  let [object, dir] = s:ParseFugitive(name)
  let hash = matchstr(object, s:sha_pat . '\ze\%(:\|$\)')
  return empty(hash) || empty(dir) ? ['', ''] : [hash, dir]
endfunction

function! s:ReviewBase(commit, dir) abort
  let object = FugitiveExecute(['cat-file', 'commit', a:commit], a:dir)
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
  let tree = FugitiveExecute(['hash-object', '-t', 'tree', '--stdin'], a:dir)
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
  let cmd = ":\<C-U>" . s:DifftoolListPrefix() . 'Git! difftool --name-status '
  let [object, dir] = s:ParseFugitive(@%)
  let commit = matchstr(object, s:sha_pat . '\ze\%(:\|$\)')
  if empty(commit) || empty(dir)
    return cmd
  endif
  if get(b:, 'fugitive_type', '') ==# 'tag'
    let result = FugitiveExecute(['rev-parse', '--verify', commit . '^{commit}'], dir)
    if result.exit_status != 0
      return s:RangeError('tag does not point to a commit', 0)
    endif
    let commit = result.stdout[0]
  endif
  let base = s:ReviewBase(commit, dir)
  return empty(base) ? s:RangeError('could not resolve the comparison base', 0) : cmd . base . '..' . commit
endfunction

function! s:QfDifftoolCmd(visual) abort
  let cmd = ":\<C-U>" . s:DifftoolListPrefix() . 'Git! difftool --name-status '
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
    let forward = FugitiveExecute(['merge-base', '--is-ancestor', first, last], first_dir).exit_status
    if forward == 1
      let reverse = FugitiveExecute(['merge-base', '--is-ancestor', last, first], first_dir).exit_status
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
    let [object, dir] = s:ParseFugitive(a:peer)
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

" --raw includes both modes and object IDs before the status.
function! s:ToolStatus(item) abort
  return substitute(get(a:item, 'text', ''), '^:\o\+ \o\+ \x\+ \x\+ ', '', '')
endfunction

function! s:ContextPeer(entry) abort
  let diff = type(a:entry) == v:t_dict ? get(a:entry, 'diff', []) : []
  if type(diff) != v:t_list || len(diff) != 1 || type(diff[0]) != v:t_dict || s:ToolStatus(diff[0]) ==# 'U'
    return ''
  endif
  let peer = get(diff[0], 'filename', '')
  return type(peer) == v:t_string ? peer : ''
endfunction

function! s:ClearStaleMeta(item) abort
  let data = get(a:item, 'user_data', v:null)
  if type(data) != v:t_dict
    return 0
  endif
  let cleaned = filter(copy(data), 'index(["fugitive_peer", "fugitive_difftool"], v:key) < 0')
  if len(cleaned) == len(data)
    return 0
  endif
  if empty(cleaned)
    call remove(a:item, 'user_data')
  else
    let a:item.user_data = cleaned
  endif
  return 1
endfunction

" Only absence (as after :Cfilter) permits falling back to item metadata.
function! s:ReviewContexts(list) abort
  if type(a:list.context) != v:t_dict || !has_key(a:list.context, 'items')
    return v:null
  endif
  let rows = a:list.context.items
  return type(rows) == v:t_list && len(rows) == a:list.size ? rows : v:false
endfunction

function! s:PersistDifftoolPeers(winid) abort
  " :Cfilter and :Lfilter keep item user_data, but not the list context.
  let list = s:ReadList(a:winid, {'id': 0, 'idx': 0, 'size': 0, 'title': 1, 'context': 1, 'items': 1})
  let contexts = s:ReviewContexts(list)
  if contexts is v:null
    return
  endif
  let is_difftool = s:IsDifftoolTitle(get(list, 'title', ''))
  let changed = 0
  if contexts is v:false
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

function! s:LocalOwner() abort
  let win = getloclist(0, {'filewinid': 0}).filewinid
  return win ? win : win_getid()
endfunction

function! s:OnReviewList(event) abort
  call s:ClearRefCache()
  call s:PersistDifftoolPeers(a:event =~# '^l' ? s:LocalOwner() : 0)
endfunction

" Read only the selected row. Display uses this same snapshot without
" performing the index and repository checks needed before opening.
function! s:CurrentEntry(owner, bufnr) abort
  let idx = s:ReadList(a:owner, {'idx': 0}).idx
  if idx < 1
    return {}
  endif
  let list = s:ReadList(a:owner, {'idx': idx, 'id': 0, 'size': 0, 'items': 1, 'context': 1})
  let item = get(list.items, 0, {})
  if !get(item, 'valid', 0) || (a:bufnr && item.bufnr != a:bufnr)
    return {}
  endif
  let contexts = s:ReviewContexts(list)
  let status = s:ToolStatus(item)
  if contexts is v:false
    return {}
  elseif contexts is v:null
    let data = get(item, 'user_data', v:null)
    let peer = type(data) == v:t_dict ? get(data, 'fugitive_peer', '') : ''
    let unmerged = status ==# 'U' && s:IsDifftoolItem(item)
    let sides = []
  else
    let row = contexts[idx - 1]
    let peer = s:ContextPeer(row)
    let sides = type(row) == v:t_dict ? get(row, 'diff', []) : []
    let unmerged = status ==# 'U' && type(sides) == v:t_list && !empty(sides)
          \ && type(sides[0]) == v:t_dict && (len(sides) > 1 || s:ToolStatus(sides[0]) ==# 'U')
  endif
  return {'owner': a:owner, 'bufnr': item.bufnr, 'id': list.id, 'idx': idx, 'size': list.size,
        \ 'peer': type(peer) == v:t_string ? peer : '', 'unmerged': unmerged,
        \ 'modified': status ==# 'M', 'sides': sides}
endfunction

function! s:ReviewEntry(owner, bufnr) abort
  let entry = s:CurrentEntry(a:owner, a:bufnr)
  if empty(entry) || entry.unmerged
    return entry
  endif
  let peer = entry.peer
  let [peer_kind, peer_dir] = s:ParsePeer(peer)
  if empty(peer_dir)
    return {}
  endif
  let item_name = bufname(a:bufnr)
  let item_dir = getbufvar(a:bufnr, 'git_dir', '')
  if empty(item_dir)
    let item_dir = FugitiveExtractGitDir(item_name)
  endif
  if empty(item_dir)
    return {}
  endif
  let item_is_commit = item_name =~# '^fugitive://' && s:ParseFugitive(item_name)[0] =~# s:sha_pat . ':.'
  let same_repo = peer_kind ==# 'stage' || (peer_kind ==# 'worktree' && !item_is_commit)
        \ ? resolve(item_dir) ==# resolve(peer_dir)
        \ : s:RepoId(item_dir) ==# s:RepoId(peer_dir)
  if !same_repo
    return {}
  endif
  if peer_kind ==# 'stage'
    let [peer_object, _] = s:ParseFugitive(peer)
    if FugitiveExecute(['rev-parse', '-q', '--verify', peer_object], peer_dir).exit_status != 0
      " M can accompany U during a conflict; verify the actual index.
      let path = peer_object[3:]
      let stages = FugitiveExecute(['--literal-pathspecs', 'ls-files', '-u', '--', path], peer_dir)
      if stages.exit_status || empty(stages.stdout)
        return {}
      endif
      let entry.unmerged = 1
    endif
  endif
  return entry
endfunction

function! s:ReviewChoices() abort
  let win = win_getid()
  let buf = bufnr('')
  let local = s:ReviewEntry(win, buf)
  let qf = s:ReviewEntry(0, buf)
  if empty(local)
    return empty(qf) ? [] : [qf]
  endif
  if empty(qf) || (local.unmerged && qf.unmerged)
        \ || (!local.unmerged && !qf.unmerged && local.peer ==# qf.peer)
    return [local]
  endif
  return [qf, local]
endfunction

function! s:PeerLabel(entry) abort
  if a:entry.unmerged
    return 'Native conflict (:Gvdiffsplit!)'
  endif
  let peer = a:entry.peer
  if peer !~# '^fugitive://'
    return 'WORKTREE  ' . strtrans(peer)
  endif
  let [object, _] = s:ParseFugitive(peer)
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
            \ '1. Quickfix       ' . s:PeerLabel(choices[0]),
            \ '2. Location list  ' . s:PeerLabel(choices[1]),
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
  return choice.unmerged ? {'action': 'prompt-native'} : {'action': 'open', 'candidate': choice}
endfunction

" The typeahead queue is shared across windows.
let s:pending = {}
let s:repeat_cmd = "call FudiffQfDiffTarget('repeat')"

" Only watch for interruption while the queued command is outstanding.
" SafeState covers discarded typeahead; an aborted command line can be
" followed by another command before the editor becomes idle.
function! s:TakePending() abort
  let pending = s:pending
  if !empty(pending)
    let s:pending = {}
    autocmd! Fudiff SafeState *
    autocmd! Fudiff CmdlineLeave :
  endif
  return pending
endfunction

function! FudiffQfDiffTarget(...) abort
  if !a:0
    let choices = s:ReviewChoices()
    return len(choices) == 1 && !choices[0].unmerged ? fnameescape(choices[0].peer) : ''
  endif
  let pending = s:TakePending()
  if !empty(pending) && pending.win != win_getid()
    return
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
      let s:pending = {'win': win_getid(), 'choice': result.candidate}
      autocmd Fudiff SafeState * call <SID>TakePending()
      autocmd Fudiff CmdlineLeave : if v:event.abort || getcmdline() !=# s:repeat_cmd | call <SID>TakePending() | endif
      call feedkeys(':' . s:repeat_cmd . "\<CR>", 'nti')
    elseif result.action ==# 'prompt-native'
      call feedkeys(':Gvdiffsplit! ', 'ni')
    endif
    return
  endif
  if !empty(pending)
    let choice = pending.choice
    let result = index(s:ReviewChoices(), choice) >= 0 ? {'action': 'open', 'candidate': choice} : {'action': 'cancel'}
  else
    let result = s:ResolveReviewDiff()
  endif
  if result.action ==# 'open'
    let win = win_getid()
    execute 'Gvdiffsplit! ' . fnameescape(result.candidate.peer)
    if getwinvar(win, '&diff')
      call setwinvar(win, 'fudiff_direction', [result.candidate.bufnr, bufnr(result.candidate.peer)])
      call s:SyncDiffWinHighlight()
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
    unlet! w:fudiff_direction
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
  let res = FugitiveExecute([
        \ 'for-each-ref',
        \ '--format=%(HEAD)%09%(objectname)%09%(*objectname)%09%(symref)%09%(refname)',
        \ 'refs/heads', 'refs/tags', 'refs/remotes', 'refs/stash',
        \ ], a:dir)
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
    let head_res = FugitiveExecute(['rev-parse', '-q', '--verify', 'HEAD^{commit}'], a:dir)
    let head_sha = head_res.exit_status == 0 ? get(head_res.stdout, 0, '') : ''
    if head_sha =~# s:sha_pat . '$' && (!has_key(best, head_sha) || 5 < best[head_sha][0])
      let best[head_sha] = [5, {'name': 'HEAD', 'kind': 'head'}]
    endif
  endif

  let refs = map(best, {_, v -> v[1]})
  let s:ref_cache[key] = {'time': reltime(), 'refs': refs}
  return refs
endfunction

function! FudiffRepoRefs(dir) abort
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
      let [object, parsed_dir] = s:ParseFugitive(name)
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
    call add(panes, {'winid': winid, 'bufnr': bufnr, 'kind': kind, 'rev': rev, 'label': label})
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
  if r0 != r1
    return r0 < r1 ? p0.winid : p1.winid
  elseif p0.kind !=# 'commit'
    return 0
  endif
  " Manual commit diffs default to the left pane. Only an explicit
  " comparison with its target now on the left can reverse that order.
  return getwinvar(p0.winid, 'fudiff_direction', []) ==# [p0.bufnr, p1.bufnr] ? p1.winid : p0.winid
endfunction

function! s:SetOldSideWinHighlight(winid, enable) abort
  if !a:enable && !has_key(s:old_hl_wins, a:winid)
    return
  endif
  let cur = getwinvar(a:winid, '&winhighlight', '')
  let entries = split(cur, ',')
  let owned = get(s:old_hl_wins, a:winid, [])
  if a:enable
    call filter(owned, 'index(entries, v:val) >= 0')
    for mapping in s:old_side_hl
      if match(entries, '^' . matchstr(mapping, '^[^:]*:')) < 0
        call add(entries, mapping)
        call add(owned, mapping)
      endif
    endfor
    let s:old_hl_wins[a:winid] = owned
  else
    call filter(entries, 'index(owned, v:val) < 0')
    call remove(s:old_hl_wins, a:winid)
  endif
  let updated = join(entries, ',')
  if updated !=# cur
    call setwinvar(a:winid, '&winhighlight', updated)
  endif
endfunction

" A split copies winhighlight, but not its ownership.
function! s:InheritWindow() abort
  let new_tab = winnr('$') == 1
  let tab = new_tab ? tabpagenr('#') : tabpagenr()
  let parent = win_getid(new_tab ? tabpagewinnr(tab) : winnr('#'), tab)
  if has_key(s:old_hl_wins, parent)
    let s:old_hl_wins[win_getid()] = copy(s:old_hl_wins[parent])
  endif
endfunction

function! s:HasDiffBg(group) abort
  let id = synIDtrans(hlID(a:group))
  return id > 0 && (!empty(synIDattr(id, 'bg#')) || !empty(synIDattr(id, 'bg')))
endfunction

function! s:SyncDiffWinHighlight(...) abort
  if exists('w:fudiff_direction') && w:fudiff_direction[0] != bufnr()
    unlet w:fudiff_direction
  endif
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

function! s:MatchesDiff(entry, panes) abort
  if empty(a:entry)
    return 0
  endif
  let others = filter(copy(a:panes), 'v:val.bufnr != a:entry.bufnr')
  if len(others) != len(a:panes) - 1
    return 0
  endif
  let names = map(copy(others), 'nvim_buf_get_name(v:val.bufnr)')
  if len(others) == 1
    return !a:entry.unmerged && a:entry.peer ==# names[0]
  endif

  " An unmerged diff can have an extra BASE pane. An M row can refer
  " to the missing index slot of the same conflicted worktree file.
  let target = nvim_buf_get_name(a:entry.bufnr)
  if a:entry.unmerged || (a:entry.modified && a:entry.peer =~# '^fugitive://.\+//0/'
        \ && FugitiveReal(a:entry.peer) ==# target)
    let stages = sort(map(copy(others), 'v:val.rev'))
    return (stages ==# [':2', ':3'] || stages ==# [':1', ':2', ':3'])
          \ && empty(filter(names, 'FugitiveReal(v:val) !=# target'))
  endif

  " Merge history may name several parents. Never infer them from a
  " matching target alone.
  let sides = a:entry.sides
  return type(sides) == v:t_list && len(sides) == len(names)
        \ && sort(map(copy(sides), 'type(v:val) == v:t_dict ? get(v:val, "filename", "") : ""')) ==# sort(names)
endfunction

function! s:ReviewProgress(panes) abort
  " The split may have copied the target's LL into the peer window.
  " Only the pane displaying the entry's own buffer can supply its LL.
  for pane in a:panes
    let entry = s:CurrentEntry(pane.winid, pane.bufnr)
    if s:MatchesDiff(entry, a:panes)
      return entry.idx . '/' . entry.size
    endif
  endfor
  let entry = s:CurrentEntry(0, 0)
  return s:MatchesDiff(entry, a:panes) ? entry.idx . '/' . entry.size : ''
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
  autocmd WinNew * call <SID>InheritWindow()
  autocmd QuickFixCmdPost cfugitive-difftool,lfugitive-difftool,cfugitive-log,lfugitive-log call <SID>OnReviewList(expand('<amatch>'))
  autocmd User FugitiveChanged call <SID>ClearRefCache()
  autocmd FocusGained,ShellCmdPost * call <SID>ClearRefCache()
  autocmd OptionSet diff call <SID>OnDiffOption()
  autocmd BufWinEnter,WinEnter,ColorScheme * call <SID>SyncDiffWinHighlight()
  autocmd User FugitiveObject,FugitiveStageBlob call <SID>SyncDiffWinHighlight()
  autocmd WinClosed * call <SID>SyncDiffWinHighlight(str2nr(expand('<amatch>')))
  autocmd User Flags call Hoist('window', '%{%' . s:sid . 'DiffFlag()%}')
augroup END
