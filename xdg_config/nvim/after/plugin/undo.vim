" Wipe undo history.
"   :UndoWipe         clear current buffer's undo + delete its undo files in &undodir
"   :UndoWipe ++all   delete undo files in the first directory in &undodir
" :h clear-undo  :h undofile()  :h persistent-undo
if exists('g:loaded_undo')
  finish
endif
let g:loaded_undo = 1

command! -nargs=? -bar -complete=customlist,s:UndoWipeComplete UndoWipe call s:UndoWipe(<q-args>)

function! s:UndoWipeComplete(a, c, p) abort
    return filter(['++all'], 'stridx(v:val, a:a) == 0')
endfunction

" Section: Find persistent undo files

function! s:IsUndoFile(path) abort
    if getftype(a:path) !=# 'file'
        return v:false
    endif
    try
        " Vim and Neovim share this magic; the format version follows it.
        return readblob(a:path, 0, 9) == 0z56696D9F556E446FE5
    catch /^Vim\%((\a\+)\)\=:E48[45]:/
        return v:false
    endtry
endfunction

function! s:UndoFiles(path) abort
    if empty(a:path)
        return []
    endif
    let l:dirs = &undodir
    let l:files = []
    try
        " undofile() only returns the write target. Ask it once per directory
        " to use the editor's naming rules, keeping escaped commas intact.
        for l:dir in split(l:dirs, '\\\@<!,\s*')
            " undofile() can create a missing directory as a write fallback.
            if !isdirectory(substitute(l:dir, '\\,', ',', 'g'))
                continue
            endif
            noautocmd let &undodir = l:dir
            let l:file = undofile(a:path)
            if !empty(l:file)
                call add(l:files, l:file)
            endif
        endfor
    finally
        noautocmd let &undodir = l:dirs
    endtry
    return l:files
endfunction

" Section: Clear undo history

function! s:UndoWipe(arg) abort
    if a:arg ==# '++all'
        let l:raw = get(split(&undodir, ','), 0, '')
        let l:dir = substitute(expand(l:raw), '/\+$', '', '')
        if empty(l:dir) || l:dir ==# '.' || !isdirectory(l:dir)
            echohl ErrorMsg | echomsg 'UndoWipe: refusing to wipe unsafe &undodir: ' . string(l:raw) | echohl None
            return
        endif
        let l:dir = fnamemodify(l:dir, ':p')
        let l:n = 0
        for l:name in readdir(l:dir)
            let l:f = l:dir . l:name
            if s:IsUndoFile(l:f)
                if delete(l:f) != 0
                    echoerr 'UndoWipe: could not delete ' . l:f
                else
                    let l:n += 1
                endif
            endif
        endfor
        echo printf('UndoWipe: removed %d file(s) under %s', l:n, l:dir)
        return
    endif

    if !empty(a:arg)
        echohl ErrorMsg | echomsg 'UndoWipe: invalid argument: ' . a:arg | echohl None
        return
    endif

    if !&modifiable
        echoerr 'UndoWipe: buffer is not modifiable'
        return
    endif
    let l:old = &l:undolevels
    let l:was_modified = &l:modified
    try
        setlocal undolevels=-1
        noautocmd silent execute "normal! a \<BS>\<Esc>"
    finally
        let &l:undolevels = l:old
        if !l:was_modified
            setlocal nomodified
        endif
    endtry

    let l:removed = 0
    for l:uf in s:UndoFiles(expand('%:p'))
        if s:IsUndoFile(l:uf)
            if delete(l:uf) != 0
                echoerr 'UndoWipe: could not delete ' . l:uf
            endif
            let l:removed += 1
        endif
    endfor
    echo 'UndoWipe: cleared buffer undo history' . (l:removed ? printf(' and removed %d undo file(s)', l:removed) : '')
endfunction
