-- Operator-pending "." repeats the last recorded motion (d., y., c.), driven by |CmdAtom|.
if vim.g.loaded_motion_repeat ~= nil or vim.fn.exists("##CmdAtom") == 0 then
	return
end
vim.g.loaded_motion_repeat = true

local api = vim.api
local aug = api.nvim_create_augroup("liu/motion_repeat", { clear = true })

local motion
local function remember_motion(atom)
	if atom.changed then
		return
	elseif atom.type == "motion" then
		motion = atom
	elseif atom.type == "mapping" then
		for _, step in ipairs(atom.atoms or {}) do
			remember_motion(step)
		end
	end
end

vim.keymap.set("o", ".", function()
	if not motion or motion.keys == "" or (not motion.keys and (not motion.lhs or motion.lhs == "")) then
		return "<Esc>"
	elseif motion.keys then
		return motion.keys
	end
	api.nvim_feedkeys(motion.lhs, "mi", false)
	return ""
end, { expr = true, desc = "Repeat last motion" })

api.nvim_create_autocmd("CmdAtom", {
	group = aug,
	callback = function(ev)
		local atom = ev.data
		if atom.type == "motion" or atom.type == "mapping" then
			remember_motion(atom)
		end
	end,
})
