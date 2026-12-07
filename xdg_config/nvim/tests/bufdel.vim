" nvim --headless -u NONE -i NONE -n -S xdg_config/nvim/tests/bufdel.vim +qa!
let mapleader = ' '
execute 'source ' . fnameescape(expand('<sfile>:p:h:h') . '/after/plugin/bufdel.vim')

let s:tmp = tempname()
call mkdir(s:tmp)
try
    let s:f1 = s:tmp . '/one.txt'
    let s:f2 = s:tmp . '/two.txt'
    call writefile(['one'], s:f1)
    call writefile(['two'], s:f2)

    execute 'edit ' . fnameescape(s:f1)
    execute 'edit ' . fnameescape(s:f2)
    let s:b1 = bufnr(s:f1)
    let s:b2 = bufnr(s:f2)

    " Modified buffer is refused with E89 and stays active.
    call setline(1, 'unsaved')
    messages clear
    call feedkeys("d ", 'tx')
    call assert_equal(s:b2, bufnr('%'))
    call assert_true(execute('messages') =~# 'E89')

    " :BufDelete! force-deletes modified buffer and switches to alternate.
    BufDelete!
    call assert_equal(0, buflisted(s:b2))
    call assert_equal(s:b1, bufnr('%'))

    " Deleting a buffer open in two splits keeps both windows.
    vsplit
    call assert_equal(2, winnr('$'))
    call feedkeys("d ", 'tx')
    call assert_equal(0, buflisted(s:b1))
    call assert_equal(2, winnr('$'))
    only!
finally
    call delete(s:tmp, 'rf')
endtry

if !empty(v:errors)
    for s:err in v:errors
        echomsg s:err
    endfor
    cquit
endif
qa!
