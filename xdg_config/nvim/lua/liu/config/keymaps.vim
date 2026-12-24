" save/quit {{{
nnoremap <c-q> <cmd>quit<CR>
nnoremap <leader>q <cmd>quit<CR>
nnoremap <leader>Q <cmd>qall!<CR>

nnoremap <leader>w <cmd>write<cr>
nnoremap <leader>W <cmd>wall<cr>

for s:c in ['W', 'Q', 'E']
  execute printf("cabbr <expr> %s (getcmdtype() is# ':' && getcmdline() is# '%s') ? '%s' : '%s'", s:c, s:c, tolower(s:c), s:c)
endfor
unlet s:c
" }}}
" navigation {{{
" do not need `zv` cause option `foldopen` contain search
nnoremap <expr> n 'Nn'[v:searchforward]..'zzzv'
nnoremap <expr> N 'nN'[v:searchforward]..'zzzv'

nnoremap L Lzz
nnoremap H Hzz

nnoremap <c-d> <c-d>zz
nnoremap <c-u> <c-u>zz

nnoremap <expr> j v:count == 0 ? 'gj' : 'j'
nnoremap <expr> k v:count == 0 ? 'gk' : 'k'

" location list (entry): left-hand aliases for Neovim's [l / ]l
nmap [e [l
nmap ]e ]l
nmap [E [L
nmap ]E ]L
nmap [<C-e> [<C-l>
nmap ]<C-e> ]<C-l>
" }}}
" yank/delete {{{
" :h Y-default
xnoremap Y <ESC>y$gv
" copy / delete entire file contents (to gui-clipboard if available)
nnoremap <silent> yY <Cmd>%yank +<CR>
nnoremap <silent> dD <Cmd>%delete +<CR>

" delete the selection
snoremap <bs> <C-o>"_s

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
" Format whole buffer with formatprg/formatexpr without changing cursor position
function! s:FormatBuffer() abort
  let view = winsaveview()
  keepjumps keepmarks silent normal! gggqG
  call winrestview(view)
endfunction
nnoremap <silent> gq= <Cmd>call <SID>FormatBuffer()<CR>

" press . to repeat the last change
nnoremap gs mr<Cmd>let @/ = '\V\<' . escape(expand('<cword>'), '/\') . '\>'<CR>cgn
xnoremap gs mr"sy<Cmd>let @/ = '\V' . substitute(escape(@s, '/\'), '\n', '\\n', 'g')<CR>cgn
" }}}
" tab/win/buffer {{{
" switch to alternate buffer
nnoremap z<leader> <c-^>

nnoremap <c-w>O <cmd>tabonly<cr>
nnoremap <silent> <C-w>Q :tabclose<CR>
nnoremap <silent> <C-w>z :wincmd z<Bar>cclose<Bar>lclose<CR>
nnoremap <silent> <C-w><C-z> :wincmd z<Bar>cclose<Bar>lclose<CR>

nnoremap <leader>t <cmd>tabnew <bar> tcd .<cr>
for s:i in range(1, 7)
  execute 'nnoremap <leader>' . s:i . ' ' . s:i . 'gt'
endfor
unlet s:i

nnoremap [<tab> <cmd>tabprev<cr>
nnoremap ]<tab> <cmd>tabnext<cr>
" }}}
" path {{{
" copy path[:line]
nnoremap <silent> y<leader> <Cmd>let @+ = v:count > 0 ? expand('%:.') . ':' . line('.') : expand('%:.') <Bar> echo 'copy:' @+<CR>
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
" zN: Enable folding and open all folds, or set the requested fold depth.
nnoremap <expr> zN printf('<Cmd>setlocal foldenable foldlevel=%d<CR>', v:count > 0 ? v:count - 1 : 99)
" zM: Enable folding before closing all folds (the default zM is a no-op when foldenable is off).
nnoremap zM <Cmd>setlocal foldenable foldlevel=0<CR>
" zm: If foldenable is off, open all folds first, then fold more.
nnoremap <expr> zm (!&foldenable ? 'zR' : '') . v:count1 . 'zm'
nnoremap z? <cmd>setlocal foldenable? foldlevel? foldmethod? foldexpr? foldmarker? foldtext?<cr>
" }}}
" misc {{{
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

nnoremap <leader>m <cmd>message<cr>

if has("nvim")
  nnoremap g: :lua =
  nnoremap <expr> zI "<Cmd>" .. (v:count ? "InspectTree" : "Inspect") .. "<CR>"
endif
" }}}
" split {{{
" _opt-in_ to sloppy-search https://github.com/neovim/neovim/issues/3209#issuecomment-133183790
nnoremap \e :edit **/
nnoremap \s :split **/
nnoremap \v :vsplit **/
" }}}
" search {{{
" Mark position before search
nnoremap / ms/

" Make "*" / "g*" stay on the first match (don't jump to next).
" Cursor stays put, all matches highlighted; use n/N to navigate.
nnoremap <silent> *  ms:<c-u>let @/='\V\<'.escape(expand('<cword>'), '/\').'\>'<bar>call histadd('/',@/)<bar>set hlsearch<cr>
nnoremap <silent> g* ms:<c-u>let @/='\V'.escape(expand('<cword>'), '/\')<bar>call histadd('/',@/)<bar>set hlsearch<cr>

" search current buffer or cwd (quickfix)
nnoremap \c ms:<c-u>grep  % <bar> cw<s-left><s-left><s-left><s-left>
nnoremap \C ms:<c-u>grep  <bar> cw<left><left><left><left><left>

" Hit alt-space to match multiline whitespace (avoid breaking cmdline abbr on <Space>).
cnoremap <expr> <A-Space> getcmdtype() =~ '[/?]' ? '\_s\+' : ' '

" //: "Search within visual selection".
cnoremap <expr> / (getcmdtype() =~ '[/?]' && getcmdline() == '') ? "\<C-c>\<Esc>/\\%V" : '/'
" }}}

" Command-line history: match the typed prefix like the arrow keys.
cnoremap <C-k> <Up>
cnoremap <C-j> <Down>

" vim: set foldmethod=marker:
