-- Plugin declarations and standard configurations (https://echasnovski.com/blog/2026-03-13-a-guide-to-vim-pack).
-- Deep plugin-specific extensions live in after/plugin/ (e.g. fudiff.vim, fustash.vim, mini_files.lua).

local api = vim.api
local function augroup(name)
	return api.nvim_create_augroup("liu/" .. name, { clear = true })
end

--====== treesitter {{{
-- Kept first so PackChanged is registered before the first vim.pack.add() (see :h vim.pack-events).
local aug_treesitter = augroup("treesitter")
api.nvim_create_autocmd("PackChanged", {
	group = aug_treesitter,
	callback = function(ev)
		if ev.data.spec.name ~= "nvim-treesitter" or (ev.data.kind ~= "install" and ev.data.kind ~= "update") then
			return
		end
		if not ev.data.active then
			vim.cmd.packadd("nvim-treesitter")
		end
		vim.cmd("TSUpdate")
	end,
})

vim.pack.add({ "https://github.com/nvim-treesitter/nvim-treesitter" })
-- treesitter FileType setup {{{
local ts_cache_fts, ts_available, ts_installed, ts_installing = {}, nil, nil, {}

local function to_set(list)
	local s = {}
	for _, v in ipairs(list) do
		s[v] = true
	end
	return s
end

local function compute_ts_caps(lang)
	return {
		fold = vim.treesitter.query.get(lang, "folds") ~= nil,
		indent = vim.treesitter.query.get(lang, "indents") ~= nil,
	}
end

local function attach_ts(buf, caps)
	if not api.nvim_buf_is_valid(buf) then
		return
	end
	local ok, err = pcall(vim.treesitter.start, buf)
	if not ok then
		api.nvim_echo({ { err } }, true, { err = true })
	end
	if caps.fold then
		for _, win in ipairs(vim.fn.win_findbuf(buf)) do
			local wo = vim.wo[win][0]
			if
				not vim.wo[win].diff
				and (
					wo.foldmethod == "manual" or (wo.foldmethod == "expr" and wo.foldexpr == "v:lua.vim.lsp.foldexpr()")
				)
			then
				wo.foldmethod, wo.foldexpr, wo.foldtext = "expr", "v:lua.vim.treesitter.foldexpr()", ""
			end
		end
	end
	if caps.indent then
		vim.bo[buf].indentexpr = "v:lua.require('nvim-treesitter').indentexpr()"
	end
end

api.nvim_create_autocmd("FileType", {
	group = aug_treesitter,
	callback = function(event)
		local ft = event.match
		local caps = ts_cache_fts[ft]
		if not caps then
			local lang = vim.treesitter.language.get_lang(ft)
			if not lang then
				return
			end
			ts_available = ts_available or to_set(require("nvim-treesitter").get_available())
			if not ts_available[lang] then
				return
			end
			ts_installed = ts_installed or to_set(require("nvim-treesitter").get_installed())
			if not ts_installed[lang] then
				local pending = ts_installing[lang]
				if pending then
					pending[event.buf] = ft
					return
				end
				pending = { [event.buf] = ft }
				ts_installing[lang] = pending
				local task = require("nvim-treesitter").install(lang, {})
				if not (task and task.await) then
					ts_installing[lang] = nil
					return
				end
				task:await(vim.schedule_wrap(function(err)
					ts_installing[lang], ts_installed = nil, nil
					if err then
						return
					end
					local installed_caps = compute_ts_caps(lang)
					for buf, pft in pairs(pending) do
						ts_cache_fts[pft] = installed_caps
						if api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == pft then
							attach_ts(buf, installed_caps)
						end
					end
				end))
				return
			end
			caps = compute_ts_caps(lang)
			ts_cache_fts[ft] = caps
		end
		attach_ts(event.buf, caps)
	end,
})
-- }}}

vim.pack.add({ "https://github.com/nvim-treesitter/nvim-treesitter-context" }, { load = function() end })
api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
	group = augroup("ts_context"),
	once = true,
	callback = function()
		vim.cmd.packadd("nvim-treesitter-context")
		require("treesitter-context").setup({
			multiwindow = true,
			max_lines = 1,
			min_window_height = 0,
			line_numbers = true,
			trim_scope = "outer",
			mode = "topline",
		})
		api.nvim_set_hl(0, "TreesitterContextBottom", { link = "Underlined", default = true })
	end,
})
-- }}}

--====== mini.nvim {{{
vim.pack.add({ "https://github.com/nvim-mini/mini.nvim" })

package.preload["nvim-web-devicons"] = function()
	require("mini.icons").mock_nvim_web_devicons()
	return package.loaded["nvim-web-devicons"]
end

require("mini.hipatterns").setup({})
require("mini.pairs").setup({ modes = { insert = true, command = true, terminal = false } })

-- mini.ai {{{
-- Disable Neovim's built-in LSP selectionRange `in`/`an` before mini.ai registers its own.
for _, lhs in ipairs({ "in", "an" }) do
	for _, mode in ipairs({ "x", "o" }) do
		if vim.fn.maparg(lhs, mode) ~= "" then
			vim.keymap.del(mode, lhs)
		end
	end
end

do
	local ai_gen = require("mini.ai").gen_spec
	local ai_ts = ai_gen.treesitter
	require("mini.ai").setup({
		silent = true,
		search_method = "cover",
		n_lines = 300,
		custom_textobjects = {
			o = ai_ts({
				a = { "@block.outer", "@conditional.outer", "@loop.outer" },
				i = { "@block.inner", "@conditional.inner", "@loop.inner" },
			}),
			f = ai_ts({ a = "@function.outer", i = "@function.inner" }, {}),
			c = ai_ts({ a = "@class.outer", i = "@class.inner" }, {}),
			["="] = ai_ts({ a = "@assignment.outer", i = "@assignment.inner" }, {}),
			l = ai_ts({ a = "@assignment.lhs", i = "@assignment.lhs" }, {}),
			r = ai_ts({ a = "@assignment.rhs", i = "@assignment.rhs" }, {}),
			u = ai_gen.function_call(),
		},
		mappings = { goto_left = "", goto_right = "" },
	})
end
-- }}}

-- mini.surround {{{
require("mini.surround").setup({
	mappings = {
		add = "ys",
		delete = "ds",
		replace = "cs",
		find = "",
		find_left = "",
		highlight = "",
		update_n_lines = "",
		suffix_last = "l",
		suffix_next = "n",
	},
	custom_textobjects = {
		f = require("mini.surround").gen_spec.input.treesitter({ outer = "@call.outer", inner = "@call.inner" }),
	},
	n_lines = 300,
	search_method = "cover",
})
vim.keymap.set("n", "yS", "ys$", { remap = true })
vim.keymap.set("n", "yss", "ys_", { remap = true })
-- }}}

require("mini.operators").setup({
	replace = { prefix = "dr", reindent_linewise = true },
	exchange = { prefix = "cx", reindent_linewise = true },
	evaluate = { prefix = "g=" },
	multiply = { prefix = "" },
	sort = { prefix = "" },
})
vim.keymap.set("n", "dR", "dr$", { remap = true })
vim.keymap.set("n", "cX", "cx$", { remap = true })

require("mini.move").setup({})
require("mini.align").setup({ mappings = { start = "gl", start_with_preview = "gL" } })
require("mini.diff").setup({
	view = {
		style = "sign",
		signs = { add = "▒", change = "▒", delete = "▒" },
		priority = vim.hl.priorities.user - 1,
	},
	delay = { text_change = 200 },
	mappings = {
		textobject = "ah",
		goto_first = "",
		goto_prev = "",
		goto_next = "",
		goto_last = "",
	},
	options = { algorithm = "histogram", indent_heuristic = true, linematch = 60 },
})
for lhs, dir in pairs({ ["[c"] = "prev", ["]c"] = "next" }) do
	vim.keymap.set({ "n", "x" }, lhs, function()
		if vim.wo.diff then
			return lhs
		end
		return ("<Cmd>lua if MiniDiff.get_buf_data(0) then MiniDiff.goto_hunk(%q) end<CR>"):format(dir)
	end, { expr = true, desc = "Diff change or " .. dir .. " hunk" })
end
for lhs, dir in pairs({ ["[C"] = "first", ["]C"] = "last" }) do
	vim.keymap.set({ "n", "x" }, lhs, function()
		if not vim.wo.diff and MiniDiff.get_buf_data(0) then
			MiniDiff.goto_hunk(dir)
		end
	end, { desc = dir:gsub("^%l", string.upper) .. " hunk" })
end

do
	local mk = require("mini.keymap")
	mk.map_combo({ "i", "x", "s" }, "jk", "<BS><BS><Esc>")
	-- Unified <Tab>/<S-Tab> multistep (blink.cmp -> vim.snippet -> built-in pmenu).
	mk.map_multistep({ "i", "s" }, "<Tab>", { "blink_next", "vimsnippet_next", "pmenu_next" })
	mk.map_multistep({ "i", "s" }, "<S-Tab>", { "blink_prev", "vimsnippet_prev", "pmenu_prev" })
end

-- }}}

--====== git (vim-fugitive) {{{
-- Review workflow (list handling and peer selection live in after/plugin/fudiff.vim).
--
-- 1. `Us` without a count writes to a location list; any count, e.g. `1Us<CR>`, writes to quickfix.
--    In a file window, that gives `Us<CR>` (unstaged), `Us --cached<CR>` (staged), or `Us HEAD<CR>` (all changes against HEAD).
--    The same rule holds in commit/blob/tag buffers and log lists, where `Us` also infers the commit range.
--    A quickfix window has no location list of its own, so `Us` there always writes to quickfix.
-- 2. List mappings do not jump to the first result. Select an entry, or use
--    `:lfirst` (location list) / `:cfirst` (quickfix). `cf` / `cF` filter in/out and `[f` / `]f` switch list history.
-- 3. `Ud` opens the diff. Use `]c` / `[c` for hunks, then `Uq` to close.
--    Move to the next entry with `]l` (also `]e`) or `]q`, then use `@:` / `Ud` again.
--    Ud checks each list's current entry for this buffer. Choose between different comparisons;
--    identical matches prefer the location list. With no peer, confirm the prefilled native diff.
--    Progress follows the current entry matching the actual diff, location list before quickfix.
--    In diff mode `Ud` refreshes alignment; `[count]Ud` instead prefills `@~count`.
--
-- Review commits and PRs:
-- - Single commit: `Us<CR>` in a commit/blob/tag buffer or on a log entry. Use `za` in the commit buffer for its inline patch.
-- - Whole PR without checkout: fetch, then `1Us origin/master...origin/feat<CR>` (three dots compare against the merge base, quickfix).
-- - Per-commit review: `1Ul origin/master..origin/feat<CR>` lists PR commits. Select one or a Visual range, then `Us<CR>`.
--   Related commits include the oldest selected commit's changes; diverged commits compare the endpoints in selection order.
--   With `Us`, `[f` returns to the input commits in the same list. From a location list,
--   `1Us` sends changes to quickfix and leaves the commit list active in its own stack.
-- - Re-review: `1Us <last_sha>..origin/feat<CR>` for new commits, or `:G range-diff origin/master...<old> origin/master...origin/feat` after a rebase.
--
-- Other entry points:
-- - Log: `Ul` / Visual `Ul` -> location list; any Normal-mode count -> quickfix (e.g. `1Ul` + `-S` / `-G`). `Ug` opens the graph.
--   `Ul` prefills `:Gllog!` with no arguments. Add `-- %` or `-n N` as needed. Use `:0Gllog!` for file history with diff peers.
-- - Conflicts: `Ux<CR>` -> quickfix, then select a file and press `Ud`. Choose the native conflict
--   if another comparison is available, then confirm with Enter.
-- - Stashes: `Uz` -> location list, `1Uz` / `czl` in Fugitive status -> quickfix; select a stash entry -> `Us<CR>`.
--
-- Native Fugitive: `>REV` opens the current file at REV. `:Gvdiffsplit!` keeps focus and defaults to parent(s), HEAD, index, or a three-way diff.
-- `:Gvdiffsplit! {rev}` uses the current file path. `:Git blame %` blames the current file; in blame, `~` reblames at the parent, and `CTRL-o` / `CTRL-i` navigate the jumps.
vim.pack.add({
	"https://github.com/tpope/vim-fugitive",
	"https://github.com/tpope/vim-rhubarb",
	"https://github.com/shumphrey/fugitive-gitlab.vim",
})
vim.cmd([[
function! s:ToggleStatus() abort
  for win in gettabinfo(tabpagenr())[0].windows
    let buf = winbufnr(win)
    if getbufvar(buf, 'fugitive_type', '') ==# 'index'
      execute 'bwipeout! ' . buf
      return
    endif
  endfor
  keepalt Git
endfunction
nnoremap <silent> g<Space> <Cmd>call <SID>ToggleStatus()<CR>

function! s:UndoBufferMaps(maps) abort
  let undo = join(map(copy(a:maps), {_, m -> "execute 'silent! " . m[0] . 'unmap <buffer> ' . m[2:] . "'"}), ' | ')
  let b:undo_ftplugin = exists('b:undo_ftplugin') ? b:undo_ftplugin . ' | ' . undo : undo
endfunction

augroup liu_fugitive
  autocmd!
  autocmd FileType fugitive nmap <silent><buffer><nowait> gq :<C-U>execute winnr('$') != 1 ? 'quit' : tabpagenr('$') != 1 ? 'bprevious' : 'bdelete'<CR>
  autocmd FileType fugitive nnoremap <buffer> cob :<C-U>Git checkout -b<space>
	\| nnoremap <buffer> crt :<C-U>Git reset @~<C-R>=v:count1<CR><CR>
	\| nnoremap <buffer> crT :<C-U>Git reset --hard @~<C-R>=v:count1<CR><CR>
	\| nnoremap <buffer> gaa :<C-U>Git absorb<space>
	\| nnoremap <buffer> gar :<C-U>Git absorb --and-rebase<space>
	\| nnoremap <expr><buffer> cc ':<C-U>Git commit'.(v:count ? ' --no-verify' : '').'<CR>'
	\| nnoremap <expr><buffer> ca ':<C-U>Git commit'.(v:count ? ' --no-verify' : '').' --amend <CR>'
	\| silent! unmap <buffer> U
	\| nnoremap <buffer><expr> Uc '@_:G commit '.(v:count ? '--no-verify' : '')..
	\   ' --edit -m '.shellescape(get(FugitiveExecute(['log', '-1', '--format=%s']).stdout, 0, '')).'<cr>'
  autocmd FileType fugitive,fugitiveblame nmap <silent><buffer><nowait> q gq
  autocmd FileType fugitive,git setlocal foldmethod=syntax
  autocmd FileType git if get(b:, 'fugitive_type', '') ==# 'commit' | setlocal foldlevel=0 | endif
  autocmd User FugitiveIndex,FugitiveObject,FugitiveStageBlob setlocal winhighlight=StatusLine:StatusLineFugitive
  autocmd VimLeavePre * for s:b in filter(range(1, bufnr('$')), 'getbufvar(v:val, "fugitive_type", "") ==# "index"') | execute 'bwipe!' s:b | endfor
  autocmd VimEnter * if &diff | exe 'windo set foldmethod=manual' | endif
  autocmd FileType qf nmap <buffer> Us <Plug>(fudifftool-from-list)
	\| xmap <buffer> Us <Plug>(fudifftool-from-list)
	\| xmap <buffer> US Us
	\| call <SID>UndoBufferMaps(['n:Us', 'x:Us', 'x:US'])
  autocmd User FugitiveCommit,FugitiveBlob,FugitiveTag nmap <buffer> Us <Plug>(fudifftool-from-object)
augroup END

let g:fugitive_summary_format = '%as %<(10,trunc)%an %s%d'

" Diff, review, history, blame, file & commit mappings
nmap <expr> Ud v:count
      \ ? ':<C-U>Gvdiffsplit! @~' . v:count
      \ : !empty(maparg('<lt>Plug>(fudiff-peer)', 'n')) ? "\<Plug>(fudiff-peer)"
      \ : &diff ? '<Cmd>diffupdate<Bar>echo "diff updated"<CR>' : ':<C-U>Gvdiffsplit! '
nnoremap <silent> Uq <cmd>call fugitive#DiffClose()<cr>
nnoremap <expr> Us ':<C-U>' . (v:count ? '' : '0') . 'Git! difftool --name-status '
nnoremap Ux :<C-U>G! mergetool --name-status<Space>
nnoremap <expr> Ul v:count ? ':<C-U>Gclog! ' : ':<C-U>Gllog! '
xnoremap Ul :Gllog!<cr>
nnoremap <expr> Ug ':<C-U>G log --graph --pretty="%h%d %s  %aN (%cr)" --date=relative -n ' . (v:count ? v:count : 200) . ' '
nnoremap Um :<C-U>G log --pretty="%h%d %s  %aN (%cr)" --date=relative -L :<C-r><C-w>:<C-r>=fnameescape(empty(FugitivePath(@%, '', resolve(FugitiveGitDir()))) ? expand('%') : FugitivePath(@%, '', resolve(FugitiveGitDir())))<cr>
nnoremap <expr> Ub v:count == 1
      \ ? '<Cmd>.,G blame<Bar>call feedkeys("\<lt>CR>")<CR>'
      \ : '<Cmd>G blame' . (v:count ? ' --ignore-revs-file ""' : '') . '<CR>'
xnoremap Ub :G blame<cr>
nnoremap <silent> Uw <cmd>Gwrite<cr>
nnoremap <silent> Ue :<C-U>Gedit<cr>
nnoremap <expr> Ur '@_<cmd>Gread'.(v:count?(' @'.repeat('^',v:count).':%'):'').'<cr>'
function! s:CommitField(fmt) abort
  return get(FugitiveExecute(['log', '-1', '--format=' . a:fmt, '--', FugitivePath()]).stdout, 0, '')
endfunction
nnoremap <expr> Uc '@_:G commit '.(v:count ? '--no-verify' : '')..' --edit -m '.shellescape(<SID>CommitField('%s')).'<cr>'
nnoremap Uf :<C-U>G commit --fixup=<C-R>=<SID>CommitField('%h')<CR>
nmap <expr> Uz v:count ? "\<Plug>(fustash-clist)" : "\<Plug>(fustash-llist)"
" Uppercase aliases guard stray Shift
for s:k in split('d q s x l g m b w e r c f z')
  execute 'nmap U' . toupper(s:k) . ' U' . s:k
endfor
for s:k in ['l', 'b']
  execute 'xmap U' . toupper(s:k) . ' U' . s:k
endfor
unlet s:k
]])
-- }}}

--====== ui (vim-flagship) {{{
vim.pack.add({ "https://github.com/tpope/vim-flagship" })
vim.o.showtabline = 2
-- Neovim >= 0.12 sets a non-empty default statusline (neovim/neovim#33036).
if #vim.o.statusline > 0 then
	vim.o.statusline = "%!flagship#statusline()"
end
vim.g.flagship_skip, vim.g.tabprefix = "", ""

local aug_flagship = augroup("flagship")
api.nvim_create_autocmd("DiagnosticChanged", {
	group = aug_flagship,
	callback = function(ev)
		if api.nvim_buf_is_valid(ev.buf) then
			vim.b[ev.buf].flagship_diag = api.nvim_eval_statusline(vim.diagnostic.status(ev.buf), {}).str or ""
		end
	end,
})
api.nvim_create_autocmd({ "LspAttach", "LspDetach" }, {
	group = aug_flagship,
	callback = function(ev)
		if not api.nvim_buf_is_valid(ev.buf) then
			return
		end
		local detached, names = ev.event == "LspDetach" and ev.data.client_id or nil, {}
		for _, client in ipairs(vim.lsp.get_clients({ bufnr = ev.buf })) do
			if client.id ~= detached then
				names[#names + 1] = client.name
			end
		end
		vim.b[ev.buf].flagship_lsp = table.concat(names, ",")
	end,
})
vim.cmd([[
augroup liu_flagship
  autocmd!
  autocmd User Flags call Hoist("global", {"hl": "Title"}, {-> getwininfo()->filter({_, win -> win.tabnr == tabpagenr() && win.quickfix})->map({_, win -> win.loclist})->sort()->uniq()->map({_, kind -> ['QF', 'LL'][kind]})->join()})
  autocmd User Flags call Hoist("buffer", 9, "%{empty(&buftype) ? flagship#surround(get(b:, 'flagship_diag', '')) : ''}")
  autocmd User Flags call Hoist("buffer", 100, "%{empty(&buftype) ? flagship#surround(get(b:, 'flagship_lsp', '')) : ''}")
  autocmd User Flags call Hoist("buffer", 999, "%{&busy > 0 ? '...' : ''}", {"hl": "StatusLineBusy"})
augroup END
]])
-- }}}

--====== lsp & dap {{{
vim.pack.add({ "https://github.com/neovim/nvim-lspconfig" })

vim.pack.add({ "https://github.com/gh-liu/nvim-peek" }, { load = function() end })
do
	local peek_loaded = false
	api.nvim_create_autocmd("LspAttach", {
		group = augroup("peek"),
		callback = function(args)
			if not peek_loaded then
				peek_loaded = true
				vim.cmd.packadd("nvim-peek")
			end
			require("peek").on_attach(vim.lsp.get_client_by_id(args.data.client_id), args.buf)
			vim.keymap.set("n", "grp", function()
				require("peek").peek_definition()
			end, { buf = args.buf })
		end,
	})
end

vim.pack.add({ "https://github.com/mfussenegger/nvim-dap" }, { load = function() end })
do
	local dap_loaded = false
	local function load_dap()
		if dap_loaded then
			return
		end
		dap_loaded = true
		vim.cmd.packadd("nvim-dap")
		require("liu.dap")
	end
	api.nvim_create_autocmd(
		"CmdUndefined",
		{ group = augroup("dap"), pattern = "Dap*", once = true, callback = load_dap }
	)
	for _, plug in ipairs({ "<Plug>(DapHover)", "<Plug>(DapPreview)" }) do
		vim.keymap.set("x", plug, function()
			load_dap()
			return plug
		end, { expr = true })
	end
end
-- }}}

--====== cmp (blink.cmp) {{{
vim.pack.add({
	"https://github.com/rafamadriz/friendly-snippets",
	"https://github.com/saghen/blink.lib",
	{ src = "https://github.com/saghen/blink.cmp", version = "main" },
}, { load = function() end })
api.nvim_create_autocmd("InsertEnter", {
	group = augroup("blink_cmp"),
	once = true,
	callback = function()
		for _, p in ipairs({ "friendly-snippets", "blink.lib", "blink.cmp" }) do
			vim.cmd.packadd(p)
		end
		local cmp = require("blink.cmp")
		if not cmp.library_available() and vim.fn.executable("cargo") == 1 then
			cmp.build():on_resolve(vim.schedule_wrap(function()
				vim.notify("Blink Rust matcher built; restart Neovim to use it", vim.log.levels.INFO)
			end))
		end
		local float_opts = {
			border = vim.o.winborder,
			winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:Visual,Search:None",
		}
		cmp.setup({
			enabled = function()
				return vim.bo.buftype ~= "prompt" and vim.b.completion ~= false
			end,
			keymap = {
				["<C-e>"] = { "hide", "fallback" },
				["<C-y>"] = { "accept", "fallback" },
				["<CR>"] = { "select_and_accept", "fallback" },
				-- Owned by mini.keymap multistep above (blink -> vim.snippet -> pmenu).
				["<Tab>"] = false,
				["<S-Tab>"] = false,
				["<C-p>"] = { "select_prev", "fallback" },
				["<C-n>"] = { "select_next", "fallback" },
				["<C-l>"] = { "snippet_forward", "fallback" },
				["<C-h>"] = { "snippet_backward", "fallback" },
				["<PageUp>"] = { "scroll_documentation_up", "fallback" },
				["<PageDown>"] = { "scroll_documentation_down", "fallback" },
			},
			completion = {
				accept = { auto_brackets = { enabled = true } },
				menu = vim.tbl_extend("force", float_opts, {
					draw = {
						treesitter = { "lsp" },
						columns = {
							{ "kind_icon", "label", gap = 1 },
							{ "label_description", gap = 1 },
							{ "source_name", gap = 1 },
						},
						components = {
							label_description = { width = { max = 18 } },
							source_name = {
								text = function(ctx)
									return ("[%s]"):format(ctx.item.source_name:sub(1, 3))
								end,
								highlight = "Comment",
							},
							kind_icon = {
								text = function(ctx)
									return (require("mini.icons").get("lsp", ctx.kind))
								end,
								highlight = function(ctx)
									return select(2, require("mini.icons").get("lsp", ctx.kind))
								end,
							},
						},
					},
				}),
				documentation = { auto_show = true, auto_show_delay_ms = 400, window = float_opts },
			},
			signature = { enabled = true, window = float_opts },
			sources = {
				default = function()
					local s = vim.b.blink_cmp_sources
					return type(s) == "table" and s
						or (type(s) == "string" and vim.split(s, ",") or { "lsp", "path", "snippets", "buffer" })
				end,
				providers = { path = { opts = { get_cwd = vim.fn.getcwd } } },
			},
			cmdline = { enabled = false },
			term = { enabled = false },
			fuzzy = { implementation = "prefer_rust_with_warning" },
		})
	end,
})
-- }}}

--====== lint & format {{{
vim.pack.add({ "https://github.com/mfussenegger/nvim-lint" }, { load = function() end })
do
	local linters_by_ft = { javascript = { "oxlint" }, typescript = { "oxlint" } }
	local aug_lint, lint_loaded = augroup("lint"), false
	local function run_lint(ev)
		local buf = ev.buf
		if
			not api.nvim_buf_is_valid(buf)
			or vim.bo[buf].buftype ~= ""
			or vim.b[buf].fugitive_type
			or vim.startswith(api.nvim_buf_get_name(buf), "fugitive://")
			or not linters_by_ft[vim.bo[buf].filetype]
		then
			return
		end
		if not lint_loaded then
			lint_loaded = true
			vim.cmd.packadd("nvim-lint")
			require("lint").linters_by_ft = linters_by_ft
		end
		api.nvim_buf_call(buf, function()
			require("lint").try_lint()
		end)
	end
	api.nvim_create_autocmd(
		"FileType",
		{ group = aug_lint, pattern = vim.tbl_keys(linters_by_ft), callback = run_lint }
	)
	api.nvim_create_autocmd("BufWritePost", { group = aug_lint, callback = run_lint })
end

vim.pack.add({ "https://github.com/stevearc/conform.nvim" }, { load = function() end })
do
	local conform_loaded = false
	local function load_conform()
		if conform_loaded then
			return
		end
		conform_loaded = true
		vim.cmd.packadd("conform.nvim")
		require("conform").setup({
	formatters_by_ft = {
		go = { "gofumpt", "gofmt", stop_after_first = true },
		lua = { "stylua" },
		rust = { "rustfmt" },
		zig = { "zigfmt" },
		python = { "ruff_format" },
		javascript = { "oxfmt" },
		typescript = { "oxfmt" },
		markdown = { "injected" },
		json = { "jq" },
		yaml = { "yamlfmt" },
		toml = { "tombi" },
		proto = { "buf" },
		sh = { "shfmt" },
		zsh = { "shfmt" },
		just = { "just" },
		query = { "format-queries" },
	},
	default_format_opts = { lsp_format = "fallback" },
	format_on_save = function(bufnr)
		if vim.g.disable_autoformat or vim.b[bufnr].disable_autoformat then
			return
		end
		if #vim.lsp.get_clients({ bufnr = bufnr }) > 0 then
			require("liu.lsp.tools.organizeimports").run(bufnr)
		end
		return { timeout_ms = 500 }
	end,
		})
	end
	api.nvim_create_autocmd("UIEnter", {
		group = augroup("conform"),
		once = true,
		callback = vim.schedule_wrap(load_conform),
	})
	api.nvim_create_user_command("FormatToggle", function(opts)
		local scope = opts.bang and vim.g or vim.b
		scope.disable_autoformat = not scope.disable_autoformat
		vim.notify(
			("Autoformat (%s): %s"):format(opts.bang and "global" or "buffer", scope.disable_autoformat and "off" or "on")
		)
	end, { bang = true, desc = "Toggle autoformat-on-save (buffer, or global with !)" })
	vim.keymap.set("n", "<leader>=", function()
		load_conform()
		require("conform").format()
	end)
	vim.o.formatexpr = "v:lua.require'conform'.formatexpr()"
end
-- }}}

--====== textobj, operator & motion {{{
-- Provides textobjects.scm queries for mini.ai / mini.surround.
vim.pack.add({ "https://github.com/gh-liu/nvim-treesitter-textobjects" })

vim.pack.add({ "https://github.com/monaqa/dial.nvim" }, { load = function() end })
do
	local dial_loaded = false
	local function load_dial()
		if dial_loaded then
			return
		end
		dial_loaded = true
		vim.cmd.packadd("dial.nvim")
		local augend = require("dial.augend")
		local default_augends = {
			augend.integer.alias.decimal,
			augend.integer.alias.hex,
			augend.constant.alias.bool,
			augend.date.alias["%Y/%m/%d"],
			augend.constant.new({ elements = { "yes", "no" }, word = true, cyclic = true }),
		}
		local cfg = require("dial.config").augends
		cfg:register_group({ default = default_augends })
		cfg:on_filetype({ python = vim.list_extend({ augend.constant.alias.Bool }, default_augends) })
	end
	for lhs, op in pairs({
		["<C-a>"] = "increment",
		["<C-x>"] = "decrement",
		["g<C-a>"] = "g-increment",
		["g<C-x>"] = "g-decrement",
	}) do
		vim.keymap.set({ "n", "x" }, lhs, function()
			load_dial()
			return "<Plug>(dial-" .. op .. ")"
		end, { expr = true, remap = true })
	end
end

vim.pack.add({ "https://github.com/wansmer/treesj" }, { load = function() end })
do
	local treesj_loaded = false
	local function load_treesj()
		if treesj_loaded then
			return
		end
		treesj_loaded = true
		vim.cmd.packadd("treesj")
		require("treesj").setup({ use_default_keymaps = false, max_join_length = 300 })
	end
	vim.keymap.set("n", "gJ", function()
		load_treesj()
		require("treesj").join()
	end)
	vim.keymap.set("n", "gS", function()
		load_treesj()
		require("treesj").split()
	end)
end

vim.pack.add({ "https://github.com/tpope/vim-repeat" })

vim.g["sneak#s_next"] = 0 -- `;`/`,` repeat the motion, `s` waits for a new pair
vim.pack.add({ "https://github.com/justinmk/vim-sneak" })
-- Restore sneak's `z`/`Z` operator mappings skipped due to Neovim's `zI`/`z?`,
-- and keep highlights linked to colors/nord.lua across reloads.
vim.cmd([[
omap z <Plug>Sneak_s
omap Z <Plug>Sneak_S
hi! link Sneak Search
hi! link SneakCurrent CurSearch
hi! link SneakScope Visual
augroup liu_sneak
  autocmd!
  autocmd ColorScheme * hi! link Sneak Search | hi! link SneakCurrent CurSearch | hi! link SneakScope Visual
augroup END
]])
-- Sneak highlights use matchadd() rather than hlsearch, so <C-l> does not clear
-- them; intercept <C-l> via vim.on_key to cancel sneak without shadowing the
-- default <C-l> mapping.
vim.on_key(function(_, typed)
	if
		typed ~= ""
		and vim.api.nvim_get_mode().mode == "n"
		and vim.fn.keytrans(typed):lower() == "<c-l>"
		and vim.fn["sneak#is_sneaking"]() == 1
	then
		vim.fn["sneak#cancel"]()
	end
end, vim.api.nvim_create_namespace("liu_sneak_clear"))

vim.pack.add({ "https://github.com/tpope/vim-abolish" })
vim.g.abolish_save_file = vim.fn.stdpath("config") .. "/after/plugin/abolish.vim"
vim.cmd([[nmap cR <Plug>(abolish-coerce)]])
-- }}}

--====== editor & tools {{{
vim.pack.add({ "https://github.com/tpope/vim-obsession" })
vim.cmd([[
augroup liu_obsession
  autocmd!
  autocmd VimEnter * nested
        \ if !argc() && empty(bufname()) && empty(v:this_session) && !&modified |
        \   for s:path in ['Session.vim', '.git/Session.vim', '.config/Session.vim'] |
        \     if filereadable(s:path) | execute 'source' fnameescape(s:path) | break | endif |
        \   endfor |
        \ endif
augroup END
]])

vim.pack.add({ "https://github.com/tpope/vim-dispatch" })
vim.g.dispatch_handlers = { "rex", "tmux", "job", "terminal" }
vim.g.dispatch_compilers = {
	["uv run"] = "python",
	["python3"] = "python",
	["python -m pytest"] = "pytest",
	["python3 -m pytest"] = "pytest",
	["go test"] = "",
	["golangci-lint run"] = "go",
	["buf build"] = "buf_build",
}
vim.cmd([[
nmap `<bs> <cmd>AbortDispatch<cr>
augroup liu_dispatch
  autocmd!
  autocmd BufReadPost *
        \ if getline(1) =~# '^#!' |
        \   let b:dispatch = matchstr(getline(1), '#!\%(/usr/bin/env \+\%(-S \+\)\=\)\=\zs.*') . ' %:S' |
        \   let b:start = '-wait=always ' . b:dispatch |
        \ endif
  autocmd FileType python
        \ if index(getline(1, 2), '# /// script') >= 0 |
        \   let b:dispatch = 'uv run --script %:S' |
        \   let b:start = '-wait=always ' . b:dispatch |
        \ endif
augroup END
]])

vim.pack.add({
	"https://github.com/tpope/vim-sleuth",
	"https://github.com/tpope/vim-eunuch",
	"https://github.com/tpope/vim-rsi",
})

vim.g.projectionist_heuristics = {
	[".justfile"] = { [".justfile"] = { type = "just" } },
	["go.mod"] = {
		["go.mod"] = { type = "dep" },
		["*.go"] = {
			alternate = "{}_test.go",
			type = "source",
			template = [[package {file|dirname|basename}]],
			dispatch = "go run %",
		},
		["*_test.go"] = {
			alternate = "{}.go",
			type = "test",
			template = [[package {file|dirname|basename}_test]],
			dispatch = "go test -v ./{dirname}",
		},
		["cmd/*/main.go"] = {
			type = "main",
			template = "package main",
			dispatch = "go run {file|dirname}",
			make = "go build {file|dirname}",
		},
	},
	["package.json"] = {
		["*.ts"] = { type = "source", alternate = "{}.test.ts" },
		["*.test.ts"] = { type = "test", alternate = "{}.ts" },
	},
	["Cargo.toml"] = {
		["Cargo.toml"] = { type = "dep" },
		["src/*.rs"] = { type = "source", alternate = "tests/{}.rs" },
		["src/main.rs"] = { type = "main", dispatch = "cargo run", start = "cargo run" },
		["tests/*.rs"] = { type = "test", alternate = "src/{}.rs", dispatch = "cargo test {}" },
	},
	["Package.swift"] = {
		["Package.swift"] = { type = "dep" },
		["Sources/*.swift"] = { type = "source", alternate = "Tests/{}.swift" },
		["Sources/main.swift"] = { type = "main" },
		["Tests/*.swift"] = { type = "test", alternate = "Sources/{}.swift" },
	},
}
vim.pack.add({ "https://github.com/gh-liu/vim-projectionist" })
vim.cmd([[
nnoremap <leader>aa <cmd>A<cr>
nnoremap <leader>as <cmd>AS<cr>
nnoremap <leader>ac <cmd>AV<cr>
]])

vim.g.table_disable_mappings = 1
vim.pack.add({ "https://github.com/numEricL/table.vim" }, { load = function() end })
do
	local table_loaded = false
	api.nvim_create_autocmd("FileType", {
		group = augroup("table_vim"),
		pattern = "markdown",
		callback = function(ev)
			if not table_loaded then
				table_loaded = true
				vim.cmd.packadd("table.vim")
			end
			vim.keymap.set("n", "=at", ":<C-U>Table Align<CR>", { buf = ev.buf, silent = true, nowait = true })
		end,
	})
end

vim.pack.add({ "https://github.com/tpope/vim-dadbod" }, { load = function() end })
api.nvim_create_autocmd("CmdUndefined", {
	group = augroup("dadbod"),
	pattern = "DB*",
	once = true,
	callback = function()
		vim.cmd.packadd("vim-dadbod")
	end,
})
vim.cmd([[
command! -nargs=0 DBInfo if empty(get(b:, 'db', get(g:, 'db', ''))) | echo 'no db' | else | if !exists('*db#resolve') | packadd vim-dadbod | endif | echo db#url#safe_format(db#resolve(get(b:, 'db', get(g:, 'db', '')))) | endif
function! s:DadbodFlag() abort
  let l:db = get(b:, 'db', '')
  if empty(l:db) | return '' | endif
  try
    if !exists('*db#resolve') | packadd vim-dadbod | endif
    return flagship#surround(toupper(matchstr(db#resolve(l:db), '^[^:]*')))
  catch
    return ''
  endtry
endfunction
augroup liu_dadbod
  autocmd!
  execute "autocmd User Flags call Hoist('buffer', 99, '%{" . expand('<SID>') . "DadbodFlag()}')"
augroup END
]])

vim.pack.add({
	"https://github.com/gh-liu/fold_line.nvim",
	"https://github.com/gh-liu/nvim-tester",
})

vim.pack.add({ "https://github.com/chrisbra/csv.vim" }, { load = function() end })
api.nvim_create_autocmd("BufReadPre", {
	group = augroup("csv_vim"),
	pattern = { "*.csv", "*.tsv" },
	once = true,
	callback = function()
		vim.cmd.packadd("csv.vim")
	end,
})
-- }}}

--====== built-in plugins {{{
for _, p in ipairs({ "nvim.difftool", "nvim.undotree", "cfilter" }) do
	vim.cmd.packadd(p)
end
-- }}}

-- vim: set foldmethod=marker:
