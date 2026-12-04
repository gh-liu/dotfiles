-- nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/term.lua
local api, fn = vim.api, vim.fn
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.cmd.source(root .. "/after/plugin/term.lua")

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
	api.nvim_set_current_buf(original_buf)
	assert(vim.o.laststatus == 2, "leaving the terminal did not restore laststatus")
	fn.jobstop(job)
	job = nil
	api.nvim_buf_delete(hidden_buf, { force = true })

end, debug.traceback)
if job and job > 0 then
	fn.jobstop(job)
end
assert(ok, err)
print("Terminal window state tests passed")
