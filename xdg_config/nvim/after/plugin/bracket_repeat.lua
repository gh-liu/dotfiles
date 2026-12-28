-- Replay the last bracket mapping with `;` (`]`) / `,` (`[`), preserving its suffix.
-- Falls back to the prior `;`/`,` mapping (e.g. vim-sneak) or built-in `;`/`,` after `f`/`F`/`t`/`T`/`s`/`S`.
if vim.g.loaded_bracket_repeat ~= nil or vim.fn.exists("##CmdAtom") == 0 then
	return
end
vim.g.loaded_bracket_repeat = true

local function mapped(lhs)
	return vim.fn.maparg(vim.fn.keytrans(lhs), "n") ~= ""
end

local fallback = {}
for _, key in ipairs({ ";", "," }) do
	local m = vim.fn.maparg(key, "n", false, true)
	if m and m.rhs and m.rhs ~= "" then
		fallback[key] = { rhs = vim.keycode(m.rhs), remap = m.noremap == 0 }
	end
end

local suffix
vim.api.nvim_create_autocmd("CmdAtom", {
	group = vim.api.nvim_create_augroup("liu/bracket_repeat", { clear = true }),
	callback = function(ev)
		local data = ev.data or {}
		local lhs = data.lhs
		if lhs == ";" or lhs == "," then
			return
		end
		local kind = ev.match
		if
			(kind == "motion" and type(data.cmd) == "string" and data.cmd:match("^[fFtT]$"))
			or (kind == "operator" and type(data.cmd) == "string" and data.cmd:match("^[fFtT]"))
			or (
				kind == "excmd"
				and type(data.text) == "string"
				and (data.text:find("sneak#wrap", 1, true) or data.text:find("sneak#reset", 1, true))
			)
		then
			suffix = nil
			return
		end
		if
			(kind == "mapping" or kind == "excmd" or kind == "motion")
			and type(lhs) == "string"
			and lhs:match("^[%[%]].")
			and mapped(lhs)
		then
			suffix = lhs:sub(2)
		end
	end,
})

for key, direction in pairs({ [","] = "[", [";"] = "]" }) do
	vim.keymap.set("n", key, function()
		local count = vim.v.count == 0 and "" or tostring(vim.v.count)
		if suffix then
			local lhs = direction .. suffix
			-- A buffer-local mapping may no longer exist. Don't fall back to a builtin.
			if mapped(lhs) then
				vim.api.nvim_feedkeys(count .. lhs, "mi", false)
			end
			return
		end
		local fb = fallback[key]
		if fb then
			vim.api.nvim_feedkeys(count .. fb.rhs, fb.remap and "mi" or "ni", false)
		else
			vim.api.nvim_feedkeys(count .. key, "ni", false)
		end
	end, { desc = "Repeat last motion or bracket mapping (" .. direction .. ")" })
end
