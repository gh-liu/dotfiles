let s:stage_labels = {'0': 'INDEX', '1': 'BASE', '2': 'TARGET', '3': 'MERGE'}

function! s:FormatDiffSide(name) abort
  if type(a:name) != v:t_string || empty(a:name)
    return ''
  endif
  if a:name =~# '^fugitive://'
    if !exists('*FugitiveParse')
      return ''
    endif
    try
      let [rev, dir] = FugitiveParse(a:name)
    catch
      return ''
    endtry
    let match = matchlist(rev, '^\(\x\+\):.\+$')
    if !empty(match) && index([40, 64], strlen(match[1])) >= 0
      let ref = ''
      if exists('*FudiffRepoRefs')
        try
          let refs = FudiffRepoRefs(dir)
          let entry = type(refs) == v:t_dict ? get(refs, match[1], {}) : {}
          let ref = type(entry) == v:t_dict ? get(entry, 'name', '') : ''
        catch
        endtry
      endif
      return type(ref) == v:t_string && !empty(ref) ? substitute(ref, '%', '%%', 'g') : strpart(match[1], 0, 7)
    endif
    let stage = matchstr(rev, '^:\zs[0-3]\ze:.\+$')
    return get(s:stage_labels, stage, '')
  endif
  return stridx(a:name, '://') < 0 ? 'WORKTREE' : ''
endfunction

function! s:RightLabel(Get) abort
  let lnum = line('.')
  let progress = lnum . '/' . line('$')
  let qf = a:Get({'idx': lnum, 'items': 1, 'context': 1, 'size': 0})
  let item = get(get(qf, 'items', []), 0, {})
  if !get(item, 'valid', 0) || get(item, 'bufnr', 0) <= 0
    return progress
  endif
  let data = get(item, 'user_data')
  let peer = type(data) == v:t_dict ? get(data, 'fugitive_peer', '') : ''
  if type(peer) != v:t_string || empty(peer)
    let context = get(qf, 'context')
    let entries = type(context) == v:t_dict ? get(context, 'items', []) : []
    let entry = type(entries) == v:t_list && len(entries) == qf.size ? get(entries, lnum - 1, {}) : {}
    let diff = type(entry) == v:t_dict ? get(entry, 'diff', []) : []
    let peer = type(diff) == v:t_list && len(diff) == 1 && type(diff[0]) == v:t_dict ? get(diff[0], 'filename', '') : ''
  endif
  let left = s:FormatDiffSide(peer)
  let right = s:FormatDiffSide(bufname(item.bufnr))
  if empty(left) || empty(right)
    return progress
  endif
  let dim = '%#' . (hlexists('StatusLineDim') ? 'StatusLineDim' : 'NonText') . '#'
  let space = &columns < 80 ? '' : ' '
  let pipe = space . dim . '│%*' . space
  let arrow = space . dim . '→%*' . space
  return '[' . progress . pipe . left . arrow . right . ']'
endfunction

function! s:StackLabel(right) abort
  let win = win_getid()
  let loclist = getwininfo(win)[0].loclist
  let Get = loclist ? function('getloclist', [win]) : function('getqflist')
  if a:right
    return s:RightLabel(Get)
  endif
  let total = Get({'nr': '$'}).nr
  if total == 0
    return ''
  endif
  let title = hlexists('StatusLineTitle') ? 'StatusLineTitle' : 'Title'
  let stack = printf('[%s %d/%d]', loclist ? 'Location' : 'Quickfix', Get({'nr': 0}).nr, total)
  return '%#' . title . '#' . stack . '%*'
endfunction

setlocal signcolumn=no
let s:stack_label = expand('<SID>') . 'StackLabel'
let &l:statusline = '%{%' . s:stack_label . '(0)%} %{get(w:, "quickfix_title", "")} %= %{%' . s:stack_label . '(1)%}'

let s:info = getwininfo(win_getid())[0]
if s:info.loclist
  setlocal winhighlight+=QuickFixLine:LocListLine
else
  setlocal winhighlight-=QuickFixLine:LocListLine
endif
if s:info.quickfix && !s:info.loclist
  wincmd J
endif
" if exists('+winpinned')
"   setlocal winpinned
" endif

let s:filter = s:info.loclist ? 'Lfilter' : 'Cfilter'
execute 'nnoremap <buffer> cf :<C-U>' . s:filter . '<Space>'
execute 'nnoremap <buffer> cF :<C-U>' . s:filter . '!<Space>'

let s:prefix = s:info.loclist ? 'l' : 'c'
execute 'nnoremap <buffer> [f <Cmd>execute "' . s:prefix . 'older " . v:count1<CR>'
execute 'nnoremap <buffer> ]f <Cmd>execute "' . s:prefix . 'newer " . v:count1<CR>'
