vim.o.mouse = ""
vim.o.exrc = true

-- UI {{{
vim.o.termguicolors = true
vim.o.title = true
vim.o.titlestring = table.concat({
	[[%{exists('$SSH_TTY')?' <'.hostname().'>':''}]],
	[[%{v:progname}]],
	[[%{fnamemodify(getcwd(),':~')}]],
}, " ")
vim.o.number = true
vim.o.relativenumber = true
vim.o.signcolumn = "yes"
vim.o.laststatus = 3
vim.o.winborder = "single"
vim.o.pumborder = "single"
vim.o.pumheight = 12
vim.o.guicursor = table.concat({
	"n-v:block",
	"o:hor50",
	"i-ci-c:ver25",
	"r-cr:hor20",
	"t:ver25",
	"a:blinkwait700-blinkoff400-blinkon250-Cursor",
}, ",")
vim.o.previewpopup = "height:20,width:100"
vim.o.cursorline = true

local ui_group = vim.api.nvim_create_augroup("liu/options_ui", { clear = true })
vim.api.nvim_create_autocmd({ "InsertEnter", "InsertLeave" }, {
	group = ui_group,
	callback = function(ev)
		if vim.bo[ev.buf].buftype ~= "" then
			return
		end
		local entering = ev.event == "InsertEnter"
		vim.wo[0][0].cursorline = not entering
		vim.wo[0][0].colorcolumn = entering and "80,120" or ""
	end,
})
vim.api.nvim_create_autocmd("CmdwinEnter", {
	group = ui_group,
	command = "setlocal foldcolumn=0 nonumber norelativenumber signcolumn=no",
})
vim.api.nvim_create_autocmd("FileType", {
	group = ui_group,
	command = "setlocal formatoptions-=c formatoptions-=o",
})
-- }}}

-- Folding {{{
vim.o.foldcolumn = "auto:1"
vim.o.foldlevelstart = 99
vim.o.foldenable = false
vim.o.foldtext = ""
vim.opt.foldopen:append("insert")
-- }}}

-- Editing, Wrap & Search {{{
vim.o.wrap = false
vim.o.whichwrap = "b,s,<,>,h,l"
vim.o.expandtab = true
vim.o.tabstop = 4
vim.o.shiftwidth = 0
vim.o.showmatch = true
vim.o.matchtime = 3
vim.o.matchpairs = vim.o.matchpairs .. ",<:>"
vim.o.ignorecase = true
vim.o.smartcase = true
vim.o.timeoutlen = 300
vim.o.updatetime = 3000
-- }}}

-- Diff {{{
vim.opt.diffopt:remove({ "inline:char", "linematch:40" })
vim.opt.diffopt:append({ "algorithm:histogram", "inline:word", "linematch:60" })
vim.opt.fillchars:append({ diff = "╱" })
-- }}}

-- Window, Completion & Navigation {{{
vim.o.splitkeep = "screen"
vim.o.tabclose = "uselast"
vim.o.switchbuf = "useopen,uselast"
vim.o.completeopt = "menuone,noselect,fuzzy"
vim.o.wildmode = "longest:full,full"
vim.opt.wildignore:append({ ".git", "*.o" })
vim.opt.wildoptions:append("fuzzy")
-- DWIM 'includeexpr': make gf work on git diff prefixes ("a/…", "b/…").
vim.o.includeexpr = "substitute(v:fname,'^[ab]/','','')"
vim.opt.jumpoptions:append("view")
-- }}}

-- Persistence {{{
vim.o.swapfile = false
vim.o.undofile = true
vim.o.shada = "rfugitive:,rterm:,rhealth:," .. vim.o.shada
vim.opt.sessionoptions:remove({ "buffers", "folds" })
vim.opt.sessionoptions:append("globals")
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

-- Disable unused providers and built-in plugins
vim.g.loaded_ruby_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_node_provider = 0
vim.g.loaded_python3_provider = 0
vim.g.loaded_netrwPlugin = 1
vim.g.did_install_default_menus = 1 -- avoid menu.vim

-- :h terminal-debugger
vim.g.termdebug_config = {
	wide = 1,
	sign = "",
	map_minus = 0,
	map_plus = 0,
}

-- Language specific
vim.g.rst_fold_enabled = 1 -- treesitter does not support rst fold
vim.g.ftplugin_sql_omni_key = "<leader>S"

-- vim: set foldmethod=marker:
