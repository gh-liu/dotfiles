" vim -Nu NONE -i NONE -n -es -S xdg_config/nvim/tests/undo.vim
" nvim --headless -u NONE -i NONE -n -S xdg_config/nvim/tests/undo.vim
execute 'source ' . fnameescape(expand('<sfile>:p:h:h') . '/after/plugin/undo.vim')
let s:tmp = tempname()
let s:cwd = getcwd()
call mkdir(s:tmp)
try
    execute 'cd ' . fnameescape(s:tmp)
    set undodir=./.
    call setline(1, 'undo history')
    wundo .real-undo
    call writefile(['keep me'], 'ordinary.txt')
    call writefile(['not an undo file'], '.fake.un~')
    call mkdir('subdir')
    wundo subdir/nested-undo
    if has('unix')
        call system('ln -s subdir/nested-undo symlink-undo')
        call assert_equal(0, v:shell_error)
    endif

    UndoWipe ++all
    call assert_equal('', getftype('.real-undo'))
    call assert_equal(['keep me'], readfile('ordinary.txt'))
    call assert_equal(['not an undo file'], readfile('.fake.un~'))
    call assert_true(filereadable('subdir/nested-undo'))
    if has('unix')
        call assert_equal('link', getftype('symlink-undo'))
    endif

    edit! ordinary.txt
    call setline(1, 'edited')
    let s:undo = undofile(expand('%:p'))
    call writefile(['not an undo file'], s:undo)
    UndoWipe
    call assert_equal(['edited'], getline(1, '$'))
    call assert_equal(['not an undo file'], readfile(s:undo))
    execute 'wundo! ' . fnameescape(s:undo)
    setlocal nomodifiable
    try
        UndoWipe
        call assert_report('UndoWipe accepted a non-modifiable buffer')
    catch /UndoWipe: buffer is not modifiable$/
    endtry
    call assert_true(filereadable(s:undo))
    setlocal modifiable
    UndoWipe
    call assert_equal('', getftype(s:undo))

    " Clean buffer must stay nomodified after :UndoWipe.
    edit! ordinary.txt
    call assert_false(&modified)
    UndoWipe
    call assert_false(&modified)
finally
    execute 'cd ' . fnameescape(s:cwd)
    call delete(s:tmp, 'rf')
endtry
if !empty(v:errors)
    for s:error in v:errors
        echomsg s:error
    endfor
    cquit
endif
qa!
