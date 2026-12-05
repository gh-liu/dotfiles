local api = vim.api

-- :h yankring — push previous "0 into numbered registers 1..9 on unnamed yank.
local prev_reg0 = vim.fn.getreginfo("0")
api.nvim_create_autocmd("TextYankPost", {
	group = api.nvim_create_augroup("liu/yankring", { clear = true }),
	callback = function()
		if vim.v.event.operator == "y" and vim.v.event.regname == "" then
			if prev_reg0 and prev_reg0.regcontents then
				for i = 9, 2, -1 do
					local info = vim.fn.getreginfo(tostring(i - 1))
					if info and info.regcontents then
						vim.fn.setreg(tostring(i), info.regcontents, info.regtype)
					end
				end
				vim.fn.setreg("1", prev_reg0.regcontents, prev_reg0.regtype)
			end
			prev_reg0 = vim.fn.getreginfo("0")
		end
	end,
})

-- Keep cursor position after yank using a fast Lua table instead of writing vim.w on every CursorMoved.
local cursor_pos = {}
local keep_group = api.nvim_create_augroup("liu/keep_pos_yankpost", { clear = true })
api.nvim_create_autocmd({ "VimEnter", "WinEnter", "CursorMoved" }, {
	group = keep_group,
	callback = function()
		local win = api.nvim_get_current_win()
		cursor_pos[win] = api.nvim_win_get_cursor(win)
	end,
})
api.nvim_create_autocmd("TextYankPost", {
	group = keep_group,
	callback = function()
		local win = api.nvim_get_current_win()
		if vim.v.event.operator == "y" and cursor_pos[win] then
			pcall(api.nvim_win_set_cursor, win, cursor_pos[win])
		end
	end,
})
api.nvim_create_autocmd("WinClosed", {
	group = keep_group,
	callback = function(ev)
		cursor_pos[tonumber(ev.match)] = nil
	end,
})
