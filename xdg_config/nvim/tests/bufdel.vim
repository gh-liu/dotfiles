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

    " A winfixbuf split must prevent partial window switches on :BufDelete.
    if exists('+winfixbuf')
        vsplit
        let s:fix_wins = win_findbuf(s:b1)
        call assert_equal(2, len(s:fix_wins))
        call setwinvar(s:fix_wins[1], '&winfixbuf', 1)
        messages clear
        BufDelete
        call assert_match('E1513', execute('messages'))
        call assert_equal(1, buflisted(s:b1))
        call assert_equal(s:fix_wins, win_findbuf(s:b1))
        " :BufDelete! still overrides winfixbuf without closing splits.
        BufDelete!
        call assert_equal(0, buflisted(s:b1))
        call assert_equal(2, winnr('$'))
        only!
        execute 'edit ' . fnameescape(s:f1)
        let s:b1 = bufnr(s:f1)
    endif

    " Deleting a buffer open in two splits keeps both windows.
    vsplit
    call assert_equal(2, winnr('$'))
    call feedkeys("d ", 'tx')
    call assert_equal(0, buflisted(s:b1))
    call assert_equal(2, winnr('$'))
    only!

    " Refusing to delete a running terminal must leave all its windows intact.
    if has('nvim') || has('terminal')
        set hidden
        if has('nvim')
            terminal /bin/sh -c 'read -r line'
        else
            call term_start(['/bin/sh', '-c', 'read -r line'], {'curwin': 1})
        endif
        let s:term = bufnr('%')
        call assert_equal('terminal', &buftype)
        vsplit
        let s:wins = win_findbuf(s:term)
        call assert_equal(2, len(s:wins))
        messages clear
        BufDelete
        call assert_match('Terminal job is still running', execute('messages'))
        call assert_equal(s:term, bufnr('%'))
        call assert_equal(s:wins, win_findbuf(s:term))

        " The bang still kills and removes the terminal without closing splits.
        BufDelete!
        call assert_equal(0, buflisted(s:term))
        call assert_equal([], win_findbuf(s:term))
        call assert_equal(2, winnr('$'))
    endif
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
