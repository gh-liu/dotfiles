vim.o.mouse = ""

vim.o.exrc = true

-- UI {{{
-- =============================================================================
vim.o.termguicolors = true
vim.o.title = true
vim.o.titlestring = vim.iter({
	[[%{exists('$SSH_TTY')?' <'.hostname().'>':''}]],
	[[%{v:progname}]],
	[[%{fnamemodify(getcwd(),':~')}]],
}):join(" ")
vim.o.number = true
vim.o.relativenumber = true
vim.o.signcolumn = "yes"
vim.o.laststatus = 3
vim.o.winborder = "single"
vim.o.pumborder = "single"
vim.o.pumheight = 12
vim.o.guicursor = vim.iter({
	"n-v:block",
	"o:hor50",
	"i-ci-c:ver25",
	"r-cr:hor20",
	"t:ver25",
	"a:blinkwait700-blinkoff400-blinkon250-Cursor",
}):join(",")

vim.o.previewpopup = "height:20,width:100"

vim.o.cursorline = true
vim.cmd([[
augroup liu_options_ui
  autocmd!
  autocmd InsertEnter * if &buftype == '' | setlocal nocursorline colorcolumn=80,120 | endif
  autocmd InsertLeave * if &buftype == '' | setlocal cursorline colorcolumn= | endif
  autocmd CmdwinEnter * setlocal foldcolumn=0 nonumber norelativenumber signcolumn=no
  autocmd FileType * setlocal formatoptions-=c formatoptions-=o
augroup END
]])
-- =============================================================================
-- }}}

-- Folding {{{
-- =============================================================================
vim.o.foldcolumn = "1"
vim.o.foldlevelstart = 99
vim.o.foldenable = false
vim.o.foldtext = ""
vim.opt.foldopen:append("insert")
-- =============================================================================
-- }}}

-- Wrap {{{
-- =============================================================================
vim.o.wrap = false
vim.o.whichwrap = "b,s,<,>,h,l"
-- =============================================================================
-- }}}

-- Diff {{{
-- =============================================================================
vim.opt.diffopt:remove({ "inline:char", "linematch:40" })
vim.opt.diffopt:append({
	"algorithm:histogram",
	"inline:word",
	"linematch:60",
})
vim.opt.fillchars:append({ diff = "╱" })
-- =============================================================================
-- }}}

-- Tabbing {{{
-- =============================================================================
vim.o.expandtab = true
vim.o.tabstop = 4
vim.o.shiftwidth = 0
-- =============================================================================
-- }}}

-- Bracket match {{{
-- =============================================================================
vim.o.showmatch = true
vim.o.matchtime = 3
vim.o.matchpairs = vim.iter({
	vim.o.matchpairs,
	"<:>",
}):join(",")
-- =============================================================================
-- }}}

-- Search and Replace {{{
-- =============================================================================
vim.o.ignorecase = true -- search case insensitive
vim.o.smartcase = true  -- search matters if capital letter
-- =============================================================================
-- }}}

-- Time {{{
-- =============================================================================
vim.o.timeoutlen = 300
vim.o.updatetime = 3000
-- =============================================================================
-- }}}

-- Tab, Window, Buffer {{{
-- =============================================================================
-- SEE: https://github.com/neovim/neovim/pull/19243
vim.o.splitkeep = "screen"
vim.o.tabclose = "uselast"
vim.o.switchbuf = "useopen,uselast"
-- =============================================================================
-- }}}

-- Completion {{{
-- =============================================================================
vim.cmd([[
set completeopt=menuone,noselect,fuzzy

set wildmode=longest:full,full
set wildignore+=.git,*.o
set wildoptions+=fuzzy
]])
-- =============================================================================
-- }}}

-- Path stuff {{{
-- =============================================================================
vim.cmd([[
" DWIM 'includeexpr': make gf work on git diff prefixes ("a/…", "b/…").
set includeexpr=substitute(v:fname,'^[ab]/','','')
]])
-- =============================================================================
-- }}}

-- Jumplist {{{
-- =============================================================================
vim.cmd([[
set jumpoptions+=view
]])
-- =============================================================================
-- }}}

-- Status Persistent {{{
-- =============================================================================
vim.o.swapfile = false
vim.o.undofile = true
vim.o.shada = vim.iter({
	"rfugitive:",
	"rterm:",
	"rhealth:",
	vim.o.shada,
}):join(",")
-- =============================================================================
-- }}}

vim.api.nvim_create_autocmd("UIEnter", {
	group = vim.api.nvim_create_augroup("liu/clipboard", { clear = true }),
	once = true,
	callback = function()
		vim.schedule(function()
			vim.o.clipboard = "unnamedplus"
		end)
	end,
})

-- Disable providers we do not care about
vim.g.loaded_ruby_provider = 0    -- disable ruby support
vim.g.loaded_perl_provider = 0    -- disable perl support
vim.g.loaded_node_provider = 0    -- disable nodejs support
vim.g.loaded_python3_provider = 0 -- disable python3 support
-- builtin plugins
vim.g.loaded_netrwPlugin = 1        -- disable netrw
vim.g.did_install_default_menus = 1 -- avoid menu.vim (saves ~100ms)

-- :h terminal-debugger
vim.g.termdebug_config = {
	wide = 1,
	sign = "",
	map_minus = 0,
	map_plus = 0,
}

-- Language specific
vim.g.rst_fold_enabled = 1 -- treesitter does not support rst fold
-- $VIMRUNTIME/ftplugin/sql.vim
vim.g.ftplugin_sql_omni_key = "<leader>S"

-- vim: set foldmethod=marker:
