if false then
	return
end

local augroups = {}

-- :h yankring
local prev_reg0 = vim.fn.getreginfo("0")
augroups.yankring = {
	yankring = {
		event = { "TextYankPost" },
		callback = function()
			if vim.v.event.operator == "y" and vim.v.event.regname == "" then
				if prev_reg0 and prev_reg0.regcontents then
					for i = 9, 2, -1 do -- Shift numbered registers 1..8 -> 2..9.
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
	},
}

augroups.keep_pos_yankpost = {
	save_cursor_position = {
		event = { "VimEnter", "CursorMoved" },
		callback = function()
			vim.b.cursor_pos = vim.fn.getpos(".")
		end,
	},
	yank_restore_cursor = {
		event = "TextYankPost",
		callback = function()
			if vim.v.event.operator == "y" and vim.b.cursor_pos then
				vim.fn.setpos(".", vim.b.cursor_pos)
			end
		end,
	},
}

for group, commands in pairs(augroups) do
	local augroup = vim.api.nvim_create_augroup("liu/" .. group, { clear = true })
	for _, opts in pairs(commands) do
		local event = opts.event
		opts.event = nil
		opts.group = augroup
		vim.api.nvim_create_autocmd(event, opts)
	end
end
