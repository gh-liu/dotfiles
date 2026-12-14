-- https://github.com/fatih/gomodifytags
-- :Gomodifytags[!] [ARGS] - Modify struct tags for Go struct fields (bang overrides existing tags).
if vim.g.loaded_gomodifytags ~= nil then
	return
end
vim.g.loaded_gomodifytags = true

vim.api.nvim_create_user_command("Gomodifytags", function(args)
	require("liu.gomodifytags").run(args)
end, {
	range = true,
	bang = true,
	nargs = "*",
	desc = "Modify Go struct tags",
	complete = function(arg_lead, cmd_line)
		return require("liu.gomodifytags").complete(arg_lead, cmd_line)
	end,
})
