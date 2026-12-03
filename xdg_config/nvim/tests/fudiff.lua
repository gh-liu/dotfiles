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

-- Extract the two vim.cmd([[ ... ]]) blocks from the git section of pack.lua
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
	assert(#blocks >= 2, "Expected fugitive and ug vim.cmd blocks in pack.lua")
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

local function git(args)
	local res = vim.system(vim.list_extend({ "git" }, args), {
		cwd = work,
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

local function write_lines(rel, lines)
	local full = work .. "/" .. rel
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
	-- and fudiff.vim must export only FugitiveQfDiffTarget().
	assert(lua("return vim.fn.maparg('1Ub', 'n')") == "", "1Ub must not be mapped separately")
	assert(lua("return vim.fn.maparg('1UB', 'n')") == "", "1UB must not be mapped separately")
	assert(lua("return vim.fn.mapcheck('1', 'n')") == "", "Digit 1 must not be a Normal-mode prefix")
	assert(lua("return vim.fn.exists('*FugitiveQfDiffTarget')") == 1, "FugitiveQfDiffTarget must exist")
	assert(lua("return vim.fn.exists('*FugitiveQfReviewContext')") == 0, "FugitiveQfReviewContext must not be global")
	assert(lua("return vim.fn.exists('*FugitiveQfDiffOpen')") == 0, "FugitiveQfDiffOpen must not be global")
	assert(lua("return vim.fn.exists('*FugitiveCommitUsCmd')") == 0, "FugitiveCommitUsCmd must not be global")

	-- 2. Rename + special chars (spaces, |, <) survive :Cfilter and auto-open via Ud without echomsg spam.
	lua("vim.cmd('messages clear')")
	lua("vim.cmd('G difftool --name-status ' .. ...)", root_sha .. ".." .. c2_sha)
	lua("vim.cmd('Cfilter /new/')")
	lua("vim.cmd('cfirst')")
	input("Ud")
	local wins = diff_wins()
	assert(#wins == 2, "Expected 2 diff windows after Ud on filtered rename, got " .. vim.inspect(wins))
	assert(wins[1]:find(root_sha .. "/" .. old_rel, 1, true), "Left diff pane must be old renamed path: " .. wins[1])
	assert(wins[2]:find(c2_sha .. "/" .. new_rel, 1, true), "Right diff pane must be new path: " .. wins[2])
	local msgs = lua("return vim.fn.execute('messages')")
	assert(not msgs:find("Diff peer:", 1, true), "Ud must not emit Diff peer echomsg: " .. msgs)

	-- Statusline DiffFlag for commit <-> commit highlights the focused side.
	local sl = eval_statusline()
	local expected_commits = "[" .. root_sha:sub(1, 7) .. "->" .. c2_sha:sub(1, 7) .. "]"
	assert(sl.str:find(expected_commits, 1, true), "Expected " .. expected_commits .. " in statusline: " .. sl.str)

	-- Ud while already in diff mode refreshes diff without creating a 3rd window.
	input("Ud")
	assert(#diff_wins() == 2, "Ud in diff mode must keep 2 diff windows")
	input("Uq")
	assert(#diff_wins() == 0, "Uq must close diff mode")

	-- 1Ud prefills @~1 cmdline.
	input("1Ud")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! @~1", "1Ud cmdline mismatch")
	input("<Esc>")

	-- 3. Unstaged (INDEX->WORKTREE) and staged (commit->INDEX) diffs + DiffFlag.
	lua("vim.cmd('G difftool --name-status')")
	lua("vim.cmd('cfirst')")
	input("Ud")
	local unstaged_wins = diff_wins()
	assert(#unstaged_wins == 2, "Expected 2 diff windows for unstaged Ud")
	assert(unstaged_wins[1]:find("//0/" .. new_rel, 1, true), "Unstaged peer must be stage 0: " .. unstaged_wins[1])
	local sl_unstaged = eval_statusline().str
	assert(sl_unstaged:find("[INDEX->WORKTREE]", 1, true), "Expected [INDEX->WORKTREE], got: " .. sl_unstaged)
	input("Uq")

	lua("vim.cmd('G difftool --name-status --cached')")
	lua("vim.cmd('cfirst')")
	input("Ud")
	local sl_staged = eval_statusline().str
	local expected_staged = "[" .. c3_sha:sub(1, 7) .. "->INDEX]"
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
	assert(sl_sym:find("[INDEX->WORKTREE]", 1, true), "Symlinked git_dir must match in DiffFlag: " .. sl_sym)
	lua("vim.b.git_dir = vim.g._orig_dir; vim.cmd('tabclose!')")

	-- 5. Ud without a quickfix peer falls back to interactive :Gvdiffsplit! cmdline (and Ud<CR> runs cleanly).
	lua("vim.fn.setqflist({}, ' ', { items = {} }); vim.cmd.edit(...)", work .. "/" .. new_rel)
	input("Ud")
	assert(lua("return vim.fn.getcmdline()") == "Gvdiffsplit! ", "Ud without peer must prefill :Gvdiffsplit! ")
	input("<Esc>")

	-- 6. Quickfix Normal & Visual Us (root commit, forward/reverse selection, diverged branches).
	lua("vim.cmd('Gclog --reverse')")
	lua("vim.cmd('copen')")
	-- Line 1 = root_sha, Line 2 = c2_sha, Line 3 = c3_sha.
	lua("vim.api.nvim_win_set_cursor(0, { 1, 0 })")
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "G difftool --name-status " .. empty_tree .. ".." .. root_sha,
		"qf Normal Us on root commit must diff from empty tree"
	)
	input("<Esc>")

	lua("vim.api.nvim_win_set_cursor(0, { 2, 0 })")
	input("VjUs")
	assert(
		lua("return vim.fn.getcmdline()") == "G difftool --name-status " .. root_sha .. ".." .. c3_sha,
		"qf Visual Us forward must include oldest selected commit"
	)
	input("<Esc>")

	lua("vim.api.nvim_win_set_cursor(0, { 3, 0 })")
	input("VkUs")
	assert(
		lua("return vim.fn.getcmdline()") == "G difftool --name-status " .. root_sha .. ".." .. c3_sha,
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
		lua("return vim.fn.getcmdline()") == "G difftool --name-status " .. c3_sha .. ".." .. side_sha,
		"Diverged Visual Us must preserve selection order"
	)
	input("<Esc>")
	lua("vim.cmd('cclose')")

	-- 7. FugitiveCommit and FugitiveBlob Us handle root commits without !~ failure.
	lua("vim.cmd('Gedit ' .. ...)", root_sha)
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "G difftool --name-status " .. empty_tree .. ".." .. root_sha,
		"FugitiveCommit Us on root commit must use empty tree base"
	)
	input("<Esc>")

	lua("vim.cmd('Gedit ' .. ...)", root_sha .. ":" .. vim.fn.fnameescape(old_rel))
	input("Us")
	assert(
		lua("return vim.fn.getcmdline()") == "G difftool --name-status " .. empty_tree .. ".." .. root_sha,
		"FugitiveBlob Us on root commit must use empty tree base"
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

	-- 9. Ue / Uu / Uf accept counts cleanly via <C-U> (no E481).
	input("2Uf")
	local uf_cmd = lua("return vim.fn.getcmdline()")
	assert(uf_cmd == "G commit --fixup=" .. c3_sha:sub(1, 7), "2Uf must prefill fixup without range: " .. uf_cmd)
	input("<Esc>")

	lua("vim.v.errmsg = ''")
	input("2Ue")
	assert(lua("return vim.v.errmsg") == "", "2Ue must not throw E481: " .. lua("return vim.v.errmsg"))

	lua([[
		vim.cmd("enew!")
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { ... })
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		vim.v.errmsg = ""
	]], root_sha)
	input("2Uu")
	assert(lua("return vim.v.errmsg") == "", "2Uu must not throw E481: " .. lua("return vim.v.errmsg"))
	assert(lua("return vim.b.fugitive_type or ''") == "commit", "2Uu must open the commit under cursor")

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
end)

pcall(vim.fn.jobstop, child)
vim.fn.delete(tmp, "rf")
if not ok then
	error(err)
end
print("Fugitive review workflow and U* tests passed")
