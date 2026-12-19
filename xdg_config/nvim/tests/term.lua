-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/term.lua
local api, fn, uv = vim.api, vim.fn, vim.uv
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.cmd.source(root .. "/after/plugin/term.lua")

local original_cwd = fn.getcwd()
local tmp = fn.tempname()
local dirs = { tmp .. "/hostless dir", tmp .. "/host dir" }
local job
local ok, err = xpcall(function()
	local original_buf = api.nvim_get_current_buf()
	local hidden_buf = api.nvim_create_buf(false, true)
	vim.o.laststatus = 2
	vim.wo.statusline = "original"
	vim.wo.signcolumn = "yes"
	job = api.nvim_buf_call(hidden_buf, function()
		return fn.jobstart({ "/bin/sh", "-c", "read -r line" }, { term = true })
	end)
	assert(job > 0, "could not start hidden terminal job")
	assert(api.nvim_get_current_buf() == original_buf)
	assert(vim.o.laststatus == 2, "hidden terminal changed laststatus")
	assert(vim.wo.statusline == "original", "hidden terminal changed the active statusline")
	assert(vim.wo.signcolumn == "yes", "hidden terminal changed the active signcolumn")
	api.nvim_set_current_buf(hidden_buf)
	assert(vim.o.laststatus == 0, "entering the terminal did not hide the statusline")
	local ansi_buf = api.nvim_create_buf(false, true)
	api.nvim_set_current_buf(ansi_buf)
	assert(vim.o.laststatus == 2, "switching to a non-job buffer did not restore laststatus")
	vim.wo[0][0].statusline = "original"
	vim.wo[0][0].signcolumn = "yes"
	local ansi_chan = api.nvim_open_term(ansi_buf, {})
	assert(vim.o.laststatus == 2, "nvim_open_term hid laststatus")
	assert(vim.wo[0][0].statusline == "original", "nvim_open_term overwrote statusline")
	assert(vim.wo[0][0].signcolumn ~= "auto", "term.lua set signcolumn=auto on nvim_open_term")
	assert(api.nvim_get_mode().mode == "nt", "nvim_open_term entered terminal-job mode: " .. api.nvim_get_mode().mode)
	api.nvim_set_current_buf(hidden_buf)
	assert(vim.o.laststatus == 0, "re-entering interactive terminal did not hide laststatus")
	api.nvim_set_current_buf(ansi_buf)
	assert(vim.o.laststatus == 2, "switching from interactive terminal to nvim_open_term did not restore laststatus")
	fn.chanclose(ansi_chan)
	api.nvim_buf_delete(ansi_buf, { force = true })
	api.nvim_set_current_buf(original_buf)
	assert(vim.o.laststatus == 2, "leaving the terminal did not restore laststatus")
	fn.jobstop(job)
	job = nil
	api.nvim_buf_delete(hidden_buf, { force = true })

	for i, dir in ipairs(dirs) do
		fn.mkdir(dir, "p")
		local uri = vim.uri_from_fname(dir)
		if i == 2 then
			uri = uri:gsub("^file://", "file://shell-host")
		end
		local buf = api.nvim_create_buf(false, true)
		api.nvim_set_current_buf(buf)
		job = fn.jobstart({
			"/bin/sh",
			"-c",
			[[printf '\033]7;%s\007\r\n\033]133;A\007prompt' "$1"; read -r line]],
			"sh",
			uri,
		}, { term = true })
		assert(job > 0, "could not start terminal job")
		local ns = api.nvim_get_namespaces()["liu/term/prompt"]
		assert(
			vim.wait(2000, function()
				return #api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) == 1
			end),
			"OSC 133 did not create a prompt sign"
		)
		assert(uv.fs_realpath(fn.getcwd()) == uv.fs_realpath(dir), ("OSC 7 %s left cwd at %s"):format(uri, fn.getcwd()))
		fn.jobstop(job)
		job = nil
		api.nvim_buf_delete(buf, { force = true })
	end

	-- Singleton <C-s> :shell toggler: tab open, jump back, and [N]<C-s> bottom split.
	vim.o.shell = "/bin/sh"
	local origin_win = api.nvim_get_current_win()
	local origin_tab = api.nvim_get_current_tabpage()
	vim.cmd("normal " .. api.nvim_replace_termcodes("<C-s>", true, false, true))
	local shell_buf = api.nvim_get_current_buf()
	assert(api.nvim_buf_get_name(shell_buf):sub(-6) == ":shell", "Expected :shell buffer")
	assert(api.nvim_get_current_tabpage() ~= origin_tab, "<C-s> should open :shell in a new tab")
	assert(not vim.bo[shell_buf].buflisted, ":shell must be unlisted")
	vim.cmd.stopinsert()
	vim.cmd("normal " .. api.nvim_replace_termcodes("<C-s>", true, false, true))
	assert(api.nvim_get_current_win() == origin_win, "Second <C-s> must return to previous window")
	vim.cmd("normal 8" .. api.nvim_replace_termcodes("<C-s>", true, false, true))
	assert(api.nvim_get_current_buf() == shell_buf, "8<C-s> must reuse the singleton :shell buffer")
	assert(api.nvim_get_current_tabpage() == origin_tab, "8<C-s> must open a split in the current tab")
	assert(api.nvim_win_get_height(0) == 8, "8<C-s> must use requested split height")
	vim.cmd.stopinsert()
	local jid = vim.b[shell_buf].terminal_job_id
	if jid and jid > 0 then
		fn.jobstop(jid)
	end
	api.nvim_buf_delete(shell_buf, { force = true })
end, debug.traceback)
if job and job > 0 then
	fn.jobstop(job)
end
vim.cmd.lcd(original_cwd)
fn.delete(tmp, "rf")
assert(ok, err)
print("Terminal OSC 7 and OSC 133 tests passed")
