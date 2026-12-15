-- Run from the repository root:
-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/fudiff.lua
local api = vim.api
local repo_root = assert(vim.uv.fs_realpath(vim.fn.getcwd()))
local pack_lua_path = repo_root .. "/xdg_config/nvim/lua/liu/pack.lua"
local fudiff_vim_path = repo_root .. "/xdg_config/nvim/after/plugin/fudiff.vim"

local data_dir = vim.fn.stdpath("data")
local function find_plugin(name)
	local path = vim.fn.globpath(data_dir .. "/site/pack", "*/opt/" .. name, false, true)[1]
	assert(path and path ~= "", "Install " .. name .. " before running this test")
	return path
end

local fugitive_dir = find_plugin("vim-fugitive")
local flagship_dir = find_plugin("vim-flagship")

-- Extract the vim.cmd([[ ... ]]) blocks from the git section of pack.lua
-- so tests exercise the real U* mappings without loading unrelated plugins.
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
local work = tmp .. "/repo"
local work_link = tmp .. "/repo-link"
vim.fn.mkdir(work, "p")
assert(vim.uv.fs_symlink(work, work_link), "Failed to create repo symlink")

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

-- Build a deterministic repository covering root commits, renames, special
-- filename characters, diverged histories, staged, and unstaged changes.
git({ "init", "-b", "main" })
local old_rel = "dir with space/old name.txt"
local new_rel = "dir with space/new | <name>.txt"
write_lines(old_rel, { "function alpha()", "  return 1", "end" })
git({ "add", "." })
git({ "commit", "-m", "initial root commit" })
local root_sha = git({ "rev-parse", "HEAD" })
local empty_tree = git({ "hash-object", "-t", "tree", "/dev/null" })

git({ "checkout", "-b", "side" })
write_lines("side.txt", { "side branch" })
git({ "add", "." })
git({ "commit", "-m", "diverged side commit" })
local side_sha = git({ "rev-parse", "HEAD" })

git({ "checkout", "main" })
git({ "mv", old_rel, new_rel })
write_lines(new_rel, { "function alpha()", "  return 2", "end" })
git({ "add", "." })
git({ "commit", "-m", "rename and edit" })
local c2_sha = git({ "rev-parse", "HEAD" })

write_lines(new_rel, { "function alpha()", "  return 3", "end" })
git({ "add", "." })
git({ "commit", "-m", "third commit" })
local c3_sha = git({ "rev-parse", "HEAD" })

write_lines(new_rel, { "function alpha()", "  return 4", "end" })
git({ "add", new_rel })
write_lines(new_rel, { "function alpha()", "  return 5", "end" })

local child = vim.fn.jobstart({ vim.v.progpath, "--headless", "--embed", "--clean", "-i", "NONE", "-n" }, { rpc = true })
local function lua(code, ...)
	return vim.rpcrequest(child, "nvim_exec_lua", code, { ... })
end
local function input(keys)
	vim.rpcrequest(child, "nvim_input", api.nvim_replace_termcodes(keys, true, false, true))
	vim.wait(40)
	lua("return true")
end
local function position()
	return lua("return { vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0) }")
end
local function diff_wins()
	return lua([[
		local out = {}
		for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
			if vim.wo[w].diff then
				out[#out + 1] = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w))
			end
		end
		return out
	]])
end
local function eval_statusline()
	return lua([[return vim.api.nvim_eval_statusline(vim.o.statusline, { highlights = true })]])
end

local ok, err = pcall(function()
	lua(
		[[
		local work, fugitive_dir, flagship_dir, fudiff_path, blocks = ...
		vim.o.columns = 160
		vim.o.laststatus = 3
		vim.o.showtabline = 2
		vim.o.timeoutlen = 5000
		vim.opt.runtimepath:prepend(fugitive_dir)
		vim.opt.runtimepath:prepend(flagship_dir)
		vim.cmd("runtime! plugin/fugitive.vim")
		vim.cmd("runtime! plugin/flagship.vim")
		vim.cmd("packadd cfilter")
		vim.cmd.cd(work)
		for _, block in ipairs(blocks) do
			vim.cmd(block)
		end
		vim.cmd.source(fudiff_path)
		vim.cmd("call flagship#enter()")
		vim.o.statusline = "%!flagship#statusline()"
	]],
		work,
		fugitive_dir,
		flagship_dir,
		fudiff_vim_path,
		git_blocks
	)

	-- 1. 1Ub / 1UB must not register '1' as a Normal-mode mapping prefix,
	-- and fudiff.vim must export only FudiffQfDiffTarget() and FudiffRepoRefs().
	assert(lua("return vim.fn.maparg('1Ub', 'n')") == "", "1Ub must not be mapped separately")
	assert(lua("return vim.fn.maparg('1UB', 'n')") == "", "1UB must not be mapped separately")
	assert(lua("return vim.fn.mapcheck('1', 'n')") == "", "Digit 1 must not be a Normal-mode prefix")
	assert(lua("return vim.fn.exists('*FudiffQfDiffTarget')") == 1, "FudiffQfDiffTarget must exist")
	assert(lua("return vim.fn.exists('*FudiffRepoRefs')") == 1, "FudiffRepoRefs must exist")
	assert(lua("return vim.fn.exists(':Fudiff')") == 0, ":Fudiff command must not exist")
	assert(lua("return vim.fn.exists('*FugitiveQfReviewContext')") == 0, "FugitiveQfReviewContext must not be global")
	assert(lua("return vim.fn.exists('*FugitiveQfDiffOpen')") == 0, "FugitiveQfDiffOpen must not be global")
	assert(lua("return vim.fn.exists('*FugitiveCommitUsCmd')") == 0, "FugitiveCommitUsCmd must not be global")
	assert(lua("return vim.fn.exists('*LiuFugitiveToggle') + vim.fn.exists('*LiuFugitiveCommit')") == 0)
	input("g ")
	assert(lua("return vim.b.fugitive_type") == "index", "g<Space> must open Fugitive status")
	assert(lua("return vim.fn.maparg('Uc', 'n', false, true).buffer") == 1, "status must have its own Uc mapping")
	input("g ")
	assert(lua("return vim.b.fugitive_type or ''") ~= "index", "g<Space> must close Fugitive status")
	assert(lua("return vim.fn.maparg('<Plug>(fudiff-qf-difftool)', 'n')") ~= "", "<Plug>(fudiff-qf-difftool) Normal must exist")
	assert(lua("return vim.fn.maparg('<Plug>(fudiff-qf-difftool)', 'x')") ~= "", "<Plug>(fudiff-qf-difftool) Visual must exist")
	assert(lua("return vim.fn.maparg('<Plug>(fudiff-commit-difftool)', 'n')") ~= "", "<Plug>(fudiff-commit-difftool) must exist")

	-- Only the current entries matter, even after filtering, splitting or revisiting a list.
	lua([[
		local f = vim.fn
		vim.cmd('tab split')
		vim.cmd('G! difftool --name-status HEAD')
		vim.cmd('cfirst')
		local peer = f.FudiffQfDiffTarget()
		assert(peer ~= '')
		vim.cmd('0G! difftool --name-status')
		vim.cmd('Lfilter /no-such-entry/')
		vim.cmd('lclose')
		vim.cmd('cclose')
		assert(f.FudiffQfDiffTarget() == peer, 'Empty LL must allow the existing QF')
		for _, split in ipairs({'split', 'tab split'}) do
			vim.cmd(split)
			assert(f.FudiffQfDiffTarget() == peer, split .. ': copied empty LL masked QF')
			vim.cmd('close')
		end
		vim.cmd('tab split')
		vim.cmd('G! difftool --name-status')
		vim.cmd('tabclose')
		assert(f.FudiffQfDiffTarget():find('//0/', 1, true))
		vim.cmd('colder')
		for _ = 1, vim.o.chistory + 1 do vim.cmd('Cfilter /new/') end
		assert(f.FudiffQfDiffTarget() == peer, 'Filtered historical peer must still work')
		local item = f.getqflist()[1]
		item.user_data = {fugitive_peer=item.user_data.fugitive_peer}
		f.setqflist({{bufnr=f.bufadd('other.txt'), lnum=1}, item}, ' ')
		assert(f.FudiffQfDiffTarget() == '', 'Do not search non-current rows')
		f.setqflist({}, 'a', {idx=2})
		assert(f.FudiffQfDiffTarget() == peer, 'A peer needs no origin metadata')
		vim.cmd('Gclog!')
		vim.cmd('Gllog!')
		vim.cmd('lclose')
		vim.cmd('copen')
	]])
	input("Us<CR>")
	lua("vim.cmd('cfirst')")
	input("Ud")
	assert(#diff_wins() == 2, "A new review created in quickfix must reach the file window")
	input("Uq")
	lua("vim.cmd('tabclose')")

	-- Pending cleanup must not run on unrelated command lines or idle events.
	local function assert_no_pending_hooks()
		lua([[
			for _, hook in ipairs(vim.api.nvim_get_autocmds({group='Fudiff'})) do
				assert(hook.event ~= 'SafeState' and hook.event ~= 'CmdlineLeave', hook.event .. ' still armed')
			end
		]])
	end
	assert_no_pending_hooks()
	lua([[
		vim.cmd('tab split')
		vim.cmd('G! difftool --name-status HEAD')
		vim.cmd('cfirst')
		-- Drop the entire queued command before CmdlineEnter.
		vim.keymap.set('n', 'Z', function()
			vim.fn.FudiffQfDiffTarget('invoke')
			while vim.fn.getchar(0) ~= 0 do end
		end, {buffer=true})
	]])
	input("Z")
	assert(#diff_wins() == 0)
	assert_no_pending_hooks()
	lua([[
		vim.keymap.del('n', 'Z', {buffer=true})
		-- Abort and immediately replay against another peer, with no idle gap.
		vim.api.nvim_create_autocmd('CmdlineEnter', {once=true, callback=function()
			while vim.fn.getchar(0) ~= 0 do end
			local replay = ":G! difftool --name-status\r:cfirst\r:call FudiffQfDiffTarget('repeat')\r"
			vim.api.nvim_feedkeys(string.char(27) .. replay, 'ni', false)
		end})
	]])
	input("Ud")
	assert(#diff_wins() == 2, "An immediate replay must not consume an aborted selection")
	input("Uq")
	assert_no_pending_hooks()
	lua("vim.cmd('G! difftool --name-status HEAD'); vim.cmd('cfirst')")

	-- Interrupt after selection but before the queued command executes.
	for _, key in ipairs({ 3, 27 }) do
		lua(
			[[
			local key = ...
			vim.api.nvim_create_autocmd('CmdlineEnter', {once=true, callback=function()
				while vim.fn.getchar(0) ~= 0 do end
				vim.api.nvim_feedkeys(string.char(key), 'ni', false)
			end})
		]],
			key
		)
		input("Ud")
		assert(#diff_wins() == 0, "Interrupted Ud must not open a diff")
		assert_no_pending_hooks()
		if key == 3 then
			lua("vim.cmd('G! difftool --name-status'); vim.cmd('cfirst'); vim.fn.FudiffQfDiffTarget('repeat')")
			assert(#diff_wins() == 2, "First replay after interruption must succeed")
			input("Uq")
			lua("vim.cmd('G! difftool --name-status HEAD'); vim.cmd('cfirst')")
		else
			lua("vim.cmd('0G! difftool --name-status'); vim.cmd('lfirst')")
			input("@:2<CR>")
			local wins = diff_wins()
			assert(#wins == 2 and wins[1]:find("//0/", 1, true), "Replay must ask again even if the old peer is valid")
			input("Uq")
		end
	end
	lua("vim.cmd('tabclose')")

	-- A queued selection belongs to the initiating window only.
	local origin_win = lua([[
		vim.cmd('tab split')
		vim.cmd('G! difftool --name-status HEAD')
		vim.cmd('cfirst')
		vim.cmd('cclose')
		vim.cmd('vsplit')
		vim.api.nvim_create_autocmd('CmdlineLeave', {once=true, callback=function()
			vim.cmd('wincmd w')
		end})
		return vim.api.nvim_get_current_win()
	]])
	input("Ud")
	assert(origin_win ~= lua("return vim.api.nvim_get_current_win()") and #diff_wins() == 0)
	assert_no_pending_hooks()
	input("@:")
	assert(#diff_wins() == 2, "Normal replay must work in the new window")
	input("Uq")
	lua("vim.cmd('tabclose')")

	-- 2. 1Us opens quickfix without jumping; filtered renames still auto-open via Ud.
	lua("vim.cmd.edit(vim.fn.fnameescape(...)); vim.api.nvim_win_set_cursor(0, { 2, 2 })", work .. "/" .. new_rel)
	local start_view = lua("return { vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0) }")
	lua("vim.cmd('messages clear')")
	input("1Us" .. root_sha .. ".." .. c2_sha .. "<CR>")
	local review = lua("return vim.fn.getqflist({ size = 0, winid = 0 })")
	assert(review.size > 0 and review.winid > 0, "1Us must populate and open quickfix")
	local review_view = lua("return { vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0) }")
	assert(vim.deep_equal(review_view, start_view), "Us must not jump to the first quickfix entry")
	lua("vim.cmd('Cfilter /new/')")
	lua("vim.cmd('cfirst')")
	input("Ud")
	local wins = diff_wins()
	assert(#wins == 2, "Expected 2 diff windows after Ud on filtered rename, got " .. vim.inspect(wins))
	assert(wins[1]:find(root_sha .. "/" .. old_rel, 1, true), "Left diff pane must be old renamed path: " .. wins[1])
	assert(wins[2]:find(c2_sha .. "/" .. new_rel, 1, true), "Right diff pane must be new path: " .. wins[2])
	local msgs = lua("return vim.fn.execute('messages')")
	assert(not msgs:find("Diff peer:", 1, true), "Ud must not emit Diff peer echomsg: " .. msgs)

	-- Statusline DiffFlag for commit <-> commit highlights the focused side, shows qf progress, and dims '→' / '│'.
	local sl = eval_statusline()
	local expected_commits = "[1/1 │ " .. root_sha:sub(1, 7) .. " → " .. c2_sha:sub(1, 7) .. "]"
	assert(sl.str:find(expected_commits, 1, true), "Expected " .. expected_commits .. " in statusline: " .. sl.str)
	local arrow_hl_ok, pipe_hl_ok = false, false
	for idx, hl in ipairs(sl.highlights or {}) do
		if hl.group == "NonText" then
			local next_hl = sl.highlights[idx + 1]
			local stop = next_hl and next_hl.start or #sl.str
			local seg = sl.str:sub(hl.start + 1, stop)
			if seg == "→" then
				arrow_hl_ok = true
			elseif seg == "│" then
				pipe_hl_ok = true
			end
		end
	end
	assert(arrow_hl_ok and pipe_hl_ok, "DiffFlag '→' and '│' separators must use NonText fallback highlight: " .. vim.inspect(sl))

	-- Ud while already in diff mode refreshes diff without creating a 3rd window.
	input("Ud")
	assert(#diff_wins() == 2, "Ud in diff mode must keep 2 diff windows")
	input("Uq")
	assert(#diff_wins() == 0, "Uq must close diff mode")

	-- 1Ud prefills @~1 cmdline.
	input("1Ud")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! @~1", "1Ud cmdline mismatch")
	input("<Esc>")

	-- Location-list review can use a different peer for the same file without changing quickfix.
	lua([[
		vim.cmd("G! difftool --name-status HEAD")
		vim.cmd("Cfilter /new/")
		vim.fn.setqflist({ vim.fn.getqflist()[1] }, "a") -- Distinguish qf progress from loclist progress.
		vim.cmd("cfirst")
		vim.cmd("tab split")
	]])
	local qf_before = lua("return vim.fn.getqflist({ id = 0, idx = 0, items = 1 })")
	local qf_peer = lua("return vim.fn.FudiffQfDiffTarget()")
	assert(qf_peer:find(c3_sha, 1, true), "Quickfix must initially point to HEAD")
	input("Us HEAD<CR>")
	lua("vim.cmd('lfirst')")
	input("Ud<Esc>")
	local identical_wins = diff_wins()
	assert(#identical_wins == 2 and identical_wins[1]:find(c3_sha, 1, true), "Identical peers must open without prompting")
	assert(eval_statusline().str:find("[1/1 │", 1, true), "Identical peers must use local progress")
	lua("vim.cmd('Lfilter /no-such-entry/'); vim.cmd('lclose')")
	for _ = 1, 2 do
		assert(eval_statusline().str:find("[1/2 │", 1, true), "Copied LL in peer pane must not mask QF")
		lua("vim.cmd('wincmd w')")
	end
	lua("vim.cmd('lolder')")
	input("Uq")

	input("Us")
	assert(lua("return vim.fn.getcmdline()") == "0Git! difftool --name-status ", "Us must prefill location-list difftool")
	input("<CR>")
	local original_loc_id = lua("return vim.fn.getloclist(0, { id = 0 }).id")
	assert(original_loc_id > 0, "Us must populate location list")
	lua("vim.cmd('Lfilter /new/'); vim.cmd('lfirst')")
	local filtered_loc_id = lua("return vim.fn.getloclist(0, { id = 0 }).id")
	assert(filtered_loc_id ~= original_loc_id, "Lfilter must create a new list")
	local original_command = lua("return vim.fn.getreg(':')")
	local loc_before = lua("return vim.fn.getloclist(0, { id = 0, idx = 0, items = 1 })")
	for _, cancel in ipairs({ "<Esc>", "<CR>" }) do
		input("Ud" .. cancel)
		assert(#diff_wins() == 0, "Cancelling ambiguous Ud must not open a diff")
		assert(lua("return vim.fn.getreg(':')") == original_command, "Cancellation must not overwrite @:")
		assert(vim.deep_equal(lua("return vim.fn.getloclist(0, { id = 0, idx = 0, items = 1 })"), loc_before), "Cancellation must leave loclist unchanged")
	end

	lua("vim.cmd('cfirst')") -- Same window and buffer, with a different valid peer.
	input("Ud1<CR>")
	local qf_wins = diff_wins()
	assert(#qf_wins == 2 and qf_wins[1]:find(c3_sha, 1, true), "Choice 1 must open the quickfix peer")
	assert(eval_statusline().str:find("[1/2 │", 1, true), "Quickfix choice must show quickfix progress")
	input("Uq")

	lua("vim.cmd('lfirst')")
	local repeat_command = lua("return vim.fn.getreg(':')")
	input("@:<Esc>")
	assert(#diff_wins() == 0 and lua("return vim.fn.getreg(':')") == repeat_command, "Cancelling replay must preserve @:")
	input("@:2<CR>")
	local loc_wins = diff_wins()
	assert(#loc_wins == 2 and loc_wins[1]:find("//0/", 1, true), "Replaying Ud must ask again and open the selected loclist peer")
	for _ = 1, 2 do
		local sl_loc = eval_statusline().str
		assert(sl_loc:find("[1/1 │ INDEX → WORKTREE]", 1, true), "Both panes must show loclist progress: " .. sl_loc)
		lua([[
			for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
				if win ~= vim.api.nvim_get_current_win() and vim.wo[win].diff then
					vim.api.nvim_set_current_win(win)
					break
				end
			end
		]])
	end
	input("Uq")
	for _, history in ipairs({ "lolder", "lnewer" }) do
		lua("vim.cmd(...); vim.cmd('lfirst')", history)
		input("Ud2<CR>")
		local history_wins = diff_wins()
		assert(#history_wins == 2 and history_wins[1]:find("//0/", 1, true), history .. " must recover the loclist peer")
		input("Uq")
	end
	lua("vim.fn.setloclist(0, {}, ' ', { items = {{ bufnr = vim.api.nvim_get_current_buf(), lnum = 1 }} })")
	assert(lua("return vim.fn.FudiffQfDiffTarget()") == qf_peer, "Non-review LL must not mask quickfix")
	lua("vim.cmd('lolder'); vim.cmd('lfirst')")
	lua("vim.cmd('Lfilter /no-such-review-entry/')")
	for _, mapping in ipairs({ "Ud", "@:", "@@" }) do
		input(mapping)
		local wins = diff_wins()
		assert(#wins == 2 and wins[1]:find(c3_sha, 1, true), mapping .. " must use QF with empty LL")
		input("Uq")
	end
	lua("vim.cmd('Cfilter /no-such-review-entry/')")
	local last_review_command = lua("return vim.fn.getreg(':')")
	for _, mapping in ipairs({ "Ud", "@:", "@@" }) do
		input(mapping)
		assert(#diff_wins() == 0 and lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ")
		input("<Esc>")
		assert(lua("return vim.fn.getreg(':')") == last_review_command, mapping .. " fallback cancellation must preserve @:")
	end
	lua("vim.cmd('colder')")

	-- An authoritative context determines progress even without user_data.
	lua([[
		vim.cmd('0G! difftool --name-status')
		vim.cmd('lfirst')
		local list = vim.fn.getloclist(0, { id = 0, idx = 0, items = 1 })
		list.items[list.idx].user_data = nil
		vim.fn.setloclist(0, {}, 'r', { id = list.id, idx = list.idx, items = list.items })
	]])
	input("Ud2<CR>")
	local context_wins = diff_wins()
	assert(#context_wins == 2 and context_wins[1]:find("//0/", 1, true), "Context-only entry must open the index peer")
	assert(eval_statusline().str:find("[1/1 │ INDEX → WORKTREE]", 1, true), "Context-only entry must show progress")
	lua([[
		local list = vim.fn.getloclist(0, { id = 0, idx = 0, context = 1, items = 1 })
		local old_peer = list.context.items[list.idx].diff[1].filename
		list.items[list.idx].user_data = { fugitive_peer = old_peer }
		list.context.items[list.idx].diff[1].filename = vim.fn.getqflist()[1].user_data.fugitive_peer
		vim.fn.setloclist(0, {}, 'r', { id = list.id, idx = list.idx, context = list.context, items = list.items })
	]])
	assert(vim.deep_equal(diff_wins(), context_wins), "Changing list context must not change the open diff")
	assert(not eval_statusline().str:find("1/1 │", 1, true), "Stale user_data must not restore progress after the context changes")
	input("Uq")
	assert(vim.deep_equal(lua("return vim.fn.getqflist({ id = 0, idx = 0, items = 1 })"), qf_before), "Location review must leave quickfix unchanged")
	lua("vim.cmd('tabclose')")
	assert(lua("return vim.fn.FudiffQfDiffTarget()") == qf_peer, "Other windows must keep using quickfix")

	-- 3. Unstaged (INDEX->WORKTREE) and staged (commit->INDEX) diffs + DiffFlag.
	lua("vim.cmd('G difftool --name-status')")
	lua("vim.cmd('cfirst')")
	input("Ud")
	local unstaged_wins = diff_wins()
	assert(#unstaged_wins == 2, "Expected 2 diff windows for unstaged Ud")
	assert(unstaged_wins[1]:find("//0/" .. new_rel, 1, true), "Unstaged peer must be stage 0: " .. unstaged_wins[1])
	local sl_unstaged = eval_statusline().str
	assert(sl_unstaged:find("[1/1 │ INDEX → WORKTREE]", 1, true), "Expected [1/1 │ INDEX → WORKTREE], got: " .. sl_unstaged)
	input("Uq")

	lua("vim.cmd('G difftool --name-status --cached')")
	lua("vim.cmd('cfirst')")
	input("Ud")
	local sl_staged = eval_statusline().str
	local expected_staged = "[1/1 │ main → INDEX]"
	assert(sl_staged:find(expected_staged, 1, true), "Expected " .. expected_staged .. ", got: " .. sl_staged)
	input("Uq")

	-- 4. DiffFlag rejects two plain worktree files in the same repo, and accepts symlinked git_dir.
	lua([[
		local work, new_rel = ...
		vim.cmd("tabnew")
		vim.cmd.edit(work .. "/" .. new_rel)
		vim.cmd("diffthis")
		vim.cmd("rightbelow vnew")
		vim.cmd.edit(work .. "/plain.txt")
		vim.b.git_dir = work .. "/.git"
		vim.cmd("diffthis")
	]], work, new_rel)
	local sl_plain = eval_statusline().str
	assert(not sl_plain:find("WORKTREE", 1, true), "Two plain worktree files must not render DiffFlag: " .. sl_plain)
	lua("vim.cmd('tabclose!')")

	lua([[
		local work, work_link, new_rel = ...
		vim.cmd("tabnew")
		vim.cmd.edit("fugitive://" .. work .. "/.git//0/" .. new_rel)
		vim.cmd("diffthis")
		vim.cmd("rightbelow vnew")
		vim.cmd.edit(work_link .. "/" .. new_rel)
		local orig_dir = vim.b.git_dir
		vim.b.git_dir = work_link .. "/.git"
		vim.cmd("diffthis")
		vim.g._orig_dir = orig_dir
	]], work, work_link, new_rel)
	local sl_sym = eval_statusline().str
	assert(sl_sym:find("[INDEX → WORKTREE]", 1, true), "Staged QF must not match unstaged diff: " .. sl_sym)
	lua("vim.b.git_dir = vim.g._orig_dir; vim.cmd('tabclose!')")

	-- 5. Ud without a quickfix peer falls back to interactive :Gvdiffsplit! cmdline without clobbering @:.
	lua("vim.fn.setqflist({}, ' ', { items = {} }); vim.cmd.edit(...)", work .. "/" .. new_rel)
	input("Ud")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ", "Ud without peer must prefill :Gvdiffsplit! ")
	input("<Esc>")
	assert(lua("return vim.fn.getreg(':')"):find("FudiffQfDiffTarget('repeat')", 1, true), "Ud without peer must not clobber @: before <CR>")
	input("@:")
	assert(#diff_wins() == 0 and lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ", "@: without a peer must prefill without opening the native diff")
	input("<CR>")
	assert(#diff_wins() == 2, "Confirming the fallback must open Fugitive's default diff")
	input("Uq")

	-- 6. Quickfix Normal & Visual Us (root commit, forward/reverse selection, diverged branches).
	lua("vim.cmd('Gclog --reverse')")
	lua("vim.cmd('copen')")
	-- Line 1 = root_sha, Line 2 = c2_sha, Line 3 = c3_sha.
	lua("vim.api.nvim_win_set_cursor(0, { 1, 0 })")
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status " .. empty_tree .. ".." .. root_sha,
		"qf Normal Us on root commit must diff from empty tree"
	)
	input("<Esc>")

	lua("vim.api.nvim_win_set_cursor(0, { 2, 0 })")
	input("VjUs")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status " .. root_sha .. ".." .. c3_sha,
		"qf Visual Us forward must include oldest selected commit"
	)
	input("<Esc>")

	lua("vim.api.nvim_win_set_cursor(0, { 3, 0 })")
	input("VkUs")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status " .. root_sha .. ".." .. c3_sha,
		"qf Visual Us reverse must normalize oldest..newest and include oldest"
	)
	input("<Esc>")

	-- Diverged histories in quickfix: keep selection order without inverting.
	lua([[
		local work, c3, side = ...
		vim.fn.setqflist({}, " ", {
			items = {
				{ filename = "fugitive://" .. work .. "/.git//" .. c3, lnum = 1, text = "c3" },
				{ filename = "fugitive://" .. work .. "/.git//" .. side, lnum = 1, text = "side" },
			},
		})
		vim.cmd("copen")
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]], work, c3_sha, side_sha)
	input("VjUs")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status " .. c3_sha .. ".." .. side_sha,
		"Diverged Visual Us must preserve selection order"
	)
	input("<Esc>")
	lua("vim.cmd('cclose')")

	-- 7. FugitiveCommit and FugitiveBlob Us infer the commit range; no count targets the location list.
	lua("vim.cmd('Gedit ' .. ...)", root_sha)
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "0Git! difftool --name-status " .. empty_tree .. ".." .. root_sha,
		"FugitiveCommit Us on root commit must use empty tree base in the location list"
	)
	input("<Esc>")
	input("1Us")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status " .. empty_tree .. ".." .. root_sha,
		"1Us in a commit buffer must target quickfix"
	)
	input("<Esc>")

	lua("vim.cmd('Gedit ' .. ...)", root_sha .. ":" .. vim.fn.fnameescape(old_rel))
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "0Git! difftool --name-status " .. empty_tree .. ".." .. root_sha,
		"FugitiveBlob Us on root commit must use empty tree base in the location list"
	)
	input("<Esc>")

	-- 8. Um works on both worktree files with spaces/special chars and fugitive:// blob buffers, with <C-U>.
	lua("vim.api.nvim_win_set_cursor(0, { 1, 10 })") -- cursor on 'alpha' in root_sha blob
	input("2Um")
	local um_blob = lua("return vim.fn.getcmdline()")
	assert(
		um_blob:find("-L :alpha:dir\\ with\\ space/old\\ name.txt", 1, true)
			and not um_blob:find("fugitive://", 1, true)
			and not um_blob:find("^%.", 1),
		"Um on FugitiveBlob must use escaped repo path without count range: " .. um_blob
	)
	input("<Esc>")

	lua("vim.cmd.edit(...); vim.api.nvim_win_set_cursor(0, { 1, 10 })", work .. "/" .. new_rel)
	input("Um")
	local um_wt = lua("return vim.fn.getcmdline()")
	assert(
		um_wt:find("-L :alpha:dir\\ with\\ space/new\\ \\|\\ \\<name>.txt", 1, true)
			and not um_wt:find(work, 1, true),
		"Um on worktree file must use escaped repo-relative path: " .. um_wt
	)
	input("<Esc>")

	-- 9. Uc copies this file's subject. Uf prefills its fixup target without a range.
	assert(lua("return vim.fn.maparg('Uf', 'n')") ~= "", "Uf must be mapped")
	assert(lua("return vim.fn.maparg('Ucn', 'n')") == "", "Ucn must not exist")
	local uc_expr = lua("return vim.fn.maparg('Uc', 'n', false, true)")
	assert(uc_expr and uc_expr.expr == 1, "Uc must be an <expr> mapping")
	local uc = lua("return vim.fn.eval(vim.fn.maparg('Uc', 'n'))")
	assert(uc:find("G commit", 1, true) and uc:find("third commit", 1, true), uc)
	assert(uc_expr.rhs:find("v:count", 1, true) and uc_expr.rhs:find("no-verify", 1, true), uc_expr.rhs)
	assert(lua("return vim.fn.maparg('UC', 'n')") == "Uc", "UC must alias Uc")
	input("2Uf")
	local fixup_cmd = lua("return vim.fn.getcmdline()")
	assert(fixup_cmd == "G commit --fixup=" .. c3_sha:sub(1, 7), "2Uf must prefill fixup without range: " .. fixup_cmd)	input("<Esc>")
	input("UF")
	assert(lua("return vim.fn.getcmdline()") == fixup_cmd, "UF must keep the uppercase alias convention")
	input("<Esc>")

	lua("vim.v.errmsg = ''")
	input("2Ue")
	assert(lua("return vim.v.errmsg") == "", "2Ue must not throw E481: " .. lua("return vim.v.errmsg"))

	assert(lua("return vim.fn.maparg('Uu', 'n') .. vim.fn.maparg('UU', 'n')") == "", "Uu and UU must not be mapped")

	-- 10. 1Ub / 2Ub via folded Ub mapping (test expression resolution directly).
	lua([[
		local rhs_0 = vim.fn.maparg("Ub", "n", false, true)
		assert(rhs_0 and rhs_0.expr == 1, "Ub must be an <expr> mapping")
	]])
	-- Verify 1Ub and 1UB jump straight to the introducing commit for the current line.
	lua("vim.cmd.edit(...); vim.api.nvim_win_set_cursor(0, { 1, 0 })", work .. "/" .. new_rel)
	input("1Ub")
	vim.wait(150)
	local bname = lua("return vim.api.nvim_buf_get_name(0)")
	assert(bname:find(root_sha, 1, true), "1Ub must jump to introducing commit " .. root_sha .. ", got: " .. bname)

	lua("vim.cmd.edit(...); vim.api.nvim_win_set_cursor(0, { 1, 0 })", work .. "/" .. new_rel)
	input("1UB")
	vim.wait(150)
	local bname_upper = lua("return vim.api.nvim_buf_get_name(0)")
	assert(bname_upper:find(root_sha, 1, true), "1UB must jump to introducing commit " .. root_sha .. ", got: " .. bname_upper)

	-- 11. All tracked changes (`HEAD`), uppercase `UD` alias, and `colder`/`cnewer` history navigation.
	lua("vim.cmd('G difftool --name-status HEAD'); vim.cmd('cfirst')")
	input("UD")
	local head_wins = diff_wins()
	assert(#head_wins == 2, "Expected 2 diff windows for HEAD UD, got " .. vim.inspect(head_wins))
	assert(head_wins[1]:find(c3_sha .. "/" .. new_rel, 1, true), "HEAD UD left pane must be HEAD commit: " .. head_wins[1])
	input("Uq")
	assert(#diff_wins() == 0, "Uq must close HEAD diff")

	lua("vim.cmd('G difftool --name-status ' .. ...)", root_sha .. ".." .. c2_sha)
	lua("vim.cmd('Cfilter /new/'); vim.cmd('cfirst')")
	local peer_filtered = lua("return vim.fn.FudiffQfDiffTarget()")
	assert(peer_filtered ~= "", "Filtered qf must retain peer")
	lua("vim.cmd('colder'); vim.cmd('cfirst')")
	local peer_older = lua("return vim.fn.FudiffQfDiffTarget()")
	assert(peer_older ~= "", "colder qf must retain peer")
	lua("vim.cmd('cnewer'); vim.cmd('cfirst')")
	local peer_newer = lua("return vim.fn.FudiffQfDiffTarget()")
	assert(peer_newer == peer_filtered, "cnewer qf must restore filtered peer")

	-- 12. Added (A), deleted (D), special chars (%, $, !, [, ]), and merge commits.
	local special_rel = "extra/a%b$c![1].txt"
	write_lines(special_rel, { "special v1" })
	write_lines("ephemeral.txt", { "ephemeral" })
	git({ "add", special_rel, "ephemeral.txt" })
	git({ "commit", "-m", "add special and ephemeral" })
	local c4_sha = git({ "rev-parse", "HEAD" })

	write_lines(special_rel, { "special v2" })
	git({ "rm", "ephemeral.txt" })
	write_lines("added_later.txt", { "added later" })
	git({ "add", special_rel, "added_later.txt" })
	git({ "commit", "-m", "edit special, delete ephemeral, add file" })
	local c5_sha = git({ "rev-parse", "HEAD" })

	git({ "merge", "--no-ff", "side", "-m", "merge side branch" })
	local merge_sha = git({ "rev-parse", "HEAD" })

	lua("vim.cmd('G difftool --name-status ' .. ...)", c4_sha .. ".." .. c5_sha)
	local c5_items = lua("return vim.fn.getqflist()")
	assert(#c5_items == 3, "Expected 3 items (A/D/M) in c4..c5, got " .. #c5_items)
	for i = 1, #c5_items do
		lua("vim.cmd('cc ' .. ...)", i)
		input("Ud")
		local dw = diff_wins()
		assert(#dw == 2, "Expected 2 diff windows for c4..c5 item " .. i .. " (" .. c5_items[i].text .. ")")
		local sl_prog = eval_statusline().str
		local exp_prog = "[" .. i .. "/3 │ " .. c4_sha:sub(1, 7) .. " → " .. c5_sha:sub(1, 7) .. "]"
		assert(sl_prog:find(exp_prog, 1, true), "Expected " .. exp_prog .. " in statusline, got: " .. sl_prog)
		if i == 2 then
			-- Focusing the left (peer) diff pane must keep the same qf progress.
			lua([[
				for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
					if vim.wo[w].diff then
						vim.api.nvim_set_current_win(w)
						break
					end
				end
			]])
			local sl_left_prog = eval_statusline().str
			assert(sl_left_prog:find(exp_prog, 1, true), "Left diff pane must keep " .. exp_prog .. ", got: " .. sl_left_prog)
		end
		input("Uq")
	end

	-- Ud records dynamic FudiffQfDiffTarget() execution in @:, so @: and @@ re-resolve peers across files and refresh when in diff mode.
	lua("vim.cmd('cfirst')")
	input("Ud")
	assert(lua("return vim.fn.getreg(':')"):find("FudiffQfDiffTarget('repeat')", 1, true), "Auto-opened Ud must store a dynamic command in @:")
	local dw1 = diff_wins()
	assert(#dw1 == 2, "Expected 2 diff windows for item 1 via Ud")
	input("Uq")
	lua("vim.cmd('cnext')")
	input("@:")
	local dw2 = diff_wins()
	assert(#dw2 == 2 and dw2[1] ~= dw1[1], "@: must dynamically resolve item 2 peer: " .. vim.inspect({ dw1, dw2 }))
	input("@:")
	assert(#diff_wins() == 2, "@: in diff mode must refresh without opening a 3rd window")
	input("Uq")
	lua("vim.cmd('cnext')")
	input("@@")
	local dw3 = diff_wins()
	assert(#dw3 == 2 and dw3[1] ~= dw2[1], "@@ must dynamically resolve item 3 peer: " .. vim.inspect({ dw2, dw3 }))
	input("Uq")

	-- Root commit difftool (`empty_tree..root_sha`) opens cleanly via Ud.
	lua("vim.cmd('G difftool --name-status ' .. ...)", empty_tree .. ".." .. root_sha)
	lua("vim.cmd('cfirst')")
	input("Ud")
	local root_wins = diff_wins()
	assert(#root_wins == 2 and root_wins[1]:find(empty_tree, 1, true), "Root commit Ud must diff against empty tree")
	input("Uq")

	-- Merge commit Us uses first parent (c5_sha..merge_sha), and multi-parent context skips single-peer persistence.
	lua("vim.cmd('Gedit ' .. ...)", merge_sha)
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "0Git! difftool --name-status " .. c5_sha .. ".." .. merge_sha,
		"Merge commit Us must diff against first parent in the location list"
	)
	input("<Esc>")

	-- Annotated tags use the peeled commit and preserve both output routes.
	git({ "tag", "-a", "review-tag", "-m", "review tag", c5_sha })
	lua("vim.cmd('Gedit review-tag')")
	assert(lua("return vim.b.fugitive_type") == "tag", "Gedit must open the tag object")
	for _, route in ipairs({ { "Us", "0Git!" }, { "1Us", "Git!" } }) do
		input(route[1])
		assert(lua("return vim.fn.getcmdline()") == route[2] .. " difftool --name-status " .. c4_sha .. ".." .. c5_sha, route[1] .. " must use the tagged commit and its parent")
		input("<Esc>")
	end

	-- 13. Location lists (:Gllog) serve as commit selection inputs and keep writing to the location list.
	lua("local f, r = ...; vim.cmd.edit(f); vim.cmd('Gllog --reverse ' .. r); vim.cmd('lopen')", work .. "/" .. special_rel, c3_sha .. ".." .. c5_sha)
	lua("vim.api.nvim_win_set_cursor(0, { 1, 0 })")
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "0Git! difftool --name-status " .. c3_sha .. ".." .. c4_sha,
		"Location list Normal Us must resolve commit range in the location list"
	)
	input("<Esc>")
	lua("vim.api.nvim_win_set_cursor(0, { 1, 0 })")
	input("VjUs")
	assert(
		lua("return vim.fn.getcmdline()") == "0Git! difftool --name-status " .. c3_sha .. ".." .. c5_sha,
		"Location list Visual Us must include oldest selected commit"
	)
	input("<Esc>")
	lua("vim.cmd('lclose')")

	-- 14. Linked Git worktree and multiple repositories.
	local wt = tmp .. "/worktree-side"
	git({ "worktree", "add", "-b", "wt-branch", wt, merge_sha })
	write_lines("added_later.txt", { "worktree change" }, wt)
	git({ "add", "added_later.txt" }, wt)
	git({ "commit", "-m", "worktree commit" }, wt)
	local wt_sha = git({ "rev-parse", "HEAD" }, wt)

	-- With cwd still in main repo `work`, Gclog from linked worktree `wt` must work in qf Us and Ud.
	lua("local w, f = ...; vim.cmd.cd(w); vim.cmd.edit(f); vim.cmd('Gclog --reverse -n 2'); vim.cmd('copen')", work, wt .. "/added_later.txt")
	lua("vim.api.nvim_win_set_cursor(0, { 2, 0 })")
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status " .. merge_sha .. ".." .. wt_sha,
		"Linked worktree qf Normal Us must succeed when cwd is main repo"
	)
	input("<CR>")
	lua("vim.cmd('cfirst')")
	input("Ud")
	local wt_wins = diff_wins()
	assert(#wt_wins == 2, "Linked worktree Ud must open 2 diff windows")
	input("Uq")
	lua("vim.cmd('cclose')")

	-- Independent second repository: reject cross-repo Visual Us, inactive-repo qf Us, and cross-repo peer metadata.
	local other = tmp .. "/other-repo"
	vim.fn.mkdir(other, "p")
	git({ "init", "-b", "main" }, other)
	write_lines("other.txt", { "other v1" }, other)
	git({ "add", "." }, other)
	git({ "commit", "-m", "other root" }, other)
	local other_c1 = git({ "rev-parse", "HEAD" }, other)
	write_lines("other.txt", { "other v2" }, other)
	git({ "add", "." }, other)
	git({ "commit", "-m", "other c2" }, other)
	local other_c2 = git({ "rev-parse", "HEAD" }, other)

	lua([[
		local work, other, c5, oc2 = ...
		vim.cmd.cd(work)
		vim.fn.setqflist({}, " ", {
			items = {
				{ filename = "fugitive://" .. work .. "/.git//" .. c5, lnum = 1, text = "main" },
				{ filename = "fugitive://" .. other .. "/.git//" .. oc2, lnum = 1, text = "other" },
			},
		})
		vim.cmd("copen")
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		vim.cmd("messages clear")
	]], work, other, c5_sha, other_c2)
	input("VjUs")
	local mixed_msg = lua("return vim.fn.execute('messages')")
	assert(mixed_msg:find("different repositories", 1, true), "Mixed-repo Visual Us must warn: " .. mixed_msg)
	assert(lua("return vim.fn.mode()") == "n", "Visual Us range error must exit Visual mode so warning stays visible")

	lua("vim.api.nvim_win_set_cursor(0, { 2, 0 }); vim.cmd('messages clear')")
	input("Us")
	local inactive_msg = lua("return vim.fn.execute('messages')")
	assert(inactive_msg:find("active repository", 1, true), "Inactive-repo qf Us must warn: " .. inactive_msg)
	lua("vim.cmd('cclose')")

	-- Cross-worktree INDEX <-> WORKTREE must be rejected by both FudiffQfDiffTarget and DiffFlag.
	lua([[
		local work, wt = ...
		local wt_stage = "fugitive://" .. work .. "/.git/worktrees/worktree-side//0/added_later.txt"
		local main_stage = "fugitive://" .. work .. "/.git//0/added_later.txt"
		local wt_file = wt .. "/added_later.txt"
		local main_file = work .. "/added_later.txt"

		-- Reverse direction: wt stage item + main worktree peer.
		vim.cmd.edit(wt_stage)
		vim.fn.setqflist({}, " ", {
			items = { { filename = wt_stage, lnum = 1, valid = 1, user_data = { fugitive_peer = main_file } } },
		})
		vim.cmd("cfirst")
		assert(vim.fn.FudiffQfDiffTarget() == "", "wt stage item must reject main worktree peer")

		-- Forward direction: wt worktree item + main stage peer.
		vim.cmd.edit(wt_file)
		vim.fn.setqflist({}, " ", {
			items = { { filename = wt_file, lnum = 1, valid = 1, user_data = { fugitive_peer = main_stage } } },
		})
		vim.cmd("cfirst")
		assert(vim.fn.FudiffQfDiffTarget() == "", "wt worktree item must reject main stage peer")

		-- DiffFlag must not label wt INDEX paired with main WORKTREE.
		vim.cmd("tabnew")
		vim.cmd.edit(wt_stage)
		vim.cmd("diffthis")
		vim.cmd("rightbelow vnew")
		vim.cmd.edit(main_file)
		vim.cmd("diffthis")
	]], work, wt)
	local sl_cross_wt = eval_statusline().str
	assert(not sl_cross_wt:find("INDEX", 1, true), "Cross-worktree INDEX/WORKTREE must not render DiffFlag: " .. sl_cross_wt)
	lua("vim.cmd('tabclose!')")

	-- Uppercase US in FugitiveCommit delegates through pack.lua's global US -> buffer Us -> <Plug>(fudiff-commit-difftool).
	lua("vim.cmd('Gedit ' .. ...)", c5_sha)
	input("US")
	assert(
		lua("return vim.fn.getcmdline()") == "0Git! difftool --name-status " .. c4_sha .. ".." .. c5_sha,
		"FugitiveCommit US must prefill parent..commit difftool in the location list"
	)
	input("<Esc>")

	-- Non-file quickfix items (bufnr == 0) must not read the alternate buffer (#) when opened from a FugitiveCommit.
	lua([[
		vim.fn.setqflist({}, " ", { items = { { text = "header line without file" }, { text = "second non-file line" } } })
		vim.cmd("copen")
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		vim.cmd("messages clear")
	]])
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status ",
		"Normal Us on bufnr==0 line must fall back to empty difftool cmdline instead of alternate buffer"
	)
	input("<Esc>")
	input("VjUs")
	local nonfile_msg = lua("return vim.fn.execute('messages')")
	assert(nonfile_msg:find("select commits at both ends", 1, true), "Visual Us on bufnr==0 lines must warn: " .. nonfile_msg)
	assert(lua("return vim.fn.mode()") == "n", "Visual Us on non-file lines must exit Visual mode")
	lua("vim.cmd('cclose')")

	-- Repository history supports filtering and commit selection without changing quickfix.
	local special_uri_rel = special_rel:gsub("%%", "%%25")
	local log_qf_before = lua("return vim.fn.getqflist({ id = 0, idx = 0, items = 1 })")
	lua("vim.cmd('tabnew'); vim.cmd.edit(vim.fn.fnameescape(...))", work .. "/" .. special_rel)
	local log_origin = position()
	input("Ul")
	assert(lua("return vim.fn.getcmdline()") == "Gllog! ", "Ul must default to the location list")
	input("<CR>")
	assert(vim.deep_equal(position(), log_origin), "Ul must not jump to the first location list result")
	lua("vim.cmd('Lfilter /edit special/'); vim.cmd('lfirst')")
	assert(lua("return vim.fn.getloclist(0, { size = 0 }).size") == 1, "Lfilter must narrow the full log to the commit that touched the file")
	for _, history in ipairs({ "lolder", "lnewer" }) do
		lua("vim.cmd(...); vim.cmd('lfirst')", history)
		assert(lua("return vim.fn.getloclist(0, { size = 0 }).size") > 0, history .. " must restore the loclist log")
	end
	assert(vim.deep_equal(lua("return vim.fn.getqflist({ id = 0, idx = 0, items = 1 })"), log_qf_before), "Loclist log must not change quickfix")
	lua("vim.cmd('lopen')")
	input("Us")
	assert(lua("return vim.fn.getcmdline()") == "0Git! difftool --name-status " .. c4_sha .. ".." .. c5_sha, "Filtered loclist log must still allow commit selection")
	input("<Esc>")
	local input_log_id = lua("return vim.fn.getloclist(0, { id = 0 }).id")
	input("1Us<CR>")
	assert(lua("return vim.fn.getloclist(0, { id = 0 }).id") == input_log_id, "1Us must leave the input loclist intact")
	lua("vim.cmd('Cfilter /a%b/'); vim.cmd('cfirst')")
	input("Ud")
	local cross_list_wins = diff_wins()
	assert(#cross_list_wins == 2, "1Us from a loclist must open its quickfix peer via Ud, got " .. vim.inspect(cross_list_wins))
	assert(cross_list_wins[1]:find(c4_sha .. "/", 1, true), "Quickfix review must use the selected commit's parent, got " .. vim.inspect(cross_list_wins))
	assert(cross_list_wins[2]:find(c5_sha .. "/", 1, true), "Quickfix review must use the selected commit")
	input("Uq")
	local review_qf = lua("return vim.fn.getqflist({ id = 0, idx = 0, items = 1 })")
	lua("vim.cmd('lclose'); vim.cmd.edit(vim.fn.fnameescape(...))", work .. "/" .. special_rel)
	input("VUL")
	assert(lua("return vim.fn.getloclist(0, { title = 0 }).title"):find("Gllog", 1, true), "Visual UL must open selection history in loclist")
	assert(vim.deep_equal(lua("return vim.fn.getqflist({ id = 0, idx = 0, items = 1 })"), review_qf), "Visual UL must not change quickfix")
	lua("vim.cmd('lclose')")
	local qf_log_origin = position()
	input("1Ul")
	assert(lua("return vim.fn.getcmdline()") == "Gclog! ", "1Ul must preserve the repository search entry point")
	input("-S 'special v2'<CR>")
	assert(lua("return vim.fn.getqflist({ title = 0, size = 0 }).size") > 0, "1Ul -S must produce quickfix results")
	assert(vim.deep_equal(position(), qf_log_origin), "1Ul must not jump to the first quickfix result")
	input("3Ul")
	assert(lua("return vim.fn.getcmdline()") == "Gclog! ", "3Ul must select quickfix without limiting repository history")
	input("<Esc>")
	lua("vim.cmd('tabclose')")

	-- Explicit file history keeps its peer through filtering in both list types.
	lua("vim.cmd.edit(vim.fn.fnameescape(...)); vim.cmd('0Gllog'); vim.cmd('Lfilter /edit special/'); vim.cmd('lfirst')", work .. "/" .. special_rel)
	for _, history in ipairs({ "", "lolder", "lnewer" }) do
		if history ~= "" then
			lua("vim.cmd(...); vim.cmd('lfirst')", history)
		end
		input("Ud")
		local wins = diff_wins()
		assert(#wins == 2, "Ud must open a file-history loclist peer after filtering or changing history")
		assert(wins[1]:find(c4_sha .. "/" .. special_uri_rel, 1, true), "File history must use the parent commit")
		assert(wins[2]:find(c5_sha .. "/" .. special_uri_rel, 1, true), "File history must use the selected commit")
		input("Uq")
	end
	lua("vim.cmd('lclose')")

	-- 0Gclog peer persistence via cfugitive-log must survive :Cfilter and auto-open via Ud.
	lua("vim.cmd.edit(vim.fn.fnameescape(...)); vim.cmd('0Gclog'); vim.cmd('Cfilter /edit special/'); vim.cmd('cfirst')", work .. "/" .. special_rel)
	input("Ud")
	local log_wins = diff_wins()
	assert(#log_wins == 2, "Expected 2 diff windows after Ud on filtered 0Gclog, got " .. vim.inspect(log_wins))
	assert(log_wins[1]:find(c4_sha .. "/" .. special_uri_rel, 1, true), "0Gclog filtered peer must be parent commit c4: " .. log_wins[1])
	assert(log_wins[2]:find(c5_sha .. "/" .. special_uri_rel, 1, true), "0Gclog filtered target must be commit c5: " .. log_wins[2])
	input("Uq")

	-- 15. Missing, malformed, cross-repo, and stale peer metadata handling.
	lua([[
		local work, other, c4, c5, oc1, special_rel = ...
		local target_uri = "fugitive://" .. work .. "/.git//" .. c5 .. "/" .. special_rel
		local valid_peer = "fugitive://" .. work .. "/.git//" .. c4 .. "/" .. special_rel
		local cross_peer = "fugitive://" .. other .. "/.git//" .. oc1 .. "/other.txt"
		vim.cmd("Gedit " .. c5 .. ":" .. vim.fn.fnameescape(special_rel))

		-- Malformed user_data (string), malformed URI (newline), and cross-repo peer must all return empty.
		for _, ud in ipairs({ "not-a-dict", { fugitive_peer = valid_peer .. "\nrm" }, { fugitive_peer = cross_peer } }) do
			vim.fn.setqflist({}, " ", {
				items = { { filename = target_uri, lnum = 1, valid = 1, user_data = ud } },
			})
			vim.cmd("cfirst")
			assert(vim.fn.FudiffQfDiffTarget() == "", "Invalid/cross-repo peer must be rejected: " .. vim.inspect(ud))
		end

		-- Authoritative qf.context mismatch / cleared entry must block stale user_data and clear it on PersistDifftoolPeers.
		vim.fn.setqflist({}, " ", {
			context = { items = { { diff = { { filename = valid_peer } } } } },
			items = { { filename = target_uri, lnum = 1, valid = 1, user_data = { keep = 1, fugitive_peer = valid_peer } } },
		})
		vim.cmd("cfirst")
		assert(vim.fn.FudiffQfDiffTarget() ~= "", "Matching authoritative context must resolve peer")

		-- Clear context diff (e.g., became a 2-parent merge or non-diff item) while stale user_data remains.
		local q = vim.fn.getqflist({ id = 0, idx = 0, items = 1 })
		vim.fn.setqflist({}, "r", { id = q.id, idx = q.idx, context = { items = { {} } }, items = q.items })
		assert(vim.fn.FudiffQfDiffTarget() == "", "Stale user_data must not override cleared authoritative context")
		vim.cmd("doautocmd QuickFixCmdPost cfugitive-difftool")
		local refreshed = vim.fn.getqflist({ items = 1 }).items[1]
		assert(refreshed.user_data.keep == 1 and refreshed.user_data.fugitive_peer == nil,
			"PersistDifftoolPeers must clear stale fugitive_peer while preserving other user_data keys")

		vim.fn.setqflist({}, 'r', {id=q.id, context={items='broken'}, items=q.items})
		vim.cmd('doautocmd QuickFixCmdPost cfugitive-difftool')
		vim.cmd('Cfilter /a%b/')
		local filtered = vim.fn.getqflist()
		assert(#filtered == 1 and filtered[1].user_data.keep == 1)
		assert(not filtered[1].user_data.fugitive_peer, 'Filter revived invalid context peer')
		vim.cmd('colder')

		-- Context length mismatch must also block and clear stale user_data.
		vim.fn.setqflist({}, "r", {
			id = q.id, idx = q.idx,
			context = { items = { { diff = { { filename = valid_peer } } }, {} } },
			items = { { filename = target_uri, lnum = 1, valid = 1, user_data = { fugitive_peer = valid_peer } } },
		})
		assert(vim.fn.FudiffQfDiffTarget() == "", "Context length mismatch must reject stale peer")
		vim.cmd("doautocmd QuickFixCmdPost cfugitive-difftool")
		local cleared = vim.fn.getqflist({ items = 1 }).items[1]
		assert(cleared.user_data == nil,
			"PersistDifftoolPeers must remove empty user_data on context length mismatch, got: " .. vim.inspect(cleared.user_data))
	]], work, other, c4_sha, c5_sha, other_c1, special_rel)

	-- 16. 3-way / 4-way diffs and real merge conflicts (content + modify/delete, mergetool, 2-parent merge commit).
	local conflict_repo = tmp .. "/conflict-repo"
	vim.fn.mkdir(conflict_repo, "p")
	git({ "init", "-b", "main" }, conflict_repo)
	write_lines("both.txt", { "line 1", "line 2", "line 3" }, conflict_repo)
	write_lines("moddel.txt", { "original" }, conflict_repo)
	write_lines("clean.txt", { "top", "middle", "bottom" }, conflict_repo)
	git({ "add", "." }, conflict_repo)
	git({ "commit", "-m", "base" }, conflict_repo)

	git({ "checkout", "-b", "branch-b" }, conflict_repo)
	write_lines("clean.txt", { "top", "middle", "bottom from b" }, conflict_repo)
	git({ "add", "clean.txt" }, conflict_repo)
	git({ "commit", "-m", "clean b" }, conflict_repo)
	local clean_p2 = git({ "rev-parse", "HEAD" }, conflict_repo)

	git({ "checkout", "main" }, conflict_repo)
	write_lines("clean.txt", { "top from main", "middle", "bottom" }, conflict_repo)
	git({ "add", "clean.txt" }, conflict_repo)
	git({ "commit", "-m", "clean main" }, conflict_repo)
	local clean_p1 = git({ "rev-parse", "HEAD" }, conflict_repo)

	git({ "merge", "--no-ff", "branch-b", "-m", "merge clean" }, conflict_repo)
	local clean_merge = git({ "rev-parse", "HEAD" }, conflict_repo)

	-- 2-parent merge commit 3-way diff shows [parent1|merge|parent2] in DiffFlag.
	lua("local r, m = ...; vim.cmd.cd(r); vim.cmd.edit(r .. '/clean.txt'); vim.cmd('Gedit ' .. m .. ':clean.txt'); vim.cmd('Gvdiffsplit!')", conflict_repo, clean_merge)
	local mc_wins = diff_wins()
	assert(#mc_wins == 3, "2-parent merge commit Gvdiffsplit! must open 3 diff windows, got " .. vim.inspect(mc_wins))
	local sl_mc = eval_statusline().str
	local expected_mc = "[" .. clean_p1:sub(1, 7) .. "|main|branch-b]"
	assert(sl_mc:find(expected_mc, 1, true), "Expected 3-way merge commit DiffFlag " .. expected_mc .. ", got: " .. sl_mc)
	lua("vim.cmd('0Gclog! -1 -- clean.txt'); vim.cmd('cclose')")
	assert(eval_statusline().str:find("1/1 │", 1, true), "Both log parents must match the merge panes")
	lua([[
		local list = vim.fn.getqflist({context=1})
		list.context.items[1].diff[1].filename = list.context.items[1].diff[2].filename
		vim.fn.setqflist({}, 'a', list)
	]])
	assert(not eval_statusline().str:find("1/1 │", 1, true), "One parent is not the entire merge")
	input("Uq")
	assert(#diff_wins() == 0, "Uq must close 3-way merge commit diff")

	-- Create real content conflict (both.txt) and modify/delete conflict (moddel.txt).
	git({ "checkout", "-b", "conflict-side" }, conflict_repo)
	write_lines("both.txt", { "side line 1", "line 2", "line 3" }, conflict_repo)
	git({ "rm", "moddel.txt" }, conflict_repo)
	git({ "add", "-A" }, conflict_repo)
	git({ "commit", "-m", "conflict side" }, conflict_repo)

	git({ "checkout", "main" }, conflict_repo)
	write_lines("both.txt", { "main line 1", "line 2", "line 3" }, conflict_repo)
	write_lines("moddel.txt", { "main edited" }, conflict_repo)
	git({ "add", "." }, conflict_repo)
	git({ "commit", "-m", "conflict main" }, conflict_repo)

	local conflict_merge = vim.system({ "git", "merge", "conflict-side" }, {
		cwd = conflict_repo,
		env = {
			GIT_AUTHOR_NAME = "Test",
			GIT_COMMITTER_NAME = "Test",
			GIT_AUTHOR_EMAIL = "test@example.invalid",
			GIT_COMMITTER_EMAIL = "test@example.invalid",
			GIT_CONFIG_NOSYSTEM = "1",
			GIT_CONFIG_GLOBAL = "/dev/null",
		},
	}):wait()
	assert(conflict_merge.code ~= 0, "Expected git merge to produce conflict")

	-- :G difftool --name-status during conflict must reject unmerged U/M stage-0 peers so Ud falls back to :Gvdiffsplit! (3-way).
	lua("vim.cmd('G difftool --name-status')")
	local conflict_qf = lua("return vim.fn.getqflist({ items = 1 }).items")
	assert(#conflict_qf >= 2, "Expected conflict items from G difftool --name-status")
	for i = 1, #conflict_qf do
		lua("vim.cmd('cc ' .. ...)", i)
		assert(
			lua("return vim.fn.FudiffQfDiffTarget()") == "",
			"Unmerged difftool item " .. i .. " (" .. conflict_qf[i].text .. ") must not resolve a broken //0/ peer"
		)
	end
	lua("vim.cmd('G difftool --name-status --cached'); vim.cmd('cfirst')")
	assert(lua("return vim.fn.FudiffQfDiffTarget()") == "", "Unmerged --cached item must not resolve a single peer")

	-- Conflict stages :1/:2/:3 must be rejected as single 2-way peers even in synthetic qf metadata.
	lua([[
		local r = ...
		vim.cmd.edit(r .. "/both.txt")
		for _, stage in ipairs({ "1", "2", "3" }) do
			local peer = "fugitive://" .. r .. "/.git//" .. stage .. "/both.txt"
			vim.fn.setqflist({}, " ", {
				items = { { filename = r .. "/both.txt", lnum = 1, valid = 1, user_data = { fugitive_peer = peer } } },
			})
			vim.cmd("cfirst")
			assert(vim.fn.FudiffQfDiffTarget() == "", "Conflict stage :" .. stage .. " must not be accepted as a single 2-way peer")
		end
	]], conflict_repo)

	for _, mapping in ipairs({ "1US", "2Us" }) do
		input(mapping)
		assert(lua("return vim.fn.getcmdline()") == "Git! difftool --name-status ", mapping .. " must prefill quickfix difftool")
		input("<Esc>")
	end
	input("UX")
	assert(lua("return vim.fn.getcmdline()") == "G! mergetool --name-status ", "UX must prefill mergetool")
	input("<Esc>")

	-- Ordinary and native comparisons for the same target are distinct choices.
	local conflict_head = git({ "rev-parse", "HEAD" }, conflict_repo)
	lua("vim.cmd('0G! difftool --name-status HEAD'); vim.cmd('lfirst'); vim.cmd('lclose')")
	assert(lua("return vim.fn.FudiffQfDiffTarget()"):find(conflict_head, 1, true))
	lua([[
		vim.cmd('G! mergetool --raw')
		vim.cmd('cfirst')
		assert(vim.fn.FudiffQfDiffTarget() == '', 'Raw conflict must compete with local peer')
		vim.cmd('Cfilter /both/')
		assert(vim.fn.FudiffQfDiffTarget() == '', 'Filtered raw conflict must remain selectable')
		vim.cmd('G! difftool --name-status')
		local rows = vim.fn.getqflist()
		assert(rows[1].text == 'U')
		rows[1].user_data = nil
		vim.fn.setqflist(rows, 'r')
		vim.cmd('cfirst')
		assert(vim.fn.FudiffQfDiffTarget() == '', 'Context-only U must compete with the local peer')
		vim.cmd('G! difftool --name-status')
		vim.cmd('Cfilter /both/')
		local seen = {}
		for i, item in ipairs(vim.fn.getqflist()) do
			vim.cmd('cc ' .. i)
			seen[item.text] = true
			assert(vim.fn.FudiffQfDiffTarget() == '', 'Ambiguous U/M must not return a peer: ' .. item.text)
		end
		assert(seen.U and seen.M, 'Expected both U and M rows')
		vim.cmd('0G! difftool --name-status HEAD')
		vim.cmd('lfirst')
		assert(vim.fn.FudiffQfDiffTarget() == '', 'Order must not break a tie')
		vim.cmd('lclose')
	]])
	local old_command = lua("return vim.fn.getreg(':')")
	input("Ud<Esc>")
	assert(#diff_wins() == 0 and lua("return vim.fn.getreg(':')") == old_command)
	input("Ud1<CR>")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ", "Choice 1 must offer the native diff")
	input("<Esc>")
	assert(lua("return vim.fn.getreg(':')") == old_command)
	input("Ud2<CR>")
	assert(#diff_wins() == 2 and diff_wins()[1]:find(conflict_head, 1, true))
	input("Uq")
	input("@:1<CR>")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ")
	input("<Esc>")
	input("@@2<CR>")
	assert(#diff_wins() == 2)
	input("Uq")
	lua([[
		vim.cmd('G! difftool --name-status HEAD')
		vim.cmd('cfirst')
		vim.cmd('0G! mergetool --name-status')
		vim.cmd('lfirst')
	]])
	input("Ud2<CR>")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ", "Native choice can also be local")
	input("<Esc>")
	input("Ud1<CR>")
	assert(#diff_wins() == 2 and diff_wins()[1]:find(conflict_head, 1, true))
	input("Uq")
	lua("vim.cmd('lclose')")

	-- Ux<CR> + :Cfilter -> Ud<CR> opens native 3-way diff, DiffFlag shows [TARGET|WORKTREE|MERGE], Ud refreshes, Uq closes.
	lua("vim.cmd.edit(...)", conflict_repo .. "/clean.txt")
	local conflict_origin = position()
	input("Ux")
	assert(lua("return vim.fn.getcmdline()") == "G! mergetool --name-status ", "Ux must prefill mergetool")
	input("<CR>")
	local mt_items = lua("return vim.fn.getqflist({ items = 1 }).items")
	assert(#mt_items == 2, "Expected 2 file-level conflict entries from Ux, got " .. #mt_items)
	assert(vim.deep_equal(position(), conflict_origin), "Ux must not jump to the first conflict")
	lua("vim.cmd('Cfilter /both/'); vim.cmd('cfirst')")
	assert(lua("return vim.fn.FudiffQfDiffTarget()") == "", "Native conflicts do not expose a two-way peer")
	input("Ud")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ", "Two native choices must coalesce")
	input("<Esc>")
	lua("vim.cmd('Lfilter /no-such-review-entry/')")
	input("Ud")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ", "Conflict Ud must prefill :Gvdiffsplit! ")
	input("<CR>")
	local c3_wins = diff_wins()
	assert(#c3_wins == 3, "Conflict Ud<CR> must open 3-way diff windows, got " .. vim.inspect(c3_wins))
	-- A stage-0 peer for another path cannot describe the current conflict.
	lua([[
		local repo = ...
		local row = {bufnr=vim.fn.bufnr(), lnum=1, text='M',
			user_data={fugitive_difftool=1, fugitive_peer='fugitive://' .. repo .. '/.git//0/clean.txt'}}
		vim.fn.setloclist(0, {row, row}, ' ')
	]], conflict_repo)
	local sl_3way = eval_statusline()
	assert(sl_3way.str:find("[1/1 │ TARGET|WORKTREE|MERGE]", 1, true), "Expected [1/1 │ TARGET|WORKTREE|MERGE], got: " .. sl_3way.str)

	-- Focusing the left (:2:) pane updates the Title highlight onto TARGET, and adding :1: renders 4-way [1/1 │ BASE|TARGET|WORKTREE|MERGE].
	lua([[
		for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
			if vim.wo[w].diff then
				vim.api.nvim_set_current_win(w)
				break
			end
		end
	]])
	local sl_left = eval_statusline()
	assert(sl_left.str:find("[1/1 │ TARGET|WORKTREE|MERGE]", 1, true), "Left pane must keep [1/1 │ TARGET|WORKTREE|MERGE]: " .. sl_left.str)
	local focused_text = ""
	for idx, hl in ipairs(sl_left.highlights or {}) do
		if hl.group == "Title" then
			local next_hl = sl_left.highlights[idx + 1]
			local stop = next_hl and next_hl.start or #sl_left.str
			focused_text = sl_left.str:sub(hl.start + 1, stop)
			break
		end
	end
	assert(focused_text == "TARGET", "Focused left 3-way pane must highlight TARGET with Title, got: " .. focused_text)

	-- Ud in 3-way diff mode refreshes alignment without opening a 4th window.
	input("Ud")
	assert(#diff_wins() == 3, "Ud in 3-way diff mode must keep 3 diff windows")

	-- Add :1: BASE pane for 4-way diff check.
	lua("local r = ...; vim.cmd('topleft vsplit fugitive://' .. r .. '/.git//1/both.txt'); vim.cmd('diffthis')", conflict_repo)
	assert(#diff_wins() == 4, "Expected 4 diff windows after adding :1: BASE")
	local sl_4way = eval_statusline().str
	assert(sl_4way:find("[1/1 │ BASE|TARGET|WORKTREE|MERGE]", 1, true), "Expected [1/1 │ BASE|TARGET|WORKTREE|MERGE], got: " .. sl_4way)
	input("Uq")
	assert(#diff_wins() == 0, "Uq must close 4-way diff")

	-- Cross-worktree 3-way conflict stages and cross-repo commits must not render DiffFlag.
	lua([[
		local work, wt, other, c5, oc2 = ...
		vim.cmd("tabnew")
		vim.cmd.edit("fugitive://" .. work .. "/.git/worktrees/worktree-side//2/added_later.txt")
		vim.cmd("diffthis")
		vim.cmd("rightbelow vnew")
		vim.cmd.edit(work .. "/added_later.txt")
		vim.cmd("diffthis")
		vim.cmd("rightbelow vnew")
		vim.cmd.edit("fugitive://" .. work .. "/.git//3/added_later.txt")
		vim.cmd("diffthis")
	]], work, wt, other, c5_sha, other_c2)
	local sl_cross_3way = eval_statusline().str
	assert(not sl_cross_3way:find("TARGET", 1, true), "Cross-worktree 3-way stages must not render DiffFlag: " .. sl_cross_3way)
	lua("vim.cmd('tabclose!')")

	lua([[
		local work, other, c5, oc2 = ...
		vim.cmd("tabnew")
		vim.cmd.edit("fugitive://" .. work .. "/.git//" .. c5 .. "/added_later.txt")
		vim.cmd("diffthis")
		vim.cmd("rightbelow vnew")
		vim.cmd.edit("fugitive://" .. other .. "/.git//" .. oc2 .. "/other.txt")
		vim.cmd("diffthis")
	]], work, other, c5_sha, other_c2)
	local sl_cross_repo_commits = eval_statusline().str
	assert(
		not sl_cross_repo_commits:find(c5_sha:sub(1, 7), 1, true),
		"Cross-repo commits must not render DiffFlag: " .. sl_cross_repo_commits
	)
	lua("vim.cmd('tabclose!')")

	-- 17. DiffFlag resolves exact commit refs as ref(short_sha) with priority, peeling, % escaping, remotes, and detached HEAD.
	local ref_repo = tmp .. "/ref-repo"
	vim.fn.mkdir(ref_repo, "p")
	git({ "init", "-b", "main" }, ref_repo)
	write_lines("file.txt", { "v1" }, ref_repo)
	git({ "add", "file.txt" }, ref_repo)
	git({ "commit", "-m", "r1" }, ref_repo)
	local r1 = git({ "rev-parse", "HEAD" }, ref_repo)

	write_lines("file.txt", { "v2" }, ref_repo)
	git({ "add", "file.txt" }, ref_repo)
	git({ "commit", "-m", "r2" }, ref_repo)
	local r2 = git({ "rev-parse", "HEAD" }, ref_repo)

	write_lines("file.txt", { "v3" }, ref_repo)
	git({ "add", "file.txt" }, ref_repo)
	git({ "commit", "-m", "r3" }, ref_repo)
	local r3 = git({ "rev-parse", "HEAD" }, ref_repo)

	write_lines("file.txt", { "v4" }, ref_repo)
	git({ "add", "file.txt" }, ref_repo)
	git({ "commit", "-m", "r4" }, ref_repo)
	local r4 = git({ "rev-parse", "HEAD" }, ref_repo)

	-- r4: current branch main + competing alphabetically-earlier local branch aaa + tag + remote (main must win).
	git({ "branch", "aaa", r4 }, ref_repo)
	git({ "tag", "-a", "v4-ann", "-m", "annotated v4", r4 }, ref_repo)
	git({ "update-ref", "refs/remotes/origin/main", r4 }, ref_repo)
	git({ "symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main" }, ref_repo)

	-- r3: annotated tag only (peeled SHA must match) + remote ref (tag must beat remote).
	git({ "tag", "-a", "v3-ann", "-m", "annotated v3", r3 }, ref_repo)
	git({ "update-ref", "refs/remotes/origin/r3", r3 }, ref_repo)

	-- r2: remote branch only + origin/HEAD symref-like remote (remote prefix must be kept).
	git({ "update-ref", "refs/remotes/origin/feat", r2 }, ref_repo)

	-- r1: unlabeled non-tip commit initially (must fall back to 7-char SHA).
	local function open_ref_diff(left_sha, right_sha)
		lua([[
			local repo, lsha, rsha = ...
			vim.cmd("tabnew")
			vim.cmd.edit("fugitive://" .. repo .. "/.git//" .. lsha .. "/file.txt")
			vim.cmd("diffthis")
			vim.cmd("rightbelow vnew")
			vim.cmd.edit("fugitive://" .. repo .. "/.git//" .. rsha .. "/file.txt")
			vim.cmd("diffthis")
		]], ref_repo, left_sha, right_sha)
		local s = eval_statusline().str
		lua("vim.cmd('tabclose!')")
		return s
	end

	-- Checked-out main beats aaa/tag/remote; remote keeps origin/ prefix.
	local sl_main_remote = open_ref_diff(r2, r4)
	local exp_main_remote = "[origin/feat → main]"
	assert(sl_main_remote:find(exp_main_remote, 1, true), "Expected " .. exp_main_remote .. ", got: " .. sl_main_remote)
	-- Responsive width degradation: 60 cols drops arrow spaces.
	lua("vim.o.columns = 60")
	local sl_narrow = open_ref_diff(r2, r4)
	assert(sl_narrow:find("[origin/feat→main]", 1, true), "60-col DiffFlag must compact arrow: " .. sl_narrow)
	lua("vim.o.columns = 160")
	local repo_refs = lua("return vim.fn.FudiffRepoRefs(...)", ref_repo .. "/.git")
	assert(repo_refs[r4].name == "main" and repo_refs[r4].kind == "branch", "FudiffRepoRefs r4 mismatch: " .. vim.inspect(repo_refs[r4]))
	assert(repo_refs[r3].name == "v3-ann" and repo_refs[r3].kind == "tag", "FudiffRepoRefs r3 mismatch: " .. vim.inspect(repo_refs[r3]))
	assert(repo_refs[r2].name == "origin/feat" and repo_refs[r2].kind == "remote", "FudiffRepoRefs r2 mismatch: " .. vim.inspect(repo_refs[r2]))

	-- Non-tip r1 falls back to short SHA; annotated tag v3-ann peels to r3 and beats origin/r3.
	local sl_nontip_tag = open_ref_diff(r1, r3)
	local exp_nontip_tag = "[" .. r1:sub(1, 7) .. " → v3-ann]"
	assert(sl_nontip_tag:find(exp_nontip_tag, 1, true), "Expected " .. exp_nontip_tag .. ", got: " .. sl_nontip_tag)

	-- Branch containing '%' must render safely without corrupting statusline.
	git({ "branch", "feat/100%", r1 }, ref_repo)
	local sl_pct = open_ref_diff(r1, r2)
	local exp_pct = "[feat/100% → origin/feat]"
	assert(sl_pct:find(exp_pct, 1, true), "Expected " .. exp_pct .. ", got: " .. sl_pct)
	git({ "branch", "-D", "feat/100%" }, ref_repo)

	-- Detached HEAD on unlabeled r1 renders HEAD; detached HEAD on r2 still prefers origin/feat.
	git({ "checkout", "--detach", r1 }, ref_repo)
	local sl_detached = open_ref_diff(r1, r2)
	local exp_detached = "[HEAD → origin/feat]"
	assert(sl_detached:find(exp_detached, 1, true), "Expected " .. exp_detached .. ", got: " .. sl_detached)

	git({ "checkout", "--detach", r2 }, ref_repo)
	local sl_detached_remote = open_ref_diff(r1, r2)
	local exp_detached_remote = "[" .. r1:sub(1, 7) .. " → origin/feat]"
	assert(
		sl_detached_remote:find(exp_detached_remote, 1, true),
		"Expected " .. exp_detached_remote .. ", got: " .. sl_detached_remote
	)

	-- 18. 2-way old-side diff winhighlight: remaps DiffAdd/DiffTextAdd on older pane only,
	-- preserves StatusLine:StatusLineFugitive, clears on 3-way / close / Uq / colorscheme without target groups.
	local function diff_winhls()
		return lua([[
			local out = {}
			for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
				if vim.wo[w].diff then
					out[#out + 1] = {
						name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w)),
						whl = vim.wo[w].winhighlight,
					}
				end
			end
			return out
		]])
	end

	lua([[
		local nvim_dir = ...
		vim.opt.runtimepath:prepend(nvim_dir)
		vim.cmd.colorscheme("nord")
		local sl = vim.api.nvim_get_hl(0, { name = "StatusLine" })
		local sf = vim.api.nvim_get_hl(0, { name = "StatusLineFugitive" })
		local st = vim.api.nvim_get_hl(0, { name = "StatusLineTitle" })
		local sd = vim.api.nvim_get_hl(0, { name = "StatusLineDim" })
		assert(st.bg == sl.bg and sd.bg == sl.bg, "StatusLineTitle/StatusLineDim must share StatusLine bg")
		assert(not sf.bold and st.bold, "StatusLineFugitive must not over-bold so StatusLineTitle stands out")
	]], repo_root .. "/xdg_config/nvim")

	-- An explicit review has a direction even after exchanging the panes.
	lua(
		[[
		local repo, first, last = ...
		vim.cmd('tabnew')
		vim.cmd.cd(repo)
		vim.cmd.edit(repo .. '/file.txt')
		vim.cmd('G! difftool --name-status ' .. first .. '..' .. last)
		vim.cmd('cfirst')
		vim.cmd('cclose')
	]],
		ref_repo,
		r1,
		r2
	)
	input("Ud")
	lua("vim.cmd('wincmd x'); vim.cmd('wincmd w')")
	assert_no_pending_hooks()
	local swapped = diff_winhls()
	assert(#swapped == 2 and swapped[2].name:find(r1, 1, true))
	assert(swapped[2].whl:find("DiffAdd:DiffDeleteLine", 1, true), "Highlight must follow review origin")
	assert(not swapped[1].whl:find("DiffDeleteLine", 1, true))
	assert(eval_statusline().str:find("1/1", 1, true))
	lua(
		[[
		local first, last = ...
		vim.cmd('tabnew')
		vim.cmd.edit('file.txt')
		vim.cmd('G! difftool --name-status ' .. last .. '..' .. first)
		vim.cmd('cfirst')
		vim.cmd('cclose')
	]],
		r1,
		r2
	)
	input("Ud")
	local reverse = diff_winhls()
	assert(#reverse == 2)
	for _, pane in ipairs(reverse) do
		local old = pane.whl:find("DiffAdd:DiffDeleteLine", 1, true) ~= nil
		assert(old == (pane.name:find(r2, 1, true) ~= nil), "Direction must be independent per tab")
	end
	input("Uq")
	lua(
		[[
		local first, last = ...
		vim.cmd('G! difftool --name-status ' .. first .. '..' .. last)
		vim.cmd('tabclose')
	]],
		r1,
		r2
	)
	assert(vim.deep_equal(swapped, diff_winhls()), "Other tab must not change existing highlights")
	assert(eval_statusline().str:find("1/1", 1, true), "Matching replacement QF must show progress")
	lua([[
		vim.cmd('Cfilter /file/')
		local row = vim.fn.getqflist()[1]
		vim.fn.setqflist({row}, 'a')
		vim.fn.setqflist({}, 'a', {idx=2})
	]])
	assert(eval_statusline().str:find("2/2", 1, true), "Progress must follow the current position")
	lua([[
		local row = vim.fn.getqflist()[2]
		row.user_data.fugitive_peer = row.user_data.fugitive_peer:gsub('file.txt$', 'another.txt')
		vim.fn.setqflist({row}, ' ')
	]])
	assert(not eval_statusline().str:find("1/1", 1, true), "Matching revision alone is insufficient")
	lua([[
		vim.cmd('wincmd l')
		vim.cmd('split')
		assert(not vim.wo.winhighlight:find('DiffDeleteLine'), 'Inherited deletion highlight leaked')
		vim.cmd('close')
		vim.opt_local.winhighlight:append('CursorLine:Title')
		vim.cmd('diffoff!')
		assert(vim.wo.winhighlight:find('CursorLine:Title'), 'Third-party mapping lost')
		vim.wo.winhighlight = 'DiffAdd:DiffDeleteLine'
		local other = vim.api.nvim_get_current_win()
		vim.cmd('wincmd w')
		vim.cmd('diffthis')
		assert(vim.wo[other].winhighlight == 'DiffAdd:DiffDeleteLine', 'Unowned mapping lost')
		vim.cmd('tabclose')
	]])

	-- 2-way commit -> commit: left (r1) gets old-side deletion remap + keeps StatusLineFugitive; right (r2) stays normal.
	lua([[
		local repo, r1, r2 = ...
		vim.cmd("tabnew")
		vim.cmd.edit("fugitive://" .. repo .. "/.git//" .. r1 .. "/file.txt")
		vim.cmd("diffthis")
		vim.cmd("rightbelow vnew")
		vim.cmd.edit("fugitive://" .. repo .. "/.git//" .. r2 .. "/file.txt")
		vim.cmd("diffthis")
	]], ref_repo, r1, r2)
	local whl_cc = diff_winhls()
	assert(#whl_cc == 2, "Expected 2 diff panes for commit->commit winhighlight test")
	assert(
		whl_cc[1].whl:find("StatusLine:StatusLineFugitive", 1, true)
			and whl_cc[1].whl:find("DiffAdd:DiffDeleteLine", 1, true)
			and whl_cc[1].whl:find("DiffTextAdd:DiffTextDelete", 1, true),
		"Old commit pane must preserve StatusLineFugitive and add deletion remap: " .. whl_cc[1].whl
	)
	assert(
		not whl_cc[2].whl:find("DiffDeleteLine", 1, true) and not whl_cc[2].whl:find("DiffTextDelete", 1, true),
		"New commit pane must keep standard DiffAdd/DiffTextAdd: " .. whl_cc[2].whl
	)

	-- Expanding 2-way -> 3-way clears old-side remap; closing 3rd pane restores it via WinClosed.
	lua([[
		local repo, r3 = ...
		vim.cmd("rightbelow vnew")
		vim.cmd.edit("fugitive://" .. repo .. "/.git//" .. r3 .. "/file.txt")
		vim.cmd("diffthis")
	]], ref_repo, r3)
	local whl_3 = diff_winhls()
	assert(#whl_3 == 3, "Expected 3 diff panes")
	for i, w in ipairs(whl_3) do
		assert(not w.whl:find("DiffDeleteLine", 1, true), "3-way pane " .. i .. " must not remap DiffAdd: " .. w.whl)
	end
	lua("vim.cmd('close')")
	local whl_back2 = diff_winhls()
	assert(#whl_back2 == 2 and whl_back2[1].whl:find("DiffAdd:DiffDeleteLine", 1, true),
		"Closing 3rd pane must restore old-side remap on left pane: " .. vim.inspect(whl_back2))

	-- ColorScheme without DiffDeleteLine clears remap cleanly; restoring nord re-applies it.
	lua("vim.cmd('hi clear'); vim.cmd('doautocmd ColorScheme')")
	local whl_cleared = diff_winhls()
	assert(not whl_cleared[1].whl:find("DiffDeleteLine", 1, true),
		"Clearing DiffDeleteLine must strip old-side remap: " .. whl_cleared[1].whl)
	lua("vim.cmd.colorscheme('nord')")
	local whl_restored = diff_winhls()
	assert(whl_restored[1].whl:find("DiffAdd:DiffDeleteLine", 1, true),
		"Restoring nord colorscheme must re-apply old-side remap: " .. whl_restored[1].whl)

	-- Uq turns diff off and strips old-side remap while keeping StatusLineFugitive on fugitive buffer.
	input("Uq")
	local remaining_whl = lua("return vim.wo.winhighlight")
	assert(not remaining_whl:find("DiffDeleteLine", 1, true),
		"Uq must strip old-side remap from remaining window: " .. remaining_whl)
	lua("vim.cmd('tabclose!')")

	-- Reversed WORKTREE (left) vs INDEX (right): INDEX is still the older side and gets the remap.
	lua([[
		local work, new_rel = ...
		vim.cmd("tabnew")
		vim.cmd.edit(work .. "/" .. new_rel)
		vim.cmd("diffthis")
		vim.cmd("rightbelow vnew")
		vim.cmd.edit("fugitive://" .. work .. "/.git//0/" .. new_rel)
		vim.cmd("diffthis")
	]], work, new_rel)
	local whl_rev = diff_winhls()
	assert(#whl_rev == 2, "Expected 2 panes for reversed WORKTREE/INDEX test")
	assert(not whl_rev[1].whl:find("DiffDeleteLine", 1, true),
		"WORKTREE pane must not get deletion remap even when on left: " .. whl_rev[1].whl)
	assert(whl_rev[2].whl:find("DiffAdd:DiffDeleteLine", 1, true),
		"INDEX pane must get deletion remap even when on right: " .. whl_rev[2].whl)
	lua("vim.cmd('tabclose!')")

	-- 19. Quickfix statusline infers [peer → target] directly from qf items (survives :Cfilter).
	lua([[
		local repo, r2, r4, qf_ftplugin = ...
		vim.cmd.cd(repo)
		vim.cmd.edit(repo .. "/file.txt")
		vim.cmd("G difftool --name-status " .. r2 .. ".." .. r4)
		vim.cmd("Cfilter /file/")
		vim.cmd("copen")
		vim.cmd.source(qf_ftplugin)
	]], ref_repo, r2, r4, repo_root .. "/xdg_config/nvim/after/ftplugin/qf.vim")
	local qf_sl = lua([[return vim.api.nvim_eval_statusline(vim.wo.statusline, { winid = vim.api.nvim_get_current_win() }).str]])
	local exp_qf_range = "[1/1 │ origin/feat → aaa]"
	assert(
		qf_sl:find(exp_qf_range, 1, true) and qf_sl:find(":Cfilter /file/", 1, true),
		"qf statusline must place diff range on the right after :Cfilter, got: " .. qf_sl
	)
	-- 20. Difftool quickfix lists (before & after :Cfilter) must not treat file blobs as commits on Us,
	-- while :0Gclog (which also persists fugitive_peer) still prefills commit ranges.
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status ",
		"Filtered difftool qf Normal Us must prefill blank difftool cmdline, got: " .. lua("return vim.fn.getcmdline()")
	)
	input("<Esc>")
	lua("vim.v.errmsg = ''; vim.cmd('messages clear')")
	input("VUs")
	assert(
		lua("return vim.fn.mode()") == "n" and lua("return vim.fn.execute('messages')"):find("select commits at both ends of the range", 1, true),
		"Filtered difftool qf Visual Us must warn instead of prefilling SHAs"
	)

	-- Test on raw difftool items (A/D/M) in work repo.
	lua([[
		local work, c4, c5 = ...
		vim.cmd.cd(work)
		vim.cmd("G difftool --name-status " .. c4 .. ".." .. c5)
		vim.cmd("copen")
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]], work, c4_sha, c5_sha)
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status ",
		"Difftool qf Normal Us must prefill blank difftool cmdline, got: " .. lua("return vim.fn.getcmdline()")
	)
	input("<Esc>")
	lua("vim.cmd('messages clear')")
	input("VjUs")
	assert(
		lua("return vim.fn.mode()") == "n" and lua("return vim.fn.execute('messages')"):find("select commits at both ends of the range", 1, true),
		"Difftool qf Visual Us must warn instead of prefilling SHAs"
	)

	-- :0Gclog still prefills parent..commit on Normal Us even though its items have fugitive_peer.
	lua([[
		local file = ...
		vim.cmd("cclose")
		vim.cmd("edit " .. vim.fn.fnameescape(file))
		vim.cmd("0Gclog")
		vim.cmd("copen")
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]], work .. "/" .. special_rel)
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "Git! difftool --name-status " .. c4_sha .. ".." .. c5_sha,
		"0Gclog qf Normal Us must still prefill commit range, got: " .. lua("return vim.fn.getcmdline()")
	)
	input("<Esc>")
	lua("vim.cmd('cclose')")
end)

pcall(vim.fn.jobstop, child)
vim.fn.delete(tmp, "rf")
if not ok then
	error(err)
end
print("Fugitive review workflow and U* tests passed")
