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

-- Section: Jump to a line from the file picker

local function split_file_query(query)
	return table.concat(query):match("^(.+):([0-9]*)$")
end

local file_location_source = {
	match = function(items, inds, query)
		-- Keep the same matches when ':' is typed before the line number.
		local path = split_file_query(query)
		return pick.default_match(items, inds, path and vim.fn.split(path, "\\zs") or query)
	end,
	choose = function(item)
		local _, line = split_file_query(pick.get_picker_query())
		local lnum = tonumber(line)
		if lnum and lnum > 0 then
			return pick.default_choose({ path = item, lnum = lnum })
		end
		return pick.default_choose(item)
	end,
}

local function files()
	local location_opts = { source = file_location_source }
	local history_opts = history.with_history("files")
	pick.builtin.files(nil, vim.tbl_extend("error", location_opts, history_opts))
end

local function extra(name, opts, id)
	return function()
		mini_extra.pickers[name](opts, history.with_history(id or name))
	end
end

-- Section: Project picker mappings

local maps = {
	{ "h", builtin("help"), "Help tags" },
	{ "f", files, "Files" },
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

-- Section: Use the picker for selection prompts

vim.ui.select = function(items, opts, on_choice)
	return pick.ui_select(items, opts or {}, function(choice, index)
		on_choice(choice, index)
	end, history.with_history("ui_select"))
end
