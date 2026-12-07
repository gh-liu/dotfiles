local undo = { vim.b.undo_ftplugin }
for lhs, rhs in pairs({
	["true"] = "True",
	["false"] = "False",
	null = "None",
	none = "None",
	["nil"] = "None",
}) do
	vim.cmd.inoreabbrev("<buffer> " .. lhs .. " " .. rhs)
	undo[#undo + 1] = "iunabbrev <buffer> " .. lhs
end
vim.b.undo_ftplugin = table.concat(undo, " | ")
