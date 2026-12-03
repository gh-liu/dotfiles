" fudiff.vim - Difftool quickfix peer persistence for vim-fugitive
" Fugitive stores difftool peers in list-level context.items, which :Cfilter
" drops. Copying the peer into per-item user_data keeps it across :Cfilter
" and exposes FugitiveQfDiffTarget() for Ud (base rev + old path on renames).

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

augroup Fudiff
  autocmd!
  autocmd QuickFixCmdPost cfugitive-difftool call <SID>PersistDifftoolPeers()
augroup END
