" save/quit {{{
noremap <c-q> <cmd>quit<CR>
noremap <leader>q <cmd>quit<CR>
noremap <leader>Q <cmd>qall!<CR>

noremap <leader>w <cmd>write<cr>
noremap <leader>W <cmd>wall<cr>

cabbr <expr> W (getcmdtype() is# ':' && getcmdline() is# 'W') ? 'w' : 'W'
cabbr <expr> Q (getcmdtype() is# ':' && getcmdline() is# 'Q') ? 'q' : 'Q'
" }}}
" navigation {{{
" do not need `zv` cause option `foldopen` contain serach
nnoremap <expr> n 'Nn'[v:searchforward]..'zzzv'
nnoremap <expr> N 'nN'[v:searchforward]..'zzzv'

nnoremap L Lzz
nnoremap H Hzz

nnoremap <c-d> <c-d>zz
nnoremap <c-u> <c-u>zz

"nnoremap g, g,zvzz
"nnoremap g; g;zvzz
"nmap g<C-o> g;
"nmap g<C-i> g,

"nnoremap gf gfzv
"nnoremap gF gFzv

nmap j gj
nmap k gk
" }}}
" yank/delete {{{
" :h Y-default
xnoremap Y <ESC>y$gv
" copy entire file contents (to gui-clipboard if available)
nnoremap <silent> yY :let b:_winview=winsaveview() <bar> exe 'keepjumps keepmarks norm ggVG"+y' <bar> call winrestview(b:_winview) <cr>

nnoremap <silent> dD :exe 'keepjumps keepmarks norm ggVG"+d' <cr>

" delete the selection
snoremap <bs>  <C-o>"_s

" keep the old content
xnoremap p P
" Paste before/after linewise. See `:h put`
nnoremap [p <Cmd>exe "iput! " . v:register<CR>
xnoremap <expr> [p "\<Esc>\<Cmd>exe 'iput! ' . " . string(v:register) . "\<CR>"
nnoremap ]p <Cmd>exe "iput "  . v:register<CR>
xnoremap <expr> ]p "\<Esc>\<Cmd>exe 'iput '  . " . string(v:register) . "\<CR>"
" }}}
" editing {{{
inoremap <c-c> <esc>
" nice block
xnoremap <expr> I (mode()=~#'[vV]'?'<C-v>^o^I':'I')
xnoremap <expr> A (mode()=~#'[vV]'?'<C-v>0o$A':'A')

nnoremap gq? <Cmd>set formatprg? formatexpr?<CR>
" Format whole buffer with formatprg without changing cursor position
nnoremap <silent> gq= :let b:_winview=winsaveview() <bar> exe 'keepjumps keepmarks norm ggVGgq' <bar> call winrestview(b:_winview) <cr>

" select last inserted text.
"nnoremap gV `[v`]

" press . to repeat the last change
nnoremap gs mr<Cmd>let @/ = '\V\<' . escape(expand('<cword>'), '/\') . '\>'<CR>cgn
xnoremap gs mr"sy<Cmd>let @/ = '\V' . substitute(escape(@s, '/\'), '\n', '\\n', 'g')<CR>cgn

" }}}
" tab/win/buffer {{{
" switch to alternate buffer
"nnoremap <bs> <c-^>
"nnoremap <leader>bb <c-^>
"nnoremap <leader><tab> <c-^>
nnoremap z<leader> <c-^>

nnoremap <c-w>O <cmd>tabonly<cr>
nnoremap <silent> <C-w>Q :tabclose<CR>
nnoremap <silent> <C-w>z :wincmd z<Bar>cclose<Bar>lclose<CR>
nnoremap <silent> <C-w><C-z> :wincmd z<Bar>cclose<Bar>lclose<CR>

nnoremap <leader>t <cmd>tabnew <bar> tcd .<cr>
nnoremap <leader>1 1gt
nnoremap <leader>2 2gt
nnoremap <leader>3 3gt
nnoremap <leader>4 4gt
nnoremap <leader>5 5gt
nnoremap <leader>6 6gt
nnoremap <leader>7 7gt

nnoremap [<tab> <cmd>tabprev<cr>
nnoremap ]<tab> <cmd>tabnext<cr>

" `bdelete` but keep window
function! s:BufDelete() abort
  if exists('*UserBufDelete')
    call UserBufDelete()
    return
  endif
  let cur = bufnr('%')
  if &modified
    echohl ErrorMsg | echomsg 'E89: No write since last change for buffer ' . cur | echohl None
    return
  endif
  let alt = bufnr('#')
  if alt > 0 && alt != cur && buflisted(alt)
    execute 'buffer ' . alt
  else
    let listed = filter(range(1, bufnr('$')), 'v:val != cur && buflisted(v:val)')
    if !empty(listed)
      bprevious
    else
      enew
    endif
  endif
  if bufexists(cur)
    execute 'bdelete ' . cur
  endif
endfunction
nnoremap <silent> d<leader> <Cmd>call <SID>BufDelete()<CR>
" }}}
" path {{{
" copy path[:line]
nnoremap <silent> y<leader> <Cmd>let @+ = v:count > 0 ? expand('%:.') . ':' . line('.') : expand('%:.') <Bar> echo 'copy:' @+<CR>
" change directory
nnoremap <silent> cdc <Cmd>execute 'lcd ' . fnameescape(expand('%:p:h'))<CR>
nnoremap cdu :lcd ..<CR>
function! s:LcdGitRoot() abort
  let start = expand('%:p:h')
  if empty(start) || !isdirectory(start)
    let start = getcwd()
  endif
  let search_path = escape(start, ' ,;') . ';'
  let git = finddir('.git', search_path)
  if empty(git)
    let git = findfile('.git', search_path)
  endif
  if empty(git)
    echohl WarningMsg | echomsg 'Not inside a Git repository' | echohl None
    return
  endif
  let root = isdirectory(git) ? fnamemodify(git, ':p:h:h') : fnamemodify(git, ':p:h')
  execute 'lcd ' . fnameescape(root)
endfunction
nnoremap <silent> cdr <Cmd>call <SID>LcdGitRoot()<CR>
nnoremap cd- :lcd -<CR>
" }}}
" datetime {{{
" print unix time at cursor as human-readable datetime. 1677604904 => '2023-02-28 09:21:45'
nnoremap g<C-T> :echo strftime('%Y-%m-%d %H:%M:%S', len(expand('<cword>')) > 10 ? str2nr(expand('<cword>')) / 1000 : str2nr(expand('<cword>')))<CR>
" insert formatted datetime (from @tpope vimrc).
inoremap <silent> <C-G><C-T> <C-R>=repeat(complete(col('.'),map(["%Y-%m-%d %H:%M:%S","%a, %d %b %Y %H:%M:%S %z","%Y %b %d","%d-%b-%y","%a %b %d %T %Z %Y","%Y%m%d"],'strftime(v:val)')+[localtime()]),0)<CR>
" }}}
" fold {{{
" zC: No count = original zC (close all); with count N = close to fold level N (2zC = close to level 2)
nnoremap <expr> zC printf('<cmd>silent! execute "normal! zC%szz"<cr>', repeat('zo', v:count1 - 1))
" zN: If count is given, set foldlevel to count; otherwise restore previous fold state
nnoremap <expr> zN v:count > 0 ? printf('<Cmd>setlocal foldenable foldlevel=%d<CR>', v:count-1) : '<Cmd>setlocal foldenable<CR>'
" zm: If foldenable is off, open all folds first, then fold more
nnoremap <expr> zm (!&foldenable ? 'zR' : '') . v:count1 . 'zm'
noremap z? <cmd> setlocal foldenable?
\ <bar> setlocal foldlevel?
\ <bar> setlocal foldmethod?
\ <bar> setlocal foldexpr?
\ <bar> setlocal foldmarker?
\ <bar> setlocal foldtext?
\ <cr>
" }}}
" misc {{{
nnoremap g: :lua =

" jump to context
nnoremap cO m'<cmd>call search('\v^[[:alpha:]$_]', 'b', 1, 100)<cr>

function! s:ToggleArg() abort
  let cur = fnamemodify(expand('%'), ':p')
  let args = map(argv(), 'fnamemodify(v:val, ":p")')
  if index(args, cur) >= 0
    argdelete %
  else
    argadd %
    argdedupe
  endif
  redrawstatus
endfunction
nnoremap <silent> yA <Cmd>call <SID>ToggleArg()<CR>

noremap <leader>m <cmd>message<cr>

if has("nvim")
	noremap <expr> zI "<Cmd>" .. (v:count ? "InspectTree" : "Inspect") .. "<CR>"
end
" }}}
" split {{{
" _opt-in_ to sloppy-search https://github.com/neovim/neovim/issues/3209#issuecomment-133183790
nnoremap \e :edit **/
nnoremap \s :split **/
nnoremap \v :vsplit **/
"nnoremap \E :e <C-R>=expand("%:p:h") . "/**" <CR>
"nnoremap \S :split <C-R>=expand("%:p:h") . "/**" <CR>
"nnoremap \V :vsplit <C-R>=expand("%:p:h") . "/**" <CR>

cabbr <expr> E (getcmdtype() is# ':' && getcmdline() is# 'E') ? 'e' : 'E'
" }}}
" search {{{
" Mark position before search
nnoremap / ms/

" Make "*" / "g*" stay on the first match (don't jump to next).
" Cursor stays put, all matches highlighted; use n/N to navigate.
nnoremap <silent> *  ms:<c-u>let @/='\V\<'.escape(expand('<cword>'), '/\').'\>'<bar>call histadd('/',@/)<bar>set hlsearch<cr>
nnoremap <silent> g* ms:<c-u>let @/='\V'.escape(expand('<cword>'), '/\')<bar>call histadd('/',@/)<bar>set hlsearch<cr>

" search current buffer and open results in loclist
"nnoremap \c   ms:<c-u>lvimgrep // % <bar> lw<s-left><s-left><s-left><s-left><right>
nnoremap \c   ms:<c-u>lgrep  % <bar> lw<s-left><s-left><s-left><s-left>

" search all files and open results in quickfix
"nnoremap \C mS:<c-u>noau vimgrep /\v\C/j **/*<s-left><left><left><left>

" Hit space to match multiline whitespace.
"cnoremap <expr> <Space> getcmdtype() =~ '[/?]' ? '\_s\+' : ' '
" fix cause abbr not expand
cnoremap <expr> <A-Space> getcmdtype() =~ '[/?]' ? '\_s\+' : ' '

" /<BS>: Inverse search (line NOT containing pattern).
"cnoremap <expr> <BS> (getcmdtype() =~ '[/?]' && getcmdline() == '') ? '\v^(()@!.)*$<Left><Left><Left><Left><Left><Left><Left>' : '<BS>'
" //: "Search within visual selection".
cnoremap <expr> / (getcmdtype() =~ '[/?]' && getcmdline() == '') ? "\<C-c>\<Esc>/\\%V" : '/'
" }}}

" Command-line history: match the typed prefix like the arrow keys.
cnoremap <C-k> <Up>
cnoremap <C-j> <Down>

" vim: set foldmethod=marker:
