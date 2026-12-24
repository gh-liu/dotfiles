-- Run from the repository root:
-- NVIM_LOG_FILE=/tmp/nvim.log nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/quickfixtextfunc.lua
local api = vim.api
local fn = vim.fn
vim.opt.runtimepath:prepend("xdg_config/nvim")
local fugitive_dir = vim.fn.stdpath("data") .. "/site/pack/core/opt/vim-fugitive"
if vim.fn.isdirectory(fugitive_dir) == 1 then
	vim.opt.runtimepath:prepend(fugitive_dir)
	vim.cmd("runtime! plugin/fugitive.vim")
end

local recorded = {}
local orig_set_extmark = api.nvim_buf_set_extmark
api.nvim_buf_set_extmark = function(buf, ns, row, col, opts)
	if opts and opts.ephemeral then
		recorded[row + 1] = recorded[row + 1] or {}
		table.insert(recorded[row + 1], {
			col = col,
			end_col = opts.end_col,
			hl = opts.hl_group,
			priority = opts.priority,
		})
	end
	return orig_set_extmark(buf, ns, row, col, opts)
end

-- Spy on full-item fetches via fn.bufname() calls during redraws to verify O(1) cache hits.
local bufname_calls = 0
local orig_bufname = fn.bufname
local spy_fn = setmetatable({
	bufname = function(...)
		bufname_calls = bufname_calls + 1
		return orig_bufname(...)
	end,
}, {
	__index = fn,
})

vim.g.fugitive_summary_format = "%as %<(10,trunc)%an %s%d"
vim.o.columns = 160

-- Load quickfixtextfunc.lua with vim.fn temporarily wrapped so its local `fn` captures the spy.
local orig_vim_fn = vim.fn
vim.fn = spy_fn
dofile("xdg_config/nvim/after/plugin/quickfixtextfunc.lua")
vim.fn = orig_vim_fn

local function render_qf(what)
	recorded = {}
	fn.setqflist({}, " ", what)
	vim.cmd("copen")
	vim.cmd("redraw!")
	local buf = api.nvim_get_current_buf()
	local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
	local marks = recorded
	vim.cmd("cclose")
	return lines, marks
end

local function render_loc(what)
	recorded = {}
	fn.setloclist(0, {}, " ", what)
	vim.cmd("lopen")
	vim.cmd("redraw!")
	local buf = api.nvim_get_current_buf()
	local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
	local marks = recorded
	vim.cmd("lclose")
	return lines, marks
end

local function assert_span(lines, marks, lnum, expected_text, expected_hl, label)
	local line = assert(lines[lnum], (label or "") .. ": missing line " .. lnum)
	local list = marks[lnum] or {}
	for _, m in ipairs(list) do
		local slice = line:sub(m.col + 1, m.end_col)
		if slice == expected_text and m.hl == expected_hl then
			return
		end
	end
	error(
		string.format(
			"%s: expected (%q -> %s) on line %d %q, got %s",
			label or "span",
			expected_text,
			expected_hl,
			lnum,
			line,
			vim.inspect(vim.tbl_map(function(m)
				return { text = line:sub(m.col + 1, m.end_col), hl = m.hl, prio = m.priority }
			end, list))
		)
	)
end

local function assert_no_hl(lines, marks, lnum, expected_hl, label)
	local list = marks[lnum] or {}
	for _, m in ipairs(list) do
		if m.hl == expected_hl then
			error(
				string.format(
					"%s: unexpected highlight %s on %q (line %d)",
					label or "no_hl",
					expected_hl,
					lines[lnum]:sub(m.col + 1, m.end_col),
					lnum
				)
			)
		end
	end
end

local sha_a = "0e6bb051234567890abcdef1234567890abcdef1"
local sha_b = "636dace51234567890abcdef1234567890abcdef"

local function run()
	-- 1. Fugitive --name-status commit range (path layering + status + rename peer + special chars).
	local lines, marks = render_qf({
		title = ":Git difftool --name-status " .. sha_b .. ".." .. sha_a,
		context = {
			items = {
				{ diff = { { filename = "fugitive:///repo/.git//" .. sha_b .. "/apis/del.go" } } },
				{ diff = { { filename = "fugitive:///repo/.git//" .. sha_b .. "/apis/mod.go" } } },
				{ diff = { { filename = "fugitive:///repo/.git//" .. sha_b .. "/apis/add.go" } } },
				{ diff = { { filename = "fugitive:///repo/.git//" .. sha_b .. "/apis/old_name.go" } } },
				{ diff = {} },
			},
		},
		items = {
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/apis/del.go", module = "HEAD:apis/del.go", lnum = 0, col = 0, text = "D", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/apis/mod.go", module = "HEAD:apis/mod.go", lnum = 0, col = 0, text = "M", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/apis/add.go", module = "HEAD:apis/add.go", lnum = 0, col = 0, text = "A", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/apis/new | │ ← name.go", module = "HEAD:apis/new | │ ← name.go", lnum = 0, col = 0, text = "R095", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/apis/conflict.go", module = "HEAD:apis/conflict.go", lnum = 0, col = 0, text = "U", valid = 1 },
		},
	})
	assert(not lines[1]:find("|0:0|", 1, true), "difftool must omit |0:0|: " .. lines[1])
	assert(lines[1] == "D  apis/del.go", "Unexpected D line: " .. lines[1])
	assert(lines[2] == "M  apis/mod.go", "Unexpected M line: " .. lines[2])
	assert(lines[3] == "A  apis/add.go", "Unexpected A line: " .. lines[3])
	assert(lines[4] == "R  apis/new | │ ← name.go  ← apis/old_name.go (95%)", "Unexpected R095 line: " .. lines[4])
	assert(lines[5] == "U  apis/conflict.go", "Unexpected U line: " .. lines[5])

	assert_span(lines, marks, 1, "D", "Removed", "difftool D")
	assert_span(lines, marks, 1, "apis/", "NonText", "difftool dir dimmed")
	assert_span(lines, marks, 1, "del.go", "Directory", "difftool basename")
	assert_span(lines, marks, 2, "M", "Changed", "difftool M")
	assert_span(lines, marks, 3, "A", "Added", "difftool A")
	assert_span(lines, marks, 4, "apis/", "NonText", "difftool special dir")
	assert_span(lines, marks, 4, "new | │ ← name.go", "Directory", "difftool special basename")
	assert_span(lines, marks, 4, "R", "DiagnosticInfo", "difftool R")
	assert_span(lines, marks, 4, "← apis/old_name.go (95%)", "Comment", "difftool rename old path")
	assert_span(lines, marks, 5, "U", "DiagnosticError", "difftool U")

	-- 2. O(1) redraw cache hit + cold-cache reload recovery on an already-open qf window.
	vim.cmd("copen")
	vim.cmd("redraw!")
	bufname_calls = 0
	recorded = {}
	vim.cmd("redraw!")
	assert(bufname_calls == 0, "Cached redraw must not call bufname(), got " .. bufname_calls)
	assert_span(lines, recorded, 1, "D", "Removed", "cached redraw D")
	assert_span(lines, recorded, 4, "R", "DiagnosticInfo", "cached redraw R")

	vim.fn = spy_fn
	vim.g.loaded_quickfixtextfunc = nil
	dofile("xdg_config/nvim/after/plugin/quickfixtextfunc.lua")
	vim.fn = orig_vim_fn
	recorded = {}
	vim.cmd("redraw!")
	assert_span(lines, recorded, 1, "D", "Removed", "cold-cache reload D")
	assert_span(lines, recorded, 4, "← apis/old_name.go (95%)", "Comment", "cold-cache reload rename")
	bufname_calls = 0
	vim.cmd("redraw!")
	assert(bufname_calls == 0, "Post-reload redraw must hit cache again, got " .. bufname_calls)
	vim.cmd("cclose")

	-- 3. Staged (--cached) deduplicates uniform INDEX qualifier & status-left, with nord.lua bg-only QuickFixLine check.
	dofile("xdg_config/nvim/colors/nord.lua")
	vim.cmd("syntax on")
	fn.setqflist({}, " ", {
		title = ":Git difftool --name-status --cached",
		items = {
			{ filename = "fugitive:///repo/.git//0/src/staged.lua", module = ":0:src/staged.lua", lnum = 0, col = 0, text = "M", valid = 1 },
		},
	})
	recorded = {}
	vim.cmd("copen")
	vim.cmd("redraw!")
	lines = api.nvim_buf_get_lines(api.nvim_get_current_buf(), 0, -1, false)
	marks = recorded
	assert(lines[1] == "M  src/staged.lua", "Unexpected cached line: " .. lines[1])
	assert_span(lines, marks, 1, "M", "Changed", "cached M")
	assert_span(lines, marks, 1, "src/", "NonText", "cached dir")
	assert_span(lines, marks, 1, "staged.lua", "Directory", "cached basename")
	local p_stat = fn.screenpos(0, 1, 1)
	local p_dir = fn.screenpos(0, 1, 4)
	local p_base = fn.screenpos(0, 1, 8)
	local a_stat = fn.screenattr(p_stat.row, p_stat.col)
	local a_dir = fn.screenattr(p_dir.row, p_dir.col)
	local a_base = fn.screenattr(p_base.row, p_base.col)
	assert(
		a_stat ~= a_dir and a_dir ~= a_base and a_stat ~= a_base,
		string.format("Active QuickFixLine must preserve distinct colors (M=%d dir=%d base=%d)", a_stat, a_dir, a_base)
	)
	vim.cmd("cclose")

	-- 4. Post-:Cfilter worktree difftool, post-:Cfilter mergetool, and non-Git :Cfilter negative test.
	lines, marks = render_qf({
		title = ":Cfilter /error/",
		items = {
			{
				filename = "apis/error_handler.go",
				lnum = 0,
				col = 0,
				text = "M",
				valid = 1,
				user_data = { fugitive_peer = "fugitive:///repo/.git//0/apis/error_handler.go" },
			},
		},
	})
	assert(lines[1] == "M  apis/error_handler.go", "Unexpected Cfilter worktree line: " .. lines[1])
	assert_span(lines, marks, 1, "M", "Changed", "Cfilter worktree M")

	lines, marks = render_qf({
		title = ":Cfilter /notes/",
		items = {
			{ filename = "notes.txt", lnum = 0, col = 0, text = "M", valid = 1 },
		},
	})
	assert(lines[1] == "notes.txt │ M", "Unexpected non-git Cfilter line: " .. lines[1])
	assert_no_hl(lines, marks, 1, "Changed", "Non-git Cfilter 'M' must not get git status highlight")

	vim.cmd([[
		function! FugitiveExtractGitDir(path) abort
			return a:path =~# 'both\.txt$' ? '/repo/.git' : ''
		endfunction
	]])
	lines, marks = render_qf({
		title = ":Cfilter /both/",
		items = {
			{ filename = "both.txt", lnum = 0, col = 0, text = "U", valid = 1 },
		},
	})
	assert(lines[1] == "U  both.txt", "Unexpected Cfilter mergetool line: " .. lines[1])
	assert_span(lines, marks, 1, "U", "DiagnosticError", "Cfilter mergetool U")
	vim.cmd("delfunction FugitiveExtractGitDir")

	-- 5. :Gclog & :Gllog (repo log, UTF-8 author, refs, PR #1234 guard, streaming append).
	lines, marks = render_qf({
		title = ":Gclog -n 3",
		items = {
			{
				filename = "fugitive:///repo/.git//" .. sha_b,
				module = "636dace5",
				lnum = 0,
				col = 0,
				text = "2026-12-04 gh-liu     nvim: show refs (HEAD -> master, tag: v1.0, origin/master)",
				valid = 1,
			},
			{
				filename = "fugitive:///repo/.git//" .. sha_a,
				module = "0e6bb051",
				lnum = 0,
				col = 0,
				text = "2026-12-03 张三       feat: squash PR (#1234)",
				valid = 1,
			},
			{
				filename = "fugitive:///repo/.git//" .. sha_a,
				module = "0e6bb051",
				lnum = 0,
				col = 0,
				text = "2026-12-02 gh-liu     fix: handle edge case (see #42)",
				valid = 1,
			},
		},
	})
	assert(lines[1]:find("^636dace5 │ 2026%-12%-04 gh%-liu"), "Unexpected Gclog line 1: " .. lines[1])
	assert_span(lines, marks, 1, "636dace5", "Number", "Gclog hash")
	assert_span(lines, marks, 1, "│", "Delimiter", "Gclog sep")
	assert_span(lines, marks, 1, "2026-12-04", "Number", "Gclog date")
	assert_span(lines, marks, 1, "gh-liu", "String", "Gclog author")
	assert_span(lines, marks, 1, "HEAD -> ", "Keyword", "Gclog HEAD ->")
	assert_span(lines, marks, 1, "master", "Function", "Gclog branch")
	assert_span(lines, marks, 1, "tag: v1.0", "Type", "Gclog tag")
	assert_span(lines, marks, 1, "origin/master", "Function", "Gclog remote")
	assert_span(lines, marks, 2, "张三", "String", "Gclog CJK author")
	assert_no_hl(lines, marks, 2, "Function", "PR number (#1234) must not match git ref")
	assert_no_hl(lines, marks, 3, "Function", "(see #42) must not match git ref")

	vim.cmd("copen")
	vim.cmd("redraw!")
	recorded = {}
	fn.setqflist({}, "a", {
		items = {
			{
				filename = "fugitive:///repo/.git//" .. sha_a,
				module = "0e6bb051",
				lnum = 0,
				col = 0,
				text = "2026-12-01 gh-liu     streamed batch commit (side)",
				valid = 1,
			},
		},
	})
	vim.cmd("redraw!")
	local streamed_lines = api.nvim_buf_get_lines(api.nvim_get_current_buf(), 0, -1, false)
	assert(#streamed_lines == 4, "Expected 4 lines after streaming append, got " .. #streamed_lines)
	assert_span(streamed_lines, recorded, 1, "HEAD -> ", "Keyword", "streamed line 1 preserved")
	assert_span(streamed_lines, recorded, 4, "0e6bb051", "Number", "streamed line 4 hash")
	assert_span(streamed_lines, recorded, 4, "2026-12-01", "Number", "streamed line 4 date")
	assert_span(streamed_lines, recorded, 4, "side", "Function", "streamed line 4 ref")
	vim.cmd("cclose")

	local loc_lines, loc_marks = render_loc({
		title = ":Gllog -n 1",
		items = {
			{
				filename = "fugitive:///repo/.git//" .. sha_b,
				module = "636dace5",
				lnum = 0,
				col = 0,
				text = "2026-12-04 gh-liu     loclist commit (HEAD)",
				valid = 1,
			},
		},
	})
	assert_span(loc_lines, loc_marks, 1, "636dace5", "Number", "Gllog hash")
	assert_span(loc_lines, loc_marks, 1, "HEAD", "Keyword", "Gllog HEAD")

	-- Full 40-char commit module (e.g. :Gcstash) must be shortened to 7 chars.
	lines, marks = render_qf({
		title = ":Gcstash",
		items = {
			{
				filename = "fugitive:///repo/.git//" .. sha_a,
				module = sha_a,
				lnum = 0,
				col = 0,
				text = "WIP on master: stash test",
				valid = 1,
			},
		},
	})
	assert(lines[1] == "0e6bb05 │ WIP on master: stash test", "Full-SHA commit module must shorten to 7 chars: " .. lines[1])
	assert_span(lines, marks, 1, "0e6bb05", "Number", "Gcstash hash")

	-- 6. Truncated and non-truncated prefixes (plain, qualified, and UTF-8) must align separators to the exact same display column.
	vim.o.columns = 90
	local long_path = "services/conversation/internal/repository/postgres/session_repository_impl.go"
	lines, marks = render_qf({
		title = ":0,1Gclog -n 2",
		items = {
			{
				filename = "fugitive:///repo/.git//" .. sha_a .. "/" .. long_path,
				module = "0e6bb051:" .. long_path,
				lnum = 0,
				col = 0,
				text = "2026-12-04 gh-liu     refactor session repo",
				valid = 1,
			},
			{
				filename = "fugitive:///repo/.git//" .. sha_b .. "/short.go",
				module = "636dace5:short.go",
				lnum = 0,
				col = 0,
				text = "2026-12-03 gh-liu     short path entry",
				valid = 1,
			},
		},
	})
	assert(vim.startswith(lines[1], "0e6bb05:…"), "Long qualified prefix must keep hash: " .. lines[1])
	local q_w1 = api.nvim_strwidth(lines[1]:sub(1, lines[1]:find(" │", 1, true) - 1))
	local q_w2 = api.nvim_strwidth(lines[2]:sub(1, lines[2]:find(" │", 1, true) - 1))
	assert(q_w1 == q_w2, string.format("Qualified truncated (%d) and short (%d) widths must match:\n%s\n%s", q_w1, q_w2, lines[1], lines[2]))
	assert_span(lines, marks, 1, "0e6bb05", "Number", "truncated hash preserved")
	assert_span(lines, marks, 1, ":", "Delimiter", "truncated colon preserved")
	assert_span(lines, marks, 1, "2026-12-04", "Number", "truncated log date")

	-- Plain file truncation (mirroring LSP Implementation with mixed short, long ASCII, and long CJK paths).
	vim.o.columns = 160
	lines, marks = render_qf({
		title = "Implementation",
		context = { method = "textDocument/implementation" },
		items = {
			{ filename = "work/best-workbench-service/apis/appletapi/applet_api.go", lnum = 16, col = 6, end_lnum = 16, end_col = 15, text = "type AppletApi interface {", valid = 1 },
			{ filename = "work/best-workbench-service/apis/applicationapi/application_api_very_long.go", lnum = 17, col = 6, end_lnum = 17, end_col = 20, text = "type ApplicationApi interface {", valid = 1 },
			{ filename = "work/中文目录路径/best-workbench-service/apis/conversationtagapi/conversationtag_api.go", lnum = 15, col = 6, end_lnum = 15, end_col = 24, text = "type ConversationTagApi interface {", valid = 1 },
		},
	})
	local w1 = api.nvim_strwidth(lines[1]:sub(1, lines[1]:find(" |", 1, true) - 1))
	local w2 = api.nvim_strwidth(lines[2]:sub(1, lines[2]:find(" |", 1, true) - 1))
	local w3 = api.nvim_strwidth(lines[3]:sub(1, lines[3]:find(" |", 1, true) - 1))
	assert(
		w1 == w2 and w2 == w3,
		string.format("Plain short (%d), truncated ASCII (%d), and truncated CJK (%d) widths must match:\n%s\n%s\n%s", w1, w2, w3, lines[1], lines[2], lines[3])
	)

	-- 7. :Gclog! (line history with lnum > 0 and trailing @@ hunk context).
	lines, marks = render_qf({
		title = ":Gclog! -L 1,5:fudiff.vim",
		items = {
			{
				filename = "fugitive:///repo/.git//" .. sha_b .. "/fudiff.vim",
				module = "636dace5:fudiff.vim",
				lnum = 329,
				col = 0,
				text = "2026-12-04 gh-liu     nvim: diff flag (HEAD -> master) @@ function! s:DiffFlag() abort",
				valid = 1,
			},
		},
	})
	assert(lines[1]:find("|329:0|", 1, true), "Gclog! must keep |329:0|: " .. lines[1])
	assert_span(lines, marks, 1, "636dace", "Number", "Gclog! hash")
	assert_span(lines, marks, 1, "fudiff.vim", "Directory", "Gclog! path")
	assert_span(lines, marks, 1, "2026-12-04", "Number", "Gclog! date")
	assert_span(lines, marks, 1, "gh-liu", "String", "Gclog! author")
	assert_span(lines, marks, 1, "HEAD -> ", "Keyword", "Gclog! HEAD")
	assert_span(lines, marks, 1, "@@ function! s:DiffFlag() abort", "Comment", "Gclog! hunk")

	-- 8. :G difftool --numstat, --stat, and --name-only.
	lines, marks = render_qf({
		title = ":Git difftool --numstat HEAD",
		items = {
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/a.go", module = "HEAD:a.go", lnum = 0, col = 0, text = "+12 -3", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/b.go", module = "HEAD:b.go", lnum = 0, col = 0, text = "15 +++--", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/img.png", module = "HEAD:img.png", lnum = 0, col = 0, text = "Binary file", valid = 1 },
		},
	})
	assert(not lines[1]:find("|0:0|", 1, true), "numstat must omit |0:0|: " .. lines[1])
	assert_span(lines, marks, 1, "+12", "Added", "numstat +12")
	assert_span(lines, marks, 1, "-3", "Removed", "numstat -3")
	assert_span(lines, marks, 2, "15", "Number", "stat count")
	assert_span(lines, marks, 2, "+++", "Added", "stat +++")
	assert_span(lines, marks, 2, "--", "Removed", "stat --")
	assert_span(lines, marks, 3, "Binary file", "Comment", "numstat binary")

	lines, marks = render_qf({
		title = ":Git difftool --name-only HEAD",
		items = {
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/only.go", module = "HEAD:only.go", lnum = 0, col = 0, text = "", valid = 1 },
		},
	})
	assert(lines[1] == "only.go", "name-only uniform qualifier must omit prefix and separator: " .. lines[1])
	assert_span(lines, marks, 1, "only.go", "Directory", "name-only path")

	-- 9. Diagnostics & compiler severity badges (E/W/I/N/H) + consecutive same-file dimming
	-- + guard against col..end_col highlighting on diagnostic messages.
	lines, marks = render_qf({
		title = "Diagnostics",
		items = {
			{ filename = "src/api/handler.go", lnum = 10, col = 5, end_lnum = 10, end_col = 12, type = "E", text = "undefined: foo", valid = 1 },
			{ filename = "src/api/handler.go", lnum = 22, col = 3, end_lnum = 22, end_col = 8, type = "W", text = "unused variable", valid = 1 },
			{ filename = "src/api/handler.go", lnum = 30, col = 1, type = "I", text = "info note", valid = 1 },
			{ filename = "src/api/model.go", lnum = 5, col = 1, type = "N", text = "hint message", valid = 1 },
		},
	})
	assert(lines[1] == "src/api/handler.go |10:5| E undefined: foo", "Unexpected diag line 1: " .. lines[1])
	assert_span(lines, marks, 1, "src/api/", "NonText", "diag line 1 dir")
	assert_span(lines, marks, 1, "handler.go", "Directory", "diag line 1 base")
	assert_span(lines, marks, 1, "E", "DiagnosticError", "diag E")
	assert_no_hl(lines, marks, 1, "PmenuMatch", "diagnostic must not apply col..end_col PmenuMatch")
	-- Line 2 & 3 repeat src/api/handler.go -> entire repeated prefix dimmed to NonText.
	assert_span(lines, marks, 2, "src/api/handler.go", "NonText", "repeated file dimmed")
	assert_no_hl(lines, marks, 2, "Directory", "repeated file must not keep Directory")
	assert_span(lines, marks, 2, "W", "DiagnosticWarn", "diag W")
	assert_span(lines, marks, 3, "I", "DiagnosticInfo", "diag I")
	-- Line 4 switches file -> restored to dir NonText + basename Directory.
	assert_span(lines, marks, 4, "src/api/", "NonText", "new file dir")
	assert_span(lines, marks, 4, "model.go", "Directory", "new file base")
	assert_span(lines, marks, 4, "N", "DiagnosticHint", "diag N")

	-- 10. LSP references (col..end_col PmenuMatch with trimmed leading indent + repeated file dimming)
	-- and guards for multiline / vcol items.
	lines, marks = render_qf({
		title = "References",
		context = { method = "textDocument/references" },
		items = {
			{ filename = "pkg/svc/server.go", lnum = 14, col = 9, end_lnum = 14, end_col = 20, text = "\treturn handleError(err)", valid = 1 },
			{ filename = "pkg/svc/server.go", lnum = 28, col = 5, end_lnum = 28, end_col = 16, text = "    handleError(nil)", valid = 1 },
			{ filename = "pkg/svc/multi.go", lnum = 10, col = 5, end_lnum = 12, end_col = 10, text = "    multilineCall(", valid = 1 },
			{ filename = "pkg/svc/vcol.go", lnum = 10, col = 5, end_lnum = 10, end_col = 10, vcol = 1, text = "\tvcolLine()", valid = 1 },
		},
	})
	assert_span(lines, marks, 1, "pkg/svc/", "NonText", "LSP ref dir")
	assert_span(lines, marks, 1, "server.go", "Directory", "LSP ref base")
	assert_span(lines, marks, 1, "handleError", "PmenuMatch", "LSP ref match after tab trim")
	assert_span(lines, marks, 2, "pkg/svc/server.go", "NonText", "LSP ref repeated file dimmed")
	assert_span(lines, marks, 2, "handleError", "PmenuMatch", "LSP ref match after spaces trim")
	assert_no_hl(lines, marks, 3, "PmenuMatch", "multiline range must skip PmenuMatch")
	assert_no_hl(lines, marks, 4, "PmenuMatch", "vcol item must skip PmenuMatch")

	-- 11. LSP documentSymbol / workspace/symbol ([Kind] badge + no col..end_col PmenuMatch).
	lines, marks = render_qf({
		title = "Document Symbols",
		context = { method = "textDocument/documentSymbol" },
		items = {
			{ filename = "pkg/svc/server.go", lnum = 10, col = 6, end_lnum = 10, end_col = 17, text = "[Function] handleError", valid = 1 },
			{ filename = "pkg/svc/server.go", lnum = 30, col = 6, end_lnum = 30, end_col = 12, text = "[Struct] Server", valid = 1 },
			{ filename = "pkg/svc/server.go", lnum = 40, col = 2, end_lnum = 40, end_col = 6, text = "[Field] port", valid = 1 },
			{ filename = "pkg/svc/server.go", lnum = 50, col = 1, end_lnum = 50, end_col = 5, text = "[Event] onReady", valid = 1 },
		},
	})
	assert_span(lines, marks, 1, "Function", "Function", "LSP symbol Function")
	assert_span(lines, marks, 1, "[", "Delimiter", "LSP symbol [")
	assert_span(lines, marks, 1, "]", "Delimiter", "LSP symbol ]")
	assert_no_hl(lines, marks, 1, "PmenuMatch", "LSP symbol must not apply col..end_col PmenuMatch")
	assert_span(lines, marks, 2, "Struct", "Type", "LSP symbol Struct")
	assert_span(lines, marks, 3, "Field", "Constant", "LSP symbol Field")
	assert_span(lines, marks, 4, "Event", "Special", "LSP symbol fallback Special")

	-- 12. Default renderer (vimgrep / rg --vimgrep) exact col..end_col match highlight.
	lines, marks = render_qf({
		title = ":vimgrep /handleError/j **/*.go",
		items = {
			{ filename = "cmd/app/main.go", lnum = 42, col = 9, end_lnum = 42, end_col = 20, text = "\treturn handleError(err)", valid = 1 },
		},
	})
	assert_span(lines, marks, 1, "cmd/app/", "NonText", "vimgrep dir")
	assert_span(lines, marks, 1, "main.go", "Directory", "vimgrep base")
	assert_span(lines, marks, 1, "handleError", "PmenuMatch", "vimgrep match")

	-- Narrow appends use the existing widths; wider appends realign old and new rows.
	fn.setqflist({}, " ", {
		items = { { filename = "lib/mid.lua", lnum = 12, col = 34, text = "initial" } },
	})
	vim.cmd.copen()
	local function append(item)
		assert(fn.setqflist({}, "a", { items = { item } }) == 0)
	end
	local function qf_lines()
		return api.nvim_buf_get_lines(0, 0, -1, false)
	end
	append({ filename = "x.lua", lnum = 1, col = 2, text = "narrow" })
	assert(
		vim.deep_equal(qf_lines(), {
			"lib/mid.lua |12:34| initial",
			"x.lua       | 1:2 | narrow",
		}),
		vim.inspect(qf_lines())
	)

	local initial_id = fn.getqflist({ id = 0 }).id
	api.nvim_win_set_cursor(0, { 2, 0 })
	local efm = vim.o.errorformat
	vim.o.errorformat = "%f:%l:%c:%m"
	vim.cmd([[caddexpr "lib/longer.lua:123:456:wide"]])
	vim.o.errorformat = efm
	append({ filename = "x.lua", lnum = 1, col = 2, text = "latest" })
	local expected = {
		"lib/mid.lua    | 12:34 | initial",
		"x.lua          |  1:2  | narrow",
		"lib/longer.lua |123:456| wide",
		"x.lua          |  1:2  | latest",
	}
	assert(
		vim.wait(100, function()
			return vim.deep_equal(qf_lines(), expected)
		end),
		vim.inspect(qf_lines())
	)
	assert(fn.getqflist({ id = 0 }).id == initial_id)
	assert(api.nvim_win_get_cursor(0)[1] == 2, "Realignment should preserve the quickfix cursor row")
	recorded = {}
	vim.cmd("redraw!")
	assert_span(expected, recorded, 1, "mid.lua", "Directory", "realigned initial basename")
	assert_span(expected, recorded, 3, "longer.lua", "Directory", "realigned wide basename")
	vim.cmd.cclose()

	-- Location-list appends use the same layout even when requested from the owning window.
	local owner = api.nvim_get_current_win()
	fn.setloclist(owner, {}, " ", { items = { { filename = "x.lua", text = "initial", valid = 1 } } })
	vim.cmd.lopen()
	assert(fn.setloclist(owner, {}, "a", {
		items = { { filename = "lib/longer.lua", text = "wide", valid = 1 } },
	}) == 0)
	assert(
		vim.wait(100, function()
			return vim.deep_equal(qf_lines(), { "x.lua          │ initial", "lib/longer.lua │ wide" })
		end),
		vim.inspect(qf_lines())
	)
	vim.cmd.lclose()

	-- 13. Per-list quickfixtextfunc override must skip decoration provider.
	lines, marks = render_qf({
		title = ":Git difftool --name-status HEAD",
		quickfixtextfunc = function()
			return { "custom line" }
		end,
		items = {
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/a.go", module = "HEAD:a.go", lnum = 0, col = 0, text = "M", valid = 1 },
		},
	})
	assert(lines[1] == "custom line", "Per-list quickfixtextfunc must take precedence: " .. lines[1])
	assert(next(marks) == nil, "Per-list quickfixtextfunc must skip decoration provider: " .. vim.inspect(marks))

	-- 14. Fugitive commit ref display (branch/tag/HEAD/remote), memoization, truncation, grep dimming, and :Gclog non-duplication.
	local sha_tag = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	local sha_head = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	local sha_long = "cccccccccccccccccccccccccccccccccccccccc"
	vim.g._ref_calls = 0
	vim.g._mock_refs = {
		[sha_a] = { name = "main", kind = "branch" },
		[sha_b] = { name = "origin/feat", kind = "remote" },
		[sha_tag] = { name = "v1.0", kind = "tag" },
		[sha_head] = { name = "HEAD", kind = "head" },
		[sha_long] = { name = "feature/very-long-branch-name-for-truncation", kind = "branch" },
	}
	vim.cmd([[
		function! FudiffRepoRefs(dir) abort
			let g:_ref_calls += 1
			return a:dir ==# '/repo/.git' ? g:_mock_refs : {}
		endfunction
	]])

	vim.o.columns = 160
	fn.setqflist({}, " ", {
		title = ":Git difftool --name-status " .. sha_b .. ".." .. sha_a,
		items = {
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/apis/mod.go", module = "HEAD:apis/mod.go", lnum = 0, col = 0, text = "M", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_tag .. "/apis/tag.go", module = "v1.0:apis/tag.go", lnum = 0, col = 0, text = "A", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_head .. "/apis/head.go", module = "HEAD:apis/head.go", lnum = 0, col = 0, text = "D", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_b .. "/apis/rem.go", module = "origin/feat:apis/rem.go", lnum = 0, col = 0, text = "M", valid = 1 },
		},
	})
	vim.g._ref_calls = 0
	recorded = {}
	vim.cmd("copen")
	vim.cmd("redraw!")
	lines = api.nvim_buf_get_lines(api.nvim_get_current_buf(), 0, -1, false)
	marks = recorded
	assert(vim.g._ref_calls == 1, "FudiffRepoRefs must be memoized per render (4 items -> 1 call), got " .. vim.g._ref_calls)
	vim.cmd("redraw!")
	assert(vim.g._ref_calls == 1, "Cached redraw must not re-query FudiffRepoRefs, got " .. vim.g._ref_calls)
	vim.cmd("cclose")
	assert(lines[1] == "M  main(0e6bb05):apis/mod.go", "Unexpected branch ref line: " .. lines[1])
	assert(lines[2] == "A  v1.0(aaaaaaa):apis/tag.go", "Unexpected tag ref line: " .. lines[2])
	assert(lines[3] == "D  HEAD(bbbbbbb):apis/head.go", "Unexpected HEAD ref line: " .. lines[3])
	assert(lines[4] == "M  origin/feat(636dace):apis/rem.go", "Unexpected remote ref line: " .. lines[4])
	assert_span(lines, marks, 1, "M", "Changed", "difftool mixed status M")
	assert_span(lines, marks, 1, "main", "Function", "difftool branch ref")
	assert_span(lines, marks, 1, "(", "Delimiter", "difftool ref open paren")
	assert_span(lines, marks, 1, "0e6bb05", "Number", "difftool ref hash")
	assert_span(lines, marks, 1, ")", "Delimiter", "difftool ref close paren")
	assert_span(lines, marks, 1, "apis/", "NonText", "difftool ref dir")
	assert_span(lines, marks, 1, "mod.go", "Directory", "difftool ref base")
	assert_span(lines, marks, 2, "v1.0", "Type", "difftool tag ref")
	assert_span(lines, marks, 3, "HEAD", "Keyword", "difftool detached HEAD ref")
	assert_span(lines, marks, 4, "origin/feat", "Function", "difftool remote ref")

	-- Truncation with mixed refs in fugitive_difftool: normal ref keeps ref(hash):…tail; overly long ref falls back to hash:…tail, all aligned.
	vim.o.columns = 90
	lines, marks = render_qf({
		title = ":Git difftool --numstat HEAD",
		items = {
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/" .. long_path, module = "HEAD:" .. long_path, lnum = 0, col = 0, text = "+1 -0", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_long .. "/" .. long_path, module = "HEAD:" .. long_path, lnum = 0, col = 0, text = "+2 -1", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/short.go", module = "HEAD:short.go", lnum = 0, col = 0, text = "+3 -0", valid = 1 },
		},
	})
	assert(vim.startswith(lines[1], "main(0e6bb05):…"), "Normal ref must stay visible on truncation: " .. lines[1])
	assert(vim.startswith(lines[2], "ccccccc:…"), "Overly long ref must fall back to short SHA on truncation: " .. lines[2])
	local rw1 = api.nvim_strwidth(lines[1]:sub(1, lines[1]:find(" │", 1, true) - 1))
	local rw2 = api.nvim_strwidth(lines[2]:sub(1, lines[2]:find(" │", 1, true) - 1))
	local rw3 = api.nvim_strwidth(lines[3]:sub(1, lines[3]:find(" │", 1, true) - 1))
	assert(
		rw1 == rw2 and rw2 == rw3,
		string.format("Ref truncated widths must align (%d, %d, %d):\n%s\n%s\n%s", rw1, rw2, rw3, lines[1], lines[2], lines[3])
	)
	assert_span(lines, marks, 1, "main", "Function", "truncated ref preserved")
	assert_span(lines, marks, 1, "0e6bb05", "Number", "truncated ref hash preserved")
	assert_span(lines, marks, 2, "ccccccc", "Number", "fallback hash preserved")

	-- Uniform-commit :G grep <rev> deduplicates repeated ref prefix and dims consecutive same-file matches.
	vim.o.columns = 160
	lines, marks = render_qf({
		title = ":Git grep handleError main",
		items = {
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/pkg/server.go", lnum = 10, col = 5, end_lnum = 10, end_col = 16, text = "    handleError(err)", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/pkg/server.go", lnum = 20, col = 5, end_lnum = 20, end_col = 16, text = "    handleError(nil)", valid = 1 },
		},
	})
	assert(vim.startswith(lines[1], "pkg/server.go |10:5|"), "Uniform grep must omit repeated ref prefix: " .. lines[1])
	assert_span(lines, marks, 1, "pkg/", "NonText", "grep dir line 1")
	assert_span(lines, marks, 1, "server.go", "Directory", "grep base line 1")
	assert_span(lines, marks, 2, "pkg/server.go", "NonText", "grep repeated path dimmed")
	assert_no_hl(lines, marks, 2, "Directory", "grep repeated path must not keep Directory")

	-- Mixed-commit :G grep keeps per-row ref and dims full repeated prefix on consecutive matches.
	lines, marks = render_qf({
		title = ":Git grep handleError",
		items = {
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/pkg/server.go", lnum = 10, col = 5, end_lnum = 10, end_col = 16, text = "    handleError(err)", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_a .. "/pkg/server.go", lnum = 20, col = 5, end_lnum = 20, end_col = 16, text = "    handleError(nil)", valid = 1 },
			{ filename = "fugitive:///repo/.git//" .. sha_b .. "/pkg/other.go", lnum = 5, col = 5, end_lnum = 5, end_col = 16, text = "    handleError(ok)", valid = 1 },
		},
	})
	assert(vim.startswith(lines[1], "main(0e6bb05):pkg/server.go"), "Mixed grep must keep ref prefix: " .. lines[1])
	assert_span(lines, marks, 1, "main", "Function", "mixed grep ref line 1")
	assert_span(lines, marks, 2, "main", "NonText", "mixed grep repeated ref dimmed")
	assert_span(lines, marks, 2, "0e6bb05", "NonText", "mixed grep repeated hash dimmed")
	assert_span(lines, marks, 2, "pkg/server.go", "NonText", "mixed grep repeated path dimmed")
	assert_no_hl(lines, marks, 2, "Function", "mixed grep repeated ref must not keep Function")

	-- :Gclog must NOT duplicate refs into prefix (refs are already in text via %d).
	lines, marks = render_qf({
		title = ":Gclog -n 1",
		items = {
			{
				filename = "fugitive:///repo/.git//" .. sha_a .. "/apis/mod.go",
				module = "0e6bb051:apis/mod.go",
				lnum = 0,
				col = 0,
				text = "2026-12-04 gh-liu     feat: test (HEAD -> main)",
				valid = 1,
			},
		},
	})
	assert(vim.startswith(lines[1], "0e6bb05:apis/mod.go │"), "Gclog must not duplicate ref in prefix: " .. lines[1])
	vim.cmd("delfunction FudiffRepoRefs")
	vim.g._ref_calls, vim.g._mock_refs = nil, nil

	print("All quickfixtextfunc tests passed")
end

local ok, err = xpcall(run, debug.traceback)
if not ok then
	io.stderr:write(err .. "\n")
	vim.cmd.cquit(1)
end
