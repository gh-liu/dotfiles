-- Yank enhancements: :h yankring ("1-"9 history on unnamed yank) and cursor restoration on Normal-mode y<motion>.
local api = vim.api

-- :h yankring — push previous "0 into numbered registers 1..9 on unnamed yank.
local yankring_group = api.nvim_create_augroup("liu/yankring", { clear = true })
local prev_reg0
api.nvim_create_autocmd("VimEnter", {
	group = yankring_group,
	once = true,
	callback = function()
		if not prev_reg0 then
			prev_reg0 = vim.fn.getreginfo("0")
		end
	end,
})
api.nvim_create_autocmd("TextYankPost", {
	group = yankring_group,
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

-- Keep cursor position after Normal-mode yank without a global CursorMoved autocmd.
local pre_yank
local keep_group = api.nvim_create_augroup("liu/keep_pos_yankpost", { clear = true })
api.nvim_create_autocmd("ModeChanged", {
	group = keep_group,
	pattern = "*:no*",
	callback = function()
		if vim.v.operator == "y" then
			local win = api.nvim_get_current_win()
			pre_yank = {
				win = win,
				buf = api.nvim_get_current_buf(),
				pos = api.nvim_win_get_cursor(win),
			}
		end
	end,
})
api.nvim_create_autocmd("TextYankPost", {
	group = keep_group,
	callback = function()
		local snap = pre_yank
		pre_yank = nil
		if
			vim.v.event.operator == "y"
			and snap
			and snap.win == api.nvim_get_current_win()
			and snap.buf == api.nvim_get_current_buf()
		then
			pcall(api.nvim_win_set_cursor, snap.win, snap.pos)
		end
	end,
})
