-- Replay the last bracket mapping with either direction, preserving its suffix.
if vim.g.loaded_bracket_repeat ~= nil or vim.fn.exists("##CmdAtom") == 0 then
	return
end
vim.g.loaded_bracket_repeat = true

local function mapped(lhs)
	return vim.fn.maparg(vim.fn.keytrans(lhs), "n") ~= ""
end

local suffix
vim.api.nvim_create_autocmd("CmdAtom", {
	group = vim.api.nvim_create_augroup("liu/bracket_repeat", { clear = true }),
	pattern = "mapping",
	callback = function(ev)
		local lhs = ev.data.lhs
		if lhs:match("^[%[%]].") and mapped(lhs) then
			suffix = lhs:sub(2)
		end
	end,
})

for key, direction in pairs({ ["@["] = "[", ["@{"] = "[", ["@]"] = "]", ["@}"] = "]" }) do
	vim.keymap.set("n", key, function()
		if not suffix then
			return
		end
		local lhs = direction .. suffix
		-- A buffer-local mapping may no longer exist. Don't fall back to a builtin.
		if mapped(lhs) then
			vim.cmd.normal({ args = { vim.v.count == 0 and lhs or vim.v.count .. lhs } })
		end
	end, { desc = "Repeat last bracket mapping with " .. direction })
end
