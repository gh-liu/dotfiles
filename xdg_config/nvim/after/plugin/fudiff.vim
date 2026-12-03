" fudiff.vim - Difftool/log quickfix helpers for vim-fugitive
" 1. Copies Fugitive's list-level context.items[].diff into per-item user_data
"    so peers survive :Cfilter, exposing FugitiveQfDiffTarget() for Ud.
" 2. Maps Us in quickfix (Normal/Visual) to prefill :G difftool --name-status
"    for the commit or commit range under the cursor/selection.

if exists('g:loaded_fudiff') || !exists('*FugitiveGitDir')
  finish
endif
let g:loaded_fudiff = 1

function! s:PersistDifftoolPeers() abort
  let qf = getqflist({'id': 0, 'context': 1, 'items': 1})
  for i in range(len(qf.items))
    let diff = get(qf.context.items[i], 'diff', [])
    if !empty(diff)
      let qf.items[i].user_data = {'fugitive_peer': diff[0].filename}
    endif
  endfor
  call setqflist([], 'r', {'id': qf.id, 'items': qf.items})
endfunction

function! FugitiveQfDiffTarget() abort
  let qf = getqflist({'idx': 0, 'items': 1})
  if qf.idx <= 0 || qf.items[qf.idx - 1].bufnr != bufnr('')
    return ''
  endif
  let ud = get(qf.items[qf.idx - 1], 'user_data', {})
  let peer = type(ud) == v:t_dict ? get(ud, 'fugitive_peer', '') : ''
  let m = matchlist(peer, '^fugitive://.*//\(\x\{40,64\}\)/\(.\+\)$')
  if empty(m)
    return ''
  endif
  return FugitiveReal(peer) !=# FugitiveReal(bufname(''))
        \ ? m[1][:7] . ':' . fnameescape(m[2])
        \ : m[1][:7]
endfunction

function! s:QfCommitHash(lnum) abort
  let items = getwininfo(win_getid())[0].loclist ? getloclist(0) : getqflist()
  let item = get(items, a:lnum - 1, {})
  let m = matchlist(bufname(get(item, 'bufnr', -1)), '^fugitive://.*//\(\x\{40,64\}\)\(/\|$\)')
  return empty(m) ? '' : m[1][:7]
endfunction

function! s:QfUsCmd(visual) abort
  if a:visual
    let l1 = line('v')
    let l2 = line('.')
    let top = s:QfCommitHash(min([l1, l2]))
    let bot = s:QfCommitHash(max([l1, l2]))
    if !empty(top) && !empty(bot) && top !=# bot
      let older_first = fugitive#Execute(['merge-base', '--is-ancestor', top, bot]).exit_status == 0
      return ":\<C-U>G difftool --name-status " . (older_first ? top . '..' . bot : bot . '..' . top)
    endif
    let hash = !empty(top) ? top : bot
  else
    let hash = s:QfCommitHash(line('.'))
  endif
  return empty(hash)
        \ ? ":\<C-U>G difftool --name-status "
        \ : ":\<C-U>G difftool --name-status " . hash . '~..' . hash
endfunction

function! s:SetupQfBuffer() abort
  nnoremap <buffer><expr> Us <SID>QfUsCmd(0)
  nmap <buffer> US Us
  xnoremap <buffer><expr> Us <SID>QfUsCmd(1)
  xmap <buffer> US Us
endfunction

augroup Fudiff
  autocmd!
  autocmd QuickFixCmdPost cfugitive-difftool,cfugitive-log call <SID>PersistDifftoolPeers()
  autocmd FileType qf call <SID>SetupQfBuffer()
augroup END
