-- Plugin declarations and standard configurations (https://echasnovski.com/blog/2026-03-13-a-guide-to-vim-pack).
-- Deep plugin-specific extensions live in after/plugin/ (e.g. fudiff.vim, fustash.vim, mini_files_bookmarks.lua).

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
local ts_cache_fts = {}
local ts_available
local ts_installed
local ts_installing = {}

local function compute_ts_caps(lang)
	return {
		highlight = true,
		fold = vim.treesitter.query.get(lang, "folds") ~= nil,
		indent = vim.treesitter.query.get(lang, "indents") ~= nil,
	}
end

local function attach_ts(buf, caps)
	if not api.nvim_buf_is_valid(buf) then
		return
	end
	if caps.highlight then
		local ok, err = pcall(vim.treesitter.start, buf)
		if not ok then
			api.nvim_echo({ { err } }, true, { err = true })
		end
	end
	if caps.fold then
		for _, win in ipairs(vim.fn.win_findbuf(buf)) do
			if not vim.wo[win].diff then
				vim.wo[win][0].foldmethod = "expr"
				vim.wo[win][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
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
		local filetype = event.match
		local caps = ts_cache_fts[filetype]
		if not caps then
			local lang = vim.treesitter.language.get_lang(filetype)
			if not lang then
				return
			end
			if not ts_available then
				ts_available = {}
				for _, l in ipairs(require("nvim-treesitter").get_available()) do
					ts_available[l] = true
				end
			end
			if not ts_available[lang] then
				return
			end
			if not ts_installed then
				ts_installed = {}
				for _, l in ipairs(require("nvim-treesitter").get_installed()) do
					ts_installed[l] = true
				end
			end
			if not ts_installed[lang] then
				local pending = ts_installing[lang]
				if pending then
					pending[event.buf] = filetype
					return
				end
				pending = { [event.buf] = filetype }
				ts_installing[lang] = pending
				local task = require("nvim-treesitter").install(lang, {})
				if task and task.await then
					task:await(function(err)
						vim.schedule(function()
							ts_installing[lang] = nil
							ts_installed = nil
							if err then
								return
							end
							local installed_caps = compute_ts_caps(lang)
							for buf, ft in pairs(pending) do
								ts_cache_fts[ft] = installed_caps
								if api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == ft then
									attach_ts(buf, installed_caps)
								end
							end
						end)
					end)
				end
				return
			end
			caps = compute_ts_caps(lang)
			ts_cache_fts[filetype] = caps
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

-- Project-local .nvim.lua may configure vim.g.minihipatterns_highlighters.
require("mini.hipatterns").setup({})
require("mini.pairs").setup({
	modes = { insert = true, command = true, terminal = false },
})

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
do
	local surround_ts = require("mini.surround").gen_spec.input.treesitter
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
			f = surround_ts({ outer = "@call.outer", inner = "@call.inner" }),
		},
		n_lines = 300,
		search_method = "cover",
	})
	vim.keymap.set("n", "yS", "ys$", { remap = true })
	vim.keymap.set("n", "yss", "ys_", { remap = true })
end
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
require("mini.align").setup({
	mappings = { start = "gl", start_with_preview = "gL" },
})

require("mini.diff").setup({
	view = {
		style = "sign",
		signs = { add = "▒", change = "▒", delete = "▒" },
		priority = vim.hl.priorities.user - 1,
	},
	delay = { text_change = 200 },
	mappings = { textobject = "ah" },
	options = { algorithm = "histogram", indent_heuristic = true, linematch = 60 },
})

do
	local mini_keymap = require("mini.keymap")
	mini_keymap.map_combo({ "i", "x", "s" }, "jk", "<BS><BS><Esc>")
	-- Unified <Tab>/<S-Tab> multistep (blink.cmp -> vim.snippet -> built-in pmenu);
	-- blink.cmp's own <Tab>/<S-Tab> mappings are disabled below.
	mini_keymap.map_multistep({ "i", "s" }, "<Tab>", { "blink_next", "vimsnippet_next", "pmenu_next" })
	mini_keymap.map_multistep({ "i", "s" }, "<S-Tab>", { "blink_prev", "vimsnippet_prev", "pmenu_prev" })
end

-- mini.files (extensions in after/plugin/mini_files.lua & mini_files_bookmarks.lua;
-- mini.bufremove is loaded on demand inside after/plugin/mini_files.lua)
require("mini.files").setup({
	mappings = {
		go_in = "<c-l>",
		go_out = "",
		go_in_plus = "",
		go_out_plus = "<c-h>",
		mark_set = "m",
		mark_goto = "`",
	},
	options = { use_as_default_explorer = false },
})
-- }}}

--====== git (vim-fugitive) {{{
-- NOTE for fugitive
-- 1. >REV = current file within version REV
-- 2. `:Gvdiffsplit!` keeps focus and auto-picks target (commit->parent(s), stage->HEAD, worktree->index, conflict->3-way)
-- 3. `:Gvdiffsplit! {rev}` auto-appends current file path (e.g. `origin/master`, `origin/master...HEAD` for merge-base)
-- 4. `:Git blame %` and `~` could use `CTRL-o``CTRL-i` jump back
-- NOTE for review workflow
-- Core loop: `Us<CR>` -> (qf `cf`/`cF`) -> `Ud` -> `]c`/`[c` -> `Uq` -> `]q` -> `@:` / `Ud`
-- 1. single commit: in commit/blob `Us<CR>` (or `za` patch in commit buffer) -> core loop
-- 2. PR whole-diff (no checkout): `:G fetch` -> `Us origin/master...origin/feat<CR>` (3 dots = merge-base) -> core loop
-- 3. PR per-commit / range (no checkout): `1Ul` + `origin/master..origin/feat<CR>` (2 dots) -> qf Normal/Visual `Us<CR>` -> `[f` in qf to return
--    - Visual `Us` on related commits normalizes oldest..newest and includes changes introduced by the oldest selected commit (`base..newest`)
--    - Visual `Us` on diverged commits compares endpoint snapshots in selection order (`first..last`)
--    - Location Lists (`:Gllog`) also support `Us` for commit selection, while Quickfix remains the single review data source
-- 4. PR re-review: `Us <last_sha>..origin/feat<CR>` (new commits) or `:G range-diff origin/master...<old> origin/master...origin/feat` (rebased)
-- 5. self-review: `Us<CR>` (unstaged), `Us --cached<CR>` (staged), `Us HEAD<CR>` (working vs HEAD)
-- 6. history / graph / conflict / stash: `Ul` (`:0Gclog`), Visual `Ul` (`:Gclog!`), `1Ul` + `-S`/`-G`, `Ug` (`--graph`), conflict `1Us<CR>` (`:G mergetool --name-status`) -> `Ud<CR>` (3-way), `czl` stash -> `Us`
-- `Ud`: with a valid Quickfix peer (including renames and `:Cfilter` entries), auto-opens `:Gvdiffsplit!` (recorded in `@:` for `@:`/`@@`);
--       without a peer, opens `:Gvdiffsplit! ` cmdline (press `<CR>` for Fugitive's default); in diff mode, refreshes alignment; `[count]Ud` prefills `@~count`.
-- NOTE In-place blame:
-- 1. `:Gedit <commit>:%` open current file at <commit>
-- 2. `:Git blame` blame that version
-- 3. `~` reblame parent / prior change, convenient but fragile
-- 4. `<CR>` open commit that introduced the line
-- 5. `gq` return to worktree version
-- NOTE Patch-based blame, more robust:
-- 1. `:Git blame`
-- 2. `<CR>` open introducing commit
-- 3. move to the corresponding `-` line in the patch
-- 4. `<CR><CR>` reblame that old line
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
  autocmd VimLeavePre * if get(b:, 'fugitive_type', '') ==# 'index' | execute 'bwipe!' bufnr() | endif
  autocmd VimEnter * if &diff | exe 'windo set foldmethod=manual' | endif
  autocmd FileType qf nmap <buffer> Us <Plug>(fudiff-qf-difftool)
	\| xmap <buffer> Us <Plug>(fudiff-qf-difftool)
	\| xmap <buffer> US Us
  autocmd User FugitiveCommit,FugitiveBlob nmap <buffer> Us <Plug>(fudiff-commit-difftool)
augroup END

let g:fugitive_summary_format = '%as %<(10,trunc)%an %s%d'

" Diff and review mappings (uppercase aliases guard stray Shift)
nnoremap <expr> Ud !v:count && &diff
      \ ? '<Cmd>diffupdate<Bar>echo "diff updated"<CR>'
      \ : v:count ? ':<C-U>Gvdiffsplit! @~' . v:count
      \ : '<Cmd>call call({ok -> feedkeys(ok ? ":execute &diff ? ''diffupdate<Bar>echo \"diff updated\"'' : ''Gvdiffsplit! '' . FugitiveQfDiffTarget()\<lt>CR>" : ":Gvdiffsplit! ", ok ? "nti" : "ni")}, [exists("*FugitiveQfDiffTarget") && !empty(FugitiveQfDiffTarget())])<CR>'
nmap UD Ud
nnoremap <silent> Uq <cmd>call fugitive#DiffClose()<cr>
nmap UQ Uq
nnoremap <expr> Us v:count ? ':<C-U>G mergetool --name-status ' : ':<C-U>G difftool --name-status '
nmap US Us

" History and blame
nnoremap <expr> Ul v:count ? ':<C-U>Gclog ' . (v:count > 1 ? '-n ' . v:count . ' ' : '') : ':<C-U>0Gclog -n 100'
nmap UL Ul
xnoremap Ul :Gclog!<cr>
xmap UL Ul
nnoremap <expr> Ug ':<C-U>G log --graph --pretty="%h%d %s  %aN (%cr)" --date=relative -n ' . (v:count ? v:count : 200) . ' '
nmap UG Ug
nnoremap Um :<C-U>G log --pretty="%h%d %s  %aN (%cr)" --date=relative -L :<C-r><C-w>:<C-r>=fnameescape(empty(FugitivePath(@%, '', resolve(FugitiveGitDir()))) ? expand('%') : FugitivePath(@%, '', resolve(FugitiveGitDir())))<cr>
nmap UM Um
nnoremap <expr> Ub v:count == 1
      \ ? '<Cmd>.,G blame<Bar>call feedkeys("\<lt>CR>")<CR>'
      \ : '<Cmd>G blame' . (v:count ? ' --ignore-revs-file ""' : '') . '<CR>'
xnoremap Ub :G blame<cr>
nmap UB Ub
xmap UB Ub

" File, index & commit
nnoremap <silent> Uw <cmd>Gwrite<cr>
nmap UW Uw
nnoremap <silent> Ue :<C-U>Gedit<cr>
nmap UE Ue
nnoremap <expr> Ur '@_<cmd>Gread'.(v:count?(' @'.repeat('^',v:count).':%'):'').'<cr>'
nmap UR Ur

function! s:CommitField(fmt) abort
  return get(FugitiveExecute(['log', '-1', '--format=' . a:fmt, '--', FugitivePath()]).stdout, 0, '')
endfunction
nnoremap <expr> Uc '@_:G commit '.(v:count ? '--no-verify' : '')..' --edit -m '.shellescape(<SID>CommitField('%s')).'<cr>'
nmap UC Uc
nnoremap Uf :<C-U>G commit --fixup=<C-R>=<SID>CommitField('%h')<CR>
nmap UF Uf
]])
-- }}}

--====== ui (vim-flagship) {{{
vim.pack.add({ "https://github.com/tpope/vim-flagship" })
vim.o.showtabline = 2
-- Neovim >= 0.12 sets a non-empty default statusline (neovim/neovim#33036).
if #vim.o.statusline > 0 then
	vim.o.statusline = "%!flagship#statusline()"
end
vim.g.flagship_skip = ""
vim.g.tabprefix = ""

-- Self-contained statusline cache (written & read only in this section):
--   b:flagship_diag — plain text diagnostic summary, refreshed on DiagnosticChanged
--   b:flagship_lsp  — comma-separated LSP client names, refreshed on LspAttach/LspDetach
local aug_flagship = augroup("flagship")
api.nvim_create_autocmd("DiagnosticChanged", {
	group = aug_flagship,
	callback = function(ev)
		vim.b[ev.buf].flagship_diag = api.nvim_eval_statusline(vim.diagnostic.status(ev.buf), {}).str or ""
	end,
})
api.nvim_create_autocmd({ "LspAttach", "LspDetach" }, {
	group = aug_flagship,
	callback = function(ev)
		if not api.nvim_buf_is_valid(ev.buf) then
			return
		end
		local detached = ev.event == "LspDetach" and ev.data.client_id or nil
		local names = {}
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
  autocmd User Flags call Hoist("buffer", 9, "%{empty(&buftype) ? flagship#surround(get(b:, 'flagship_diag', '')) : ''}")
  autocmd User Flags call Hoist("buffer", 100, "%{empty(&buftype) ? flagship#surround(get(b:, 'flagship_lsp', '')) : ''}")
  autocmd User Flags call Hoist("buffer", 999, "%{&busy > 0 ? '...' : ''}", {"hl": "SpecialChar"})
augroup END
]])
-- }}}

--====== lsp & dap {{{
vim.pack.add({ "https://github.com/neovim/nvim-lspconfig" })

vim.pack.add({ "https://github.com/gh-liu/nvim-peek" }, { load = function() end })
api.nvim_create_autocmd("LspAttach", {
	group = augroup("peek"),
	callback = function(args)
		vim.keymap.set("n", "grp", function()
			if not package.loaded.peek then
				vim.cmd.packadd("nvim-peek")
			end
			require("peek").peek_definition()
		end, { buf = args.buf })
	end,
})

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
	api.nvim_create_autocmd("CmdUndefined", {
		group = augroup("dap"),
		pattern = "Dap*",
		once = true,
		callback = load_dap,
	})
	for _, plug in ipairs({ "<Plug>(DapHover)", "<Plug>(DapPreview)" }) do
		vim.keymap.set("x", plug, function()
			load_dap()
			return plug
		end, { expr = true })
	end
end
-- }}}

--====== picker (snacks.nvim) {{{
vim.pack.add({ "https://github.com/folke/snacks.nvim" })
require("snacks").setup({
	picker = {
		enabled = true,
		win = {
			input = {
				keys = {
					["<c-j>"] = { "history_forward", mode = { "i" } },
					["<c-k>"] = { "history_back", mode = { "i" } },
					["<c-a>"] = { "<c-o>I", mode = { "i" }, expr = true },
					["<c-f>"] = { "<right>", mode = { "i" }, expr = true },
					["<c-b>"] = { "<left>", mode = { "i" }, expr = true },
				},
			},
		},
	},
})
vim.ui.select = function(...)
	require("snacks.picker.select").select(...)
end

local function picker_map(op, cmd, opts)
	opts = opts or {}
	vim.keymap.set("n", "<leader>s" .. op, function()
		require("snacks").picker((opts.count_cmd and vim.v.count > 0) and opts.count_cmd or cmd, opts)
	end)
end

picker_map("m", "marks")
picker_map("b", "buffers")
picker_map("h", "help")
picker_map("r", "registers", { confirm = { "paste" } })
picker_map("f", "files")
picker_map("g", "live_grep")
picker_map("w", "grep_word")
picker_map("o", "recent", { filter = { cwd = true } })
picker_map("d", "diagnostics_buffer", { count_cmd = "diagnostics" })
picker_map("s", "lsp_symbols", { count_cmd = "lsp_workspace_symbols" })
picker_map("O", "lsp_symbols", { layout = "left" })
-- }}}

--====== cmp (blink.cmp) {{{
vim.pack.add({
	"https://github.com/rafamadriz/friendly-snippets",
	"https://github.com/saghen/blink.lib",
	-- v2 is on main until the first v2 release is tagged.
	{ src = "https://github.com/saghen/blink.cmp", version = "main" },
}, { load = function() end })
api.nvim_create_autocmd("InsertEnter", {
	group = augroup("blink_cmp"),
	once = true,
	callback = function()
		vim.cmd.packadd("friendly-snippets")
		vim.cmd.packadd("blink.lib")
		vim.cmd.packadd("blink.cmp")
		local cmp = require("blink.cmp")
		if not cmp.library_available() and vim.fn.executable("cargo") == 1 then
			-- Do not wait for Cargo: setup can use the Lua matcher for this session.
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
							{ "label", "label_description", gap = 1 },
							{ "kind_icon", "kind", gap = 1 },
							{ "source_name", gap = 1 },
						},
						components = {
							source_name = {
								text = function(ctx)
									return ("[%s]"):format(ctx.item.source_name:sub(1, 3))
								end,
								highlight = "PreProc",
							},
							kind_icon = {
								text = function(ctx)
									return (require("mini.icons").get("lsp", ctx.kind))
								end,
								highlight = function(ctx)
									return select(2, require("mini.icons").get("lsp", ctx.kind))
								end,
							},
							kind = {
								highlight = function(ctx)
									return select(2, require("mini.icons").get("lsp", ctx.kind))
								end,
							},
						},
					},
				}),
				documentation = { auto_show = true, auto_show_delay_ms = 200, window = float_opts },
			},
			signature = { enabled = true, window = float_opts },
			sources = {
				default = function()
					local buf_sources = vim.b.blink_cmp_sources
					if type(buf_sources) == "table" then
						return buf_sources
					elseif type(buf_sources) == "string" then
						return vim.split(buf_sources, ",")
					end
					return { "lsp", "path", "snippets", "buffer" }
				end,
				providers = {
					path = {
						opts = {
							get_cwd = function()
								return vim.fn.getcwd()
							end,
						},
					},
				},
			},
			cmdline = { enabled = false },
			term = { enabled = false },
			fuzzy = { implementation = "prefer_rust_with_warning" },
		})
	end,
})
-- }}}

--====== lint & format {{{
-- nvim-lint {{{
vim.pack.add({ "https://github.com/mfussenegger/nvim-lint" }, { load = function() end })
local linters_by_ft = {
	go = { "golangcilint" },
	javascript = { "oxlint" },
	typescript = { "oxlint" },
}
do
	local aug_lint = augroup("lint")
	local lint_loaded = false
	local function run_lint(buf)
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
	api.nvim_create_autocmd("FileType", {
		group = aug_lint,
		pattern = vim.tbl_keys(linters_by_ft),
		callback = function(ev)
			run_lint(ev.buf)
			api.nvim_create_autocmd("BufWritePost", {
				group = augroup("lint_buf_" .. ev.buf),
				buf = ev.buf,
				callback = function(wev)
					run_lint(wev.buf)
				end,
			})
		end,
	})
end
-- }}}

-- conform.nvim {{{
vim.pack.add({ "https://github.com/stevearc/conform.nvim" })
vim.o.formatexpr = "v:lua.require'conform'.formatexpr()"
require("conform").setup({
	formatters_by_ft = {
		go = { "gofmt" },
		lua = { "stylua" },
		rust = { "rustfmt" },
		zig = { "zigfmt" },
		python = { "ruff_format" },
		javascript = { "oxfmt" },
		typescript = { "oxfmt" },
		markdown = { "injected" },
		json = { "jq" },
		yaml = { "yamlfmt" },
		toml = { "taplo" },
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
		return { timeout_ms = 500 }
	end,
})
api.nvim_create_user_command("FormatToggle", function(opts)
	if opts.bang then
		vim.g.disable_autoformat = not vim.g.disable_autoformat
		vim.notify("Autoformat (global): " .. (vim.g.disable_autoformat and "off" or "on"))
	else
		vim.b.disable_autoformat = not vim.b.disable_autoformat
		vim.notify("Autoformat (buffer): " .. (vim.b.disable_autoformat and "off" or "on"))
	end
end, { bang = true, desc = "Toggle autoformat-on-save (buffer, or global with !)" })
vim.keymap.set("n", "<leader>=", function()
	require("conform").format()
end)
-- }}}
-- }}}

--====== textobj, operator & motion {{{
-- Provides textobjects.scm queries for mini.ai / mini.surround.
vim.pack.add({ "https://github.com/gh-liu/nvim-treesitter-textobjects" })

-- dial.nvim {{{
vim.pack.add({ "https://github.com/monaqa/dial.nvim" })
vim.keymap.set({ "n", "x" }, "<C-a>", "<Plug>(dial-increment)")
vim.keymap.set({ "n", "x" }, "<C-x>", "<Plug>(dial-decrement)")
vim.keymap.set({ "n", "x" }, "g<C-a>", "<Plug>(dial-g-increment)")
vim.keymap.set({ "n", "x" }, "g<C-x>", "<Plug>(dial-g-decrement)")
do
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
-- }}}

vim.pack.add({ "https://github.com/gh-liu/treesj" })
require("treesj").setup({ use_default_keymaps = false, max_join_length = 300 })
vim.keymap.set("n", "gJ", "<CMD>TSJJoin<CR>")
vim.keymap.set("n", "gS", "<CMD>TSJSplit<CR>")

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

-- vim-dispatch {{{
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
        \   let b:dispatch = matchstr(getline(1), '#!\%(/usr/bin/env \+\)\=\zs.*') . ' %:S' |
        \   let b:start = '-wait=always ' . b:dispatch |
        \ endif
  autocmd FileType python
        \ if getline(1) =~# '^# /// script' |
        \   let b:dispatch = 'uv run --script %:S' |
        \   let b:start = '-wait=always ' . b:dispatch |
        \ endif
augroup END
]])
-- }}}

vim.pack.add({
	"https://github.com/tpope/vim-sleuth",
	"https://github.com/tpope/vim-eunuch",
	"https://github.com/tpope/vim-rsi",
})

-- vim-projectionist {{{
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
-- }}}

vim.pack.add({ "https://github.com/numEricL/table.vim" })
api.nvim_create_autocmd("FileType", {
	group = augroup("table_vim"),
	pattern = "markdown",
	callback = function(ev)
		vim.keymap.set("n", "=at", ":<C-U>Table Align<CR>", { buf = ev.buf, silent = true, nowait = true })
	end,
})

vim.pack.add({ "https://github.com/tpope/vim-dadbod" })
vim.cmd([[
command! -nargs=0 DBInfo echo empty(get(b:, 'db', get(g:, 'db', ''))) ? 'no db' : db#url#safe_format(db#resolve(get(b:, 'db', get(g:, 'db', ''))))
augroup liu_dadbod
  autocmd!
  autocmd User Flags call Hoist('buffer', 99, '%{exists("b:db") ? flagship#surround(toupper(matchstr(db#resolve(b:db), "^[^:]*"))) : ""}')
augroup END
]])

-- vim-tbone {{{
vim.pack.add({ "https://github.com/tpope/vim-tbone" })
vim.cmd([[
function! s:TboneTarget() abort
  let l:target = get(b:, 'tbone_write_pane', '')
  if v:count > 0 || empty(l:target)
    let l:target = input('Twrite target: ', l:target, 'custom,tbone#complete_panes')
    if empty(l:target) | return '' | endif
    let b:tbone_write_pane = l:target
  endif
  return l:target
endfunction
function! s:TboneTwrite() abort
  let l:target = s:TboneTarget()
  if !empty(l:target) | execute "'<,'>Twrite " . l:target | endif
endfunction
function! s:TboneSendKeys() abort
  let l:target = s:TboneTarget()
  if !empty(l:target) | call tbone#send_keys(l:target, join(getline(line("'<"), line("'>")), "\r") . "\r") | endif
endfunction
xnoremap <silent> gz :<C-U>call <SID>TboneTwrite()<CR>
xnoremap <silent> gZ :<C-U>call <SID>TboneSendKeys()<CR>
]])
-- }}}

vim.pack.add({ "https://github.com/gh-liu/fold_line.nvim" })
vim.pack.add({ "https://github.com/gh-liu/nvim-tester" })
vim.pack.add({ "https://github.com/chrisbra/csv.vim" })
-- }}}

--====== built-in plugins {{{
vim.cmd.packadd("nvim.difftool")
vim.cmd.packadd("nvim.undotree")
vim.cmd.packadd("cfilter")
-- }}}

-- vim: set foldmethod=marker:
