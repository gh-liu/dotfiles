-- Run from the repository root:
-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/core-config.lua
local api = vim.api
vim.g.mapleader = " "
vim.g.maplocalleader = " "
local repo_root = assert(vim.uv.fs_realpath(vim.fn.getcwd()))
local nvim_root = repo_root .. "/xdg_config/nvim"
local cfg_root = nvim_root .. "/lua/liu/config"

vim.cmd.source(nvim_root .. "/filetype.lua")
assert(vim.filetype.match({ filename = "/project/.vscode/settings.json" }) == "jsonc")
-- Neovim anchors custom patterns and separately recognizes known backup extensions.
assert(vim.filetype.match({ filename = "/project/.vscode/settings.json.unknown_suffix" }) ~= "jsonc")

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
tmp = assert(vim.uv.fs_realpath(tmp))

local child = vim.fn.jobstart({ vim.v.progpath, "--headless", "--embed", "--clean", "-i", "NONE", "-n" }, {
	rpc = true,
	env = { XDG_STATE_HOME = tmp .. "/state" },
})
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
		local cfg_root, nvim_root = ...
		vim.g.mapleader = " "
		vim.g.maplocalleader = " "
		vim.o.timeoutlen = 5000
		local clip = { ["+"] = {}, ["*"] = {} }
		vim.g.clipboard = {
			name = "memory",
			copy = {
				["+"] = function(lines) clip["+"] = lines end,
				["*"] = function(lines) clip["*"] = lines end,
			},
			paste = {
				["+"] = function() return { clip["+"], "v" } end,
				["*"] = function() return { clip["*"], "v" } end,
			},
		}
		vim.cmd.source(cfg_root .. "/keymaps.vim")
		vim.cmd.source(cfg_root .. "/commands.vim")
		dofile(cfg_root .. "/options.lua")
		dofile(cfg_root .. "/autocmds.lua")
		vim.cmd.source(nvim_root .. "/after/plugin/buf_root_dir.lua")
		vim.cmd.source(nvim_root .. "/after/plugin/image_preview.lua")
	]],
		cfg_root,
		nvim_root
	)

	-- 1. options.lua invariants: modelineexpr off, shiftwidth=0, narrowed includeexpr, window-local InsertEnter/Leave.
	lua([[
		assert(vim.o.modelineexpr == false, "modelineexpr must stay disabled")
		assert(vim.o.tabstop == 4 and vim.o.shiftwidth == 0, "shiftwidth must follow tabstop")
		assert(vim.g.loaded_python_provider == nil, "dead python2 provider guard must be removed")
		assert(vim.o.foldopen:find("insert", 1, true), "foldopen must include insert")
		assert(vim.o.foldopen:find("search", 1, true), "foldopen must keep default search")

		local function eval_inc(name)
			return vim.fn.eval((vim.o.includeexpr:gsub("v:fname", vim.fn.string(name))))
		end
		assert(eval_inc("a/pkg/app.go") == "pkg/app.go", "a/ prefix must be stripped")
		assert(eval_inc("b/pkg/app.go") == "pkg/app.go", "b/ prefix must be stripped")
		assert(eval_inc("/etc/hosts") == "/etc/hosts", "absolute path must stay intact")
		assert(eval_inc("pkg/app.go") == "pkg/app.go", "normal relative path must stay intact")

		vim.cmd("tabnew | vsplit")
		local other_win = vim.api.nvim_get_current_win()
		vim.cmd("wincmd w")
		local cur_win = vim.api.nvim_get_current_win()
		vim.api.nvim_exec_autocmds("InsertEnter", {})
		assert(vim.wo[cur_win].colorcolumn == "80,120" and vim.wo[cur_win].cursorline == false)
		assert(vim.go.colorcolumn == "" and vim.go.cursorline == true, "InsertEnter must not mutate global options")
		assert(vim.wo[other_win].colorcolumn == "" and vim.wo[other_win].cursorline == true, "other window must stay unaffected")
		local float_buf = vim.api.nvim_create_buf(false, true)
		local float_win = vim.api.nvim_open_win(float_buf, false, { relative = "editor", row = 1, col = 1, width = 10, height = 3 })
		assert(vim.wo[float_win].colorcolumn == "", "floating window must not inherit insert colorcolumn")
		vim.api.nvim_win_close(float_win, true)
		vim.api.nvim_exec_autocmds("InsertLeave", {})
		assert(vim.wo[cur_win].colorcolumn == "" and vim.wo[cur_win].cursorline == true)
		vim.cmd("tabclose!")
	]])

	-- 2. autocmds.lua: FocusLost single save, BufReadPost excludes gitcommit & background bufload, delete_noname rechecks state.
	lua(
		[[
		local tmp = ...
		assert(#vim.api.nvim_get_autocmds({ group = "liu/focus", event = "FocusGained" }) == 0, "FocusGained checktime should be removed")
		assert(#vim.api.nvim_get_autocmds({ group = "liu/focus", event = "FocusLost" }) == 1, "FocusLost must only register once")

		local commit_file = tmp .. "/COMMIT_EDITMSG"
		vim.fn.writefile({ "", "# comment 1", "# comment 2" }, commit_file)
		vim.cmd("tabnew " .. vim.fn.fnameescape(commit_file))
		vim.bo.filetype = "gitcommit"
		vim.api.nvim_buf_set_mark(0, '"', 3, 0, {})
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		vim.api.nvim_exec_autocmds("BufReadPost", { buffer = 0 })
		assert(vim.api.nvim_win_get_cursor(0)[1] == 1, "gitcommit must stay on line 1")

		local normal_file = tmp .. "/normal.txt"
		vim.fn.writefile({ "one", "two", "three" }, normal_file)
		vim.cmd("edit " .. vim.fn.fnameescape(normal_file))
		vim.api.nvim_buf_set_mark(0, '"', 3, 0, {})
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		vim.api.nvim_exec_autocmds("BufReadPost", { buffer = 0 })
		assert(vim.api.nvim_win_get_cursor(0)[1] == 3, "normal file must restore last mark line")

		-- Background bufload must not jump the active window's cursor.
		local bg_file = tmp .. "/bg.txt"
		vim.fn.writefile({ "a", "b", "c", "d" }, bg_file)
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		local bg_buf = vim.fn.bufadd(bg_file)
		vim.fn.bufload(bg_buf)
		vim.api.nvim_buf_set_mark(bg_buf, '"', 4, 0, {})
		vim.api.nvim_exec_autocmds("BufReadPost", { buffer = bg_buf })
		assert(vim.api.nvim_win_get_cursor(0)[1] == 1, "background BufReadPost must not move active window cursor")

		-- Re-shown [No Name] buffer must not be deleted by scheduled BufHidden cleanup.
		vim.cmd("enew")
		local noname = vim.api.nvim_get_current_buf()
		vim.cmd("edit " .. vim.fn.fnameescape(normal_file))
		vim.cmd("buffer " .. noname)
		vim.wait(50)
		assert(vim.api.nvim_buf_is_valid(noname), "re-shown [No Name] buffer must survive BufHidden cleanup")
		vim.cmd("tabclose!")
	]],
		tmp
	)

	-- PNG preview follows the active window, not background buffer reads.
	lua(
		[[
		local tmp = ...
		local png = tmp .. "/preview.PNG"
		local bytes = vim.base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jE1sAAAAASUVORK5CYII=")
		local uv = vim.uv
		local fd = assert(uv.fs_open(png, "w", 384))
		assert(uv.fs_write(fd, bytes, 0) == #bytes)
		assert(uv.fs_close(fd))
		local img = vim.ui.img
		local set, del, supported = img.set, img.del, img._supported
		local shown, hidden, resized = 0, 0, 0
		local api = vim.api
		local owner = api.nvim_get_current_win()
		local canvas, canvas_buf
		vim.wo.winbar = "Preview test"
		img._supported = function() return true end
		img.set = function(data, opts)
			if type(data) == "number" then
				assert(data == shown, "resize must keep the same image ID")
				local config = api.nvim_win_get_config(canvas)
				local win = vim.fn.getwininfo(owner)[1]
				assert(opts.height == win.height and config.height == win.height, "resize must update the image and canvas")
				resized = resized + 1
				return data
			end
			assert(data == bytes, "preview must pass raw PNG bytes")
			assert(api.nvim_get_current_win() == owner and api.nvim_buf_get_name(0) == png, "canvas must not take focus")
			local win = vim.fn.getwininfo(owner)[1]
			assert(opts.row == win.winrow + win.winbar and opts.col == win.wincol, "preview must cover the content area")
			canvas = nil
			for _, id in ipairs(api.nvim_tabpage_list_wins(0)) do
				local config = api.nvim_win_get_config(id)
				if config.relative == "editor" and not config.focusable then
					canvas = id
					assert(config.row == opts.row - 1 and config.col == opts.col - 1, "canvas and image must align")
					assert(config.width == win.width and config.height == win.height, "canvas must hide the entire file text")
					assert(config.border == "none" and vim.wo[id].winblend == 0, "canvas must be opaque and borderless")
				end
			end
			assert(canvas, "preview needs a canvas")
			canvas_buf = api.nvim_win_get_buf(canvas)
			assert(vim.deep_equal(api.nvim_buf_get_lines(canvas_buf, 0, -1, false), { "" }), "canvas must be blank")
			shown = shown + 1
			return shown
		end
		img.del = function(id)
			assert(id == shown, "only the active preview should be removed")
			hidden = hidden + 1
		end

		vim.cmd("edit " .. vim.fn.fnameescape(png))
		assert(vim.wait(100, function() return shown == 1 end), ":edit should show a PNG")
		local lines = vim.o.lines
		vim.o.lines = lines + 5
		api.nvim_exec_autocmds("WinResized", {})
		assert(resized > 0, "resizing the window must update the preview")
		local background_png = tmp .. "/background.png"
		assert(uv.fs_copyfile(png, background_png))
		vim.fn.bufload(vim.fn.bufadd(background_png))
		local settled = false
		vim.schedule(function() settled = true end)
		assert(vim.wait(100, function() return settled end))
		assert(shown == 1 and hidden == 0 and api.nvim_win_is_valid(canvas), "background bufload must not replace the preview")
		vim.cmd("enew")
		assert(hidden == 1, "leaving the PNG must remove its preview")
		assert(not api.nvim_win_is_valid(canvas) and not api.nvim_buf_is_valid(canvas_buf), "leaving must free the canvas")
		vim.cmd("edit " .. vim.fn.fnameescape(png))
		assert(vim.wait(100, function() return shown == 2 end), "returning to a loaded PNG should show it again")
		api.nvim_win_close(canvas, true)
		assert(hidden == 2, "closing the canvas directly must remove its image")
		vim.cmd("enew")
		vim.wo.winbar = ""
		vim.o.lines = lines
		img.set, img.del, img._supported = set, del, supported
	]],
		tmp
	)

	-- 3. commands.vim: :R handles pipes & quotes, :AddModeline omits empty filetype.
	lua([[
		vim.cmd("tabnew")
		vim.cmd('R echo 1 | echo 2')
		local r_lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
		local r_text = table.concat(r_lines, "\n")
		assert(r_text:find("1", 1, true) and r_text:find("2", 1, true), ":R with | failed: " .. r_text)
		vim.cmd('R! echo "hello"')
		assert(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):find("hello", 1, true))

		vim.cmd("enew")
		vim.bo.filetype = ""
		vim.cmd("AddModeline")
		local m1 = vim.api.nvim_buf_get_lines(0, -2, -1, false)[1]
		assert(not m1:find("filetype=", 1, true), "empty filetype must be omitted: " .. m1)
		vim.bo.filetype = "lua"
		vim.cmd("AddModeline")
		local m2 = vim.api.nvim_buf_get_lines(0, -2, -1, false)[1]
		assert(m2:find("filetype=lua", 1, true), "non-empty filetype must be included: " .. m2)
		vim.cmd("tabclose!")
	]])

	-- 4. keymaps.vim: <leader><leader>, 2zm, y<leader>, cdc, cdr (repo + worktree + non-git), d<leader>, gs, yA, Visual [p/]p, yY/gq=.
	-- <leader><leader> switches to the alternate buffer; cO and [<tab>/]<tab> are removed.
	lua([[
		assert(vim.fn.maparg("cO", "n") == "", "cO must be removed")
		assert(vim.fn.maparg("z ", "n") == "", "z<leader> must be removed")
		assert(vim.fn.maparg("[<Tab>", "n") == "" and vim.fn.maparg("]<Tab>", "n") == "", "[<Tab>/]<Tab> must be removed")
		vim.cmd("tabnew")
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { "first" })
		local first = vim.api.nvim_get_current_buf()
		vim.cmd("enew")
		local second = vim.api.nvim_get_current_buf()
		assert(first ~= second)
		_G._alt_first = first
	]])
	input("<leader><leader>")
	assert(lua("return vim.api.nvim_get_current_buf() == _G._alt_first"), "<leader><leader> must switch to alternate buffer")
	lua("vim.cmd('enew!')")

	-- 2zm must not error with E481.
	lua([[
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a", "  b", "    c", "      d" })
		vim.wo.foldmethod = "indent"
		vim.wo.foldenable = false
		vim.api.nvim_win_set_cursor(0, { 4, 0 })
	]])
	input("2zm")
	assert(lua("return vim.wo.foldenable") == true, "2zm must enable folding cleanly")

	-- y<leader> on regex-metachar directory returns relative path and does not leak g:path.
	local tricky = tmp .. "/my+dir"
	local spaced = tmp .. "/dir with space"
	local git_repo = tmp .. "/my repo"
	local git_sub = git_repo .. "/sub/dir"
	local git_wt = tmp .. "/my wt"
	vim.fn.mkdir(tricky, "p")
	vim.fn.mkdir(spaced, "p")
	vim.fn.mkdir(git_repo .. "/.git", "p")
	vim.fn.mkdir(git_sub, "p")
	vim.fn.mkdir(git_wt .. "/nested", "p")
	vim.fn.writefile({ "gitdir: " .. git_repo .. "/.git/worktrees/wt" }, git_wt .. "/.git")
	vim.fn.writefile({ "hello" }, tricky .. "/file.txt")
	vim.fn.writefile({ "spaced" }, spaced .. "/note.txt")
	vim.fn.writefile({ "sub" }, git_sub .. "/a.txt")
	vim.fn.writefile({ "wt" }, git_wt .. "/nested/b.txt")

	lua("local d, f = ...; vim.cmd.cd(d); vim.cmd.edit(f)", tricky, tricky .. "/file.txt")
	input("y<leader>")
	assert(lua("return vim.fn.getreg('+')") == "file.txt", "y<leader> must return relative path in regex-char cwd")
	assert(lua("return vim.g.path == nil"), "y<leader> must not leak g:path")
	input("1y<leader>")
	assert(lua("return vim.fn.getreg('+')") == "file.txt:1", "1y<leader> must append line number")

	-- cdc on path with spaces.
	lua("vim.cmd.edit(...)", spaced .. "/note.txt")
	input("cdc")
	assert(lua("return vim.fn.getcwd(0)") == spaced, "cdc must handle directories with spaces")

	-- cdr on normal git repo, git worktree (.git file), and non-git dir.
	lua("vim.cmd.edit(...)", git_sub .. "/a.txt")
	input("cdr")
	assert(lua("return vim.fn.getcwd(0)") == git_repo, "cdr must cd to git repo root with spaces")

	lua("vim.cmd.edit(...)", git_wt .. "/nested/b.txt")
	input("cdr")
	assert(lua("return vim.fn.getcwd(0)") == git_wt, "cdr must cd to git worktree root (.git file)")

	lua("local d, f = ...; vim.cmd.cd(d); vim.cmd.edit(f); vim.cmd('messages clear')", spaced, spaced .. "/note.txt")
	input("cdr")
	assert(lua("return vim.fn.getcwd(0)") == spaced, "cdr outside git must leave cwd unchanged")
	assert(lua("return vim.fn.execute('messages')"):find("Not inside a Git repository", 1, true))

	-- Visual gs escapes regex metacharacters.
	lua([[
		vim.cmd("tabnew")
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { "foo.bar[0] fooXbar0" })
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]])
	input("v9lgsREPLACED<Esc>")
	assert(
		lua("return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]") == "REPLACED fooXbar0",
		"Visual gs must escape literal pattern"
	)

	-- Visual [p / ]p exits Visual mode after pasting.
	lua([[
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { "first", "second" })
		vim.fn.setreg("a", "INSERTED")
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
	]])
	input('v"a]p')
	assert(lua("return vim.fn.mode()") == "n", "Visual ]p must return to Normal mode")
	assert(
		lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)[2]") == "INSERTED",
		"Visual ]p must paste specified register"
	)

	-- yA toggles arglist membership even after :cd changes relative path representation.
	lua("local d, f = ...; vim.cmd('silent! %argdelete'); vim.cmd.cd(d); vim.cmd.edit(f)", tmp, tricky .. "/file.txt")
	input("yA")
	assert(lua("return #vim.fn.argv()") == 1, "yA must add current buffer to arglist")
	lua("vim.cmd.cd(...)", tricky)
	input("yA")
	assert(lua("return #vim.fn.argv()") == 0, "yA must delete current buffer from arglist after :cd")

	-- yY does not move cursor or leak b:_winview.
	lua([[
		vim.cmd("enew")
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { "alpha", "beta" })
		vim.api.nvim_win_set_cursor(0, { 2, 2 })
	]])
	input("yY")
	assert(lua("return vim.fn.getreg('+')") == "alpha\nbeta\n", "yY must yank whole buffer")
	assert(lua("return vim.api.nvim_win_get_cursor(0)[1]") == 2, "yY must preserve cursor")
	assert(lua("return vim.b._winview == nil"), "yY must not leak b:_winview")
end)

vim.fn.jobstop(child)
vim.fn.delete(tmp, "rf")

if not ok then
	error(err)
end
print("All core-config tests passed")
