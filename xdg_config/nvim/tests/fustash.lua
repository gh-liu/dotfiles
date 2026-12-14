-- Run from the repository root:
-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/fustash.lua
local api = vim.api
local repo_root = assert(vim.uv.fs_realpath(vim.fn.getcwd()))
local pack_lua_path = repo_root .. "/xdg_config/nvim/lua/liu/pack.lua"
local fudiff_vim_path = repo_root .. "/xdg_config/nvim/after/plugin/fudiff.vim"
local fustash_vim_path = repo_root .. "/xdg_config/nvim/after/plugin/fustash.vim"
local qftf_lua_path = repo_root .. "/xdg_config/nvim/after/plugin/quickfixtextfunc.lua"

local data_dir = vim.fn.stdpath("data")
local function find_plugin(name)
	local path = vim.fn.globpath(data_dir .. "/site/pack", "*/opt/" .. name, false, true)[1]
	assert(path and path ~= "", "Install " .. name .. " before running this test")
	return path
end

local fugitive_dir = find_plugin("vim-fugitive")

local function extract_git_vim_blocks(path)
	local text = table.concat(vim.fn.readfile(path), "\n")
	local git_start = assert(text:find("--====== git", 1, true), "Missing git section in pack.lua")
	local ui_start = assert(text:find("--====== ui", git_start, true), "Missing ui section in pack.lua")
	local section = text:sub(git_start, ui_start - 1)
	local blocks = {}
	for block in section:gmatch("vim%.cmd%(%[%[(.-)%]%]%)") do
		blocks[#blocks + 1] = block
	end
	assert(#blocks >= 1, "Expected the fugitive/ug vim.cmd block in pack.lua")
	return blocks
end

local git_blocks = extract_git_vim_blocks(pack_lua_path)

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
tmp = assert(vim.uv.fs_realpath(tmp))
local non_git = tmp .. "/non-git"
local work = tmp .. "/repo"
vim.fn.mkdir(non_git, "p")
vim.fn.mkdir(work, "p")

local function git(args, cwd)
	local res = vim.system(vim.list_extend({ "git" }, args), {
		cwd = cwd or work,
		env = {
			GIT_AUTHOR_NAME = "Test",
			GIT_COMMITTER_NAME = "Test",
			GIT_AUTHOR_EMAIL = "test@example.invalid",
			GIT_COMMITTER_EMAIL = "test@example.invalid",
			GIT_CONFIG_NOSYSTEM = "1",
			GIT_CONFIG_GLOBAL = "/dev/null",
		},
	}):wait()
	assert(res.code == 0, "git " .. table.concat(args, " ") .. " failed: " .. (res.stderr or ""))
	return vim.trim(res.stdout or "")
end

local function write_lines(rel, lines, root)
	local full = (root or work) .. "/" .. rel
	vim.fn.mkdir(vim.fs.dirname(full), "p")
	vim.fn.writefile(lines, full)
end

git({ "init", "-b", "main" })
write_lines("app.txt", { "line1", "line2", "line3" })
write_lines("staged.txt", { "base" })
git({ "add", "." })
git({ "commit", "-m", "initial commit" })
local head_sha = git({ "rev-parse", "HEAD" })

local child = vim.fn.jobstart({ vim.v.progpath, "--headless", "--embed", "--clean", "-i", "NONE", "-n" }, { rpc = true })
local function lua(code, ...)
	return vim.rpcrequest(child, "nvim_exec_lua", code, { ... })
end
local function input(keys)
	vim.rpcrequest(child, "nvim_input", api.nvim_replace_termcodes(keys, true, false, true))
	vim.wait(40)
	lua("return true")
end

local ok, err = pcall(function()
	lua(
		[[
		local non_git, fugitive_dir, fudiff_path, fustash_path, qftf_path, blocks = ...
		vim.o.timeoutlen = 5000
		vim.o.autoread = true
		vim.opt.runtimepath:prepend(vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(qftf_path))))
		vim.opt.runtimepath:prepend(fugitive_dir)
		vim.cmd("runtime! plugin/fugitive.vim")
		vim.cmd("packadd cfilter")
		vim.cmd.cd(non_git)
		for _, block in ipairs(blocks) do
			vim.cmd(block)
		end
		vim.cmd.source(fudiff_path)
		vim.cmd.source(qftf_path)
		vim.cmd.source(fustash_path)
	]],
		non_git,
		fugitive_dir,
		fudiff_vim_path,
		fustash_vim_path,
		qftf_lua_path,
		git_blocks
	)

	-- 1. fustash.vim must expose commands cleanly without leaking global helper functions.
	assert(lua("return vim.fn.exists(':Gcstash')") == 2, ":Gcstash command must exist")
	assert(lua("return vim.fn.exists(':Glstash')") == 2, ":Glstash command must exist")
	assert(lua("return package.loaded['liu._fustash'] == nil"), "fustash must be pure Vimscript")

	-- 2. Non-git directory and empty stash list must fail/notify cleanly without opening Quickfix.
	lua("vim.cmd('messages clear'); vim.cmd('Gcstash')")
	assert(lua("return vim.fn.getqflist({ winid = 0 }).winid") == 0, "Non-git Gcstash must not open qf")
	local non_git_msg = lua("return vim.fn.execute('messages')")
	assert(non_git_msg:find("not a git repository", 1, true), "Expected non-git error: " .. non_git_msg)

	lua("local dir, file = ...; vim.cmd.cd(dir); vim.cmd.edit(file)", work, work .. "/app.txt")
	lua("vim.cmd('messages clear'); vim.cmd('Gcstash')")
	assert(lua("return vim.fn.getqflist({ winid = 0 }).winid") == 0, "Empty Gcstash must not open qf")
	local empty_msg = lua("return vim.fn.execute('messages')")
	assert(empty_msg:find("no stashes", 1, true), "Expected empty stash notice: " .. empty_msg)

	-- Create three stashes:
	-- stash@{2}: staged + unstaged changes (for apply --index / apply tests)
	write_lines("staged.txt", { "base", "staged-change" })
	git({ "add", "staged.txt" })
	write_lines("app.txt", { "line1", "line2-from-index-stash", "line3" })
	git({ "stash", "push", "-m", "index-and-worktree" })
	local stash_index_sha = git({ "rev-parse", "stash@{0}" })

	-- stash@{1}: includes an untracked file (-u -> 3-parent commit)
	write_lines("app.txt", { "line1", "line2-untracked", "line3" })
	write_lines("extra_untracked.txt", { "brand new untracked file" })
	git({ "stash", "push", "-u", "-m", "with-untracked" })
	local stash_untracked_sha = git({ "rev-parse", "stash@{0}" })

	-- stash@{0}: simple change with TAB in subject for filter/drop/pop/parsing tests
	write_lines("app.txt", { "line1", "line2-top", "line3" })
	git({ "stash", "push", "-m", "top\tstash" })
	local stash_top_sha = git({ "rev-parse", "stash@{0}" })

	-- 3. Fugitive status buffer mappings: czm prefills `Git stash push -m ""` with cursor inside quotes, czl opens unified qf.
	lua("vim.cmd('G')")
	input("czm")
	assert(lua("return vim.fn.getcmdline()") == 'Git stash push -m ""', "czm cmdline mismatch")
	assert(lua("return vim.fn.getcmdpos()") == 20, "czm cursor must sit inside quotes")
	input("<Esc>")

	input("czl")
	local qf_info = lua([[
		local qf = vim.fn.getqflist({ winid = 0, title = 0, items = 1, context = 1 })
		return {
			winid = qf.winid,
			title = qf.title,
			count = #qf.items,
			texts = vim.tbl_map(function(i) return i.text end, qf.items),
			metas = vim.tbl_map(function(i) return i.user_data.fustash end, qf.items),
			has_ctx = type(qf.context) == "table" and type(qf.context.fustash) == "table",
		}
	]])
	assert(qf_info.winid > 0, "czl must open Quickfix window")
	assert(qf_info.title == ":Gcstash", "Expected title :Gcstash, got " .. qf_info.title)
	assert(qf_info.count == 3 and qf_info.has_ctx, "Expected 3 stashes with fustash context")
	assert(qf_info.metas[1].sha == stash_top_sha and qf_info.metas[1].ref == "stash@{0}")
	assert(qf_info.metas[1].subject:find("top\tstash", 1, true), "Subject must preserve embedded TAB: " .. qf_info.metas[1].subject)
	assert(qf_info.metas[2].sha == stash_untracked_sha and qf_info.metas[2].has_untracked == 1)
	assert(qf_info.texts[2]:find("[+u]", 1, true), "Untracked stash must show [+u] marker: " .. qf_info.texts[2])
	assert(qf_info.metas[3].sha == stash_index_sha and qf_info.metas[3].has_untracked == 0)

	-- Integration with fudiff.vim: Normal Us in Quickfix diffs stash parent..stash.
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status " .. head_sha .. ".." .. stash_top_sha,
		"Us on stash qf entry must diff from stash parent"
	)
	input("<Esc>")

	-- Integration with quickfixtextfunc.lua: rendered line shortens SHA and keeps date + stash@{0}.
	local qf_line1 = lua("return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]")
	assert(
		qf_line1:find(stash_top_sha:sub(1, 7) .. " │ ", 1, true) and qf_line1:find("stash@{0}", 1, true),
		"Unexpected rendered qf line: " .. qf_line1
	)

	-- 4. Glstash and Uz open Location list without clobbering Quickfix stack; 1Uz opens Quickfix.
	lua("vim.cmd('cclose'); vim.cmd('wincmd p')")
	lua("vim.cmd('Glstash')")
	local loc_title = lua("return vim.fn.getloclist(0, { title = 0 }).title")
	assert(loc_title == ":Glstash", "Expected Location list title :Glstash, got " .. loc_title)
	lua("vim.cmd('lclose'); vim.fn.setloclist(0, {}, 'f')")
	input("Uz")
	assert(lua("return vim.fn.getloclist(0, { title = 0 }).title") == ":Glstash", "Uz must open Location list :Glstash")
	lua("vim.cmd('lclose'); vim.fn.setloclist(0, {}, 'f')")
	input("UZ")
	assert(lua("return vim.fn.getloclist(0, { title = 0 }).title") == ":Glstash", "UZ must alias Uz to Location list :Glstash")
	lua("vim.cmd('lclose'); vim.fn.setqflist({}, 'f')")
	input("1Uz")
	assert(lua("return vim.fn.getqflist({ title = 0 }).title") == ":Gcstash", "1Uz must open Quickfix :Gcstash")
	lua("vim.cmd('cclose'); vim.fn.setqflist({}, 'f')")
	input("1UZ")
	assert(lua("return vim.fn.getqflist({ title = 0 }).title") == ":Gcstash", "1UZ must alias 1Uz to Quickfix :Gcstash")
	lua("vim.cmd('cclose')")

	-- 5. cza (apply --index) and czA (apply) sync open worktree buffers and index while keeping stash list intact.
	lua("vim.cmd.edit(...); vim.cmd('copen')", work .. "/app.txt")
	lua("vim.api.nvim_win_set_cursor(0, { 3, 0 })")
	input("cza")
	assert(
		lua("return vim.fn.getbufline(vim.fn.bufnr(...), 1, '$')[2]", work .. "/app.txt") == "line2-from-index-stash",
		"cza must reload open worktree buffer via checktime"
	)
	assert(git({ "diff", "--cached", "--name-only" }) == "staged.txt", "cza must restore staged index changes")
	assert(lua("return #vim.fn.getqflist()") == 3, "cza must keep stash entry in list")
	assert(lua("return vim.api.nvim_win_get_cursor(0)[1]") == 3, "cza must preserve cursor row")

	-- Reset worktree and verify czA applies without staging index changes.
	git({ "reset", "--hard", "HEAD" })
	lua("vim.cmd('silent! checktime')")
	lua("vim.api.nvim_win_set_cursor(0, { 3, 0 })")
	input("czA")
	assert(
		lua("return vim.fn.getbufline(vim.fn.bufnr(...), 1, '$')[2]", work .. "/app.txt") == "line2-from-index-stash",
		"czA must reload open worktree buffer"
	)
	assert(git({ "diff", "--cached", "--name-only" }) == "", "czA must not stage index changes")
	git({ "reset", "--hard", "HEAD" })
	lua("vim.cmd('silent! checktime')")

	-- 6. czp shows untracked file patch; czb pins the stash across reflog changes.
	lua("vim.api.nvim_win_set_cursor(0, { 2, 0 })")
	input("czp")
	local patch_lines = table.concat(lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"), "\n")
	assert(
		patch_lines:find("brand new untracked file", 1, true),
		"czp on [+u] stash must include untracked file contents"
	)
	lua("vim.cmd('bwipeout!'); vim.cmd('copen'); vim.api.nvim_win_set_cursor(0, { 2, 0 })")
	lua("vim.cmd('messages clear')")
	input("czb")
	write_lines("app.txt", { "line1", "line2-while-typing", "line3" })
	git({ "stash", "push", "-m", "while-typing" })
	assert(git({ "rev-parse", "stash@{1}" }) == stash_top_sha, "External push must shift the selected stash")
	local stashes_after_push = git({ "stash", "list", "--format=%H" })
	assert(
		lua("return vim.fn.getcmdline()") == "Git stash branch  " .. stash_untracked_sha,
		"czb must pin the selected SHA"
	)
	assert(lua("return vim.fn.getcmdpos()") == 18, "czb cursor must sit between `branch ` and SHA")
	input("from-stash<CR>")
	assert(git({ "branch", "--show-current" }) == "from-stash", "czb must create and switch to the named branch")
	assert(vim.fn.readfile(work .. "/app.txt")[2] == "line2-untracked", "Branch must apply the selected stash")
	assert(
		vim.fn.filereadable(work .. "/extra_untracked.txt") == 1,
		"Branch must restore the selected stash's untracked file"
	)
	assert(git({ "stash", "list", "--format=%H" }) == stashes_after_push, "Branch by SHA must not drop any stash")
	assert(lua("return vim.fn.execute('messages')"):find("will not be dropped automatically", 1, true))

	git({ "reset", "--hard", "HEAD" })
	assert(vim.fn.delete(work .. "/extra_untracked.txt") == 0)
	git({ "switch", "main" })
	git({ "stash", "drop", "stash@{0}" })
	lua("vim.cmd('silent! checktime'); vim.cmd('Gcstash')")

	-- 7. :Cfilter preserves user_data.fustash so czd still drops the targeted stash and prints recovery SHA.
	lua("vim.cmd('messages clear'); vim.cmd('Cfilter /with-untracked/')")
	assert(lua("return #vim.fn.getqflist()") == 1, "Cfilter must leave 1 matching stash")
	input("czd")
	local drop_msg = lua("return vim.fn.execute('messages')")
	assert(
		drop_msg:find("git stash store " .. stash_untracked_sha, 1, true),
		"czd must echo recovery SHA: " .. drop_msg
	)
	assert(lua("return #vim.fn.getqflist()") == 2, "czd must refresh list to 2 remaining stashes")

	-- 8. External stash drift must block czd and refresh list instead of dropping the wrong stash.
	write_lines("app.txt", { "line1", "line2-external", "line3" })
	git({ "stash", "push", "-m", "external-stash" })
	local external_sha = git({ "rev-parse", "stash@{0}" })
	lua("vim.cmd('messages clear'); vim.api.nvim_win_set_cursor(0, { 1, 0 })")
	input("czd")
	local drift_msg = lua("return vim.fn.execute('messages')")
	assert(drift_msg:find("changed externally", 1, true), "Expected drift warning: " .. drift_msg)
	assert(git({ "rev-parse", "stash@{0}" }) == external_sha, "Drift guard must not drop the externally added stash")
	assert(lua("return #vim.fn.getqflist()") == 3, "Drift guard must refresh list to include external stash")

	-- 9. Conflict on czO must surface conflict text, keep stash, and sync conflict markers to open buffer.
	write_lines("app.txt", { "line1", "line2-conflicting-commit", "line3" })
	git({ "add", "app.txt" })
	git({ "commit", "-m", "conflicting commit" })
	lua("vim.cmd('silent! checktime'); vim.cmd('messages clear'); vim.api.nvim_win_set_cursor(0, { 1, 0 })")
	input("czO")
	local conflict_msg = lua("return vim.fn.execute('messages')")
	assert(conflict_msg:find("CONFLICT", 1, true), "Conflict stderr/stdout must surface CONFLICT: " .. conflict_msg)
	assert(lua("return #vim.fn.getqflist()") == 3, "Conflicting pop must keep stash in list")
	local buf_text = table.concat(lua("return vim.fn.getbufline(vim.fn.bufnr(...), 1, '$')", work .. "/app.txt"), "\n")
	assert(buf_text:find("<<<<<<<", 1, true), "Open buffer must reload conflict markers after failed pop")
	git({ "reset", "--hard", head_sha })
	lua("vim.cmd('silent! checktime')")

	-- 10. Dropping/popping down to empty closes the Quickfix window cleanly.
	input("czd")
	assert(lua("return #vim.fn.getqflist()") == 2)
	input("czd")
	assert(lua("return #vim.fn.getqflist()") == 1)
	input("czO")
	assert(lua("return vim.fn.getqflist({ winid = 0 }).winid") == 0, "Popping last stash must close qf window")
	assert(git({ "stash", "list" }) == "", "All stashes must be consumed")

	-- 11. Non-fustash Quickfix lists must ignore cz* mappings safely.
	lua([[
		vim.fn.setqflist({}, ' ', {
			title = 'plain-qf',
			items = { { filename = ..., lnum = 1, text = 'hello' } },
		})
		vim.cmd('copen')
	]], work .. "/app.txt")
	lua("vim.cmd('messages clear')")
	input("czd")
	input("czr")
	assert(lua("return vim.fn.getqflist({ title = 0 }).title") == "plain-qf", "Plain qf must stay untouched")
	assert(vim.trim(lua("return vim.fn.execute('messages')")) == "", "Plain qf must not emit fustash messages")
end)

vim.fn.jobstop(child)
vim.fn.delete(tmp, "rf")

if not ok then
	error(err)
end
print("All fustash tests passed")
