-- Project pickers, keymaps, and persistent query history.
local pick = require("mini.pick")
local mini_extra = require("mini.extra")
local history = require("liu.picker_history")

history.setup()

local function builtin(name, opts)
	return function()
		pick.builtin[name](opts, history.with_history(name))
	end
end

local function extra(name, opts, id)
	return function()
		mini_extra.pickers[name](opts, history.with_history(id or name))
	end
end

local maps = {
	{ "h", builtin("help"), "Help tags" },
	{ "f", builtin("files"), "Files" },
	{ "b", builtin("buffers"), "Buffers" },
	{ "g", builtin("grep_live", { tool = "rg" }), "Live grep" },
	{
		"o",
		extra("oldfiles", { current_dir = true, preserve_order = true }, "recent"),
		"Recent files in current directory",
	},
	{ "m", extra("marks"), "Marks" },
	{ "r", extra("registers"), "Paste register" },
}
for _, mapping in ipairs(maps) do
	vim.keymap.set("n", "<leader>s" .. mapping[1], mapping[2], { desc = mapping[3] })
end

vim.ui.select = function(items, opts, on_choice)
	return pick.ui_select(items, opts or {}, function(choice, index)
		on_choice(choice, index)
	end, history.with_history("ui_select"))
end
