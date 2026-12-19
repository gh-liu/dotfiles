-- Project pickers, keymaps, and persistent query history.
if vim.g.loaded_mini_pick ~= nil then
	return
end
vim.g.loaded_mini_pick = true

local api = vim.api
local aug_pick = api.nvim_create_augroup("liu/mini_pick", { clear = true })

local function load_pick()
	local pick = require("mini.pick")
	if _G.MiniPick == nil then
		pick.setup()
	end
	return pick
end

local function load_extra()
	load_pick()
	local extra = require("mini.extra")
	if _G.MiniExtra == nil then
		extra.setup()
	end
	return extra
end

api.nvim_create_autocmd("CmdUndefined", {
	group = aug_pick,
	pattern = "Pick",
	once = true,
	callback = function()
		load_extra()
	end,
})

-- Section: Persistent query history

local pick
local entries = {}
local ids = {}
local cursor, draft, history_dir
local back_prefix = "liu_history_back_"
local history_limit = 1000

local function history_path(id)
	return history_dir .. "/" .. id .. ".jsonl"
end

local function warn(id, message)
	vim.schedule(function()
		vim.notify(("Picker history (%s): %s"):format(id, message), vim.log.levels.WARN)
	end)
end

local function queries_for(id)
	if entries[id] then
		return entries[id]
	end
	local queries = {}
	entries[id] = queries
	local path = history_path(id)
	local stat, _, code = vim.uv.fs_stat(path)
	if not stat and code == "ENOENT" then
		return queries
	end
	local ok, lines = pcall(vim.fn.readfile, path, "", -history_limit)
	if not ok then
		warn(id, tostring(lines))
		return queries
	end
	local invalid = false
	for _, line in ipairs(lines) do
		local decoded, query = pcall(vim.json.decode, line)
		if
			decoded
			and vim.islist(query)
			and #query > 0
			and vim.iter(query):all(function(part)
				return type(part) == "string"
			end)
		then
			if not vim.deep_equal(queries[#queries], query) then
				queries[#queries + 1] = query
			end
		else
			invalid = true
		end
	end
	if invalid then
		warn(id, "ignored invalid records")
	end
	return queries
end

local function record(id, query)
	local queries = queries_for(id)
	if vim.deep_equal(queries[#queries], query) then
		return
	end
	queries[#queries + 1] = query
	if #queries > history_limit then
		table.remove(queries, 1)
	end

	local ok, mkdir_err = pcall(vim.fn.mkdir, history_dir, "p", 448)
	if not ok then
		warn(id, tostring(mkdir_err))
		return
	end
	local fd, open_err = vim.uv.fs_open(history_path(id), "a", 384)
	if not fd then
		warn(id, open_err or "could not open history")
		return
	end
	-- Append a complete record without rewriting any records from other instances.
	local line = vim.json.encode(query) .. "\n"
	local written, write_err = vim.uv.fs_write(fd, line, -1)
	local closed, close_err = vim.uv.fs_close(fd)
	if written ~= #line or not closed then
		warn(id, write_err or close_err or "incomplete history write")
	end
end

local function recall(id, step)
	local queries = queries_for(id)
	if #queries == 0 then
		return
	end
	local current = cursor or (#queries + 1)
	local next_cursor = math.max(1, math.min(#queries + 1, current + step))
	if next_cursor == current then
		return
	end
	if not cursor then
		draft = pick.get_picker_query()
	end
	if next_cursor > #queries then
		local restored = draft
		cursor, draft = nil, nil
		pick.set_picker_query(restored)
		return
	end
	cursor = next_cursor
	pick.set_picker_query(queries[cursor])
end

local function move_caret(key, count)
	if count > 0 then
		vim.api.nvim_feedkeys(vim.keycode(key):rep(count), "ni", false)
	end
end

local function move_to_start()
	move_caret("<Left>", pick.get_picker_state().caret - 1)
end

local function move_to_end()
	move_caret("<Right>", #pick.get_picker_query() + 1 - pick.get_picker_state().caret)
end

local function setup_history()
	local group = vim.api.nvim_create_augroup("liu/picker_history", { clear = true })
	vim.api.nvim_create_autocmd("User", {
		group = group,
		pattern = "MiniPickStart",
		callback = function()
			local mappings = pick.get_picker_opts().mappings
			if not mappings or not mappings.liu_caret_end then
				return
			end
			local overrides = { liu_caret_end_ctrl = { char = "<C-e>", func = move_to_end } }
			-- grep_live adds its own Ctrl-E mapping while constructing the picker.
			if mappings.switch_method and mappings.switch_method.char == "<C-e>" then
				overrides.switch_method = { char = "<M-e>", func = mappings.switch_method.func }
			end
			pick.set_picker_opts({ mappings = overrides })
		end,
	})
	vim.api.nvim_create_autocmd("User", {
		group = group,
		pattern = "MiniPickStop",
		callback = function()
			cursor, draft = nil, nil
			local query = pick.get_picker_query()
			if not query or #query == 0 then
				return
			end
			-- A named mapping carries the ID even when a picker starts asynchronously or renames its window.
			local mappings = pick.get_picker_opts().mappings
			for key in pairs(mappings) do
				local id = ids[key]
				if id then
					record(id, query)
					break
				end
			end
		end,
	})
end

local function with_history(id, opts)
	if not pick then
		pick = require("mini.pick")
		history_dir = vim.fn.stdpath("state") .. "/liu/picker-history"
		setup_history()
	end
	assert(id:match("^[%w_]+$"), "Invalid picker history ID")
	local back = back_prefix .. id
	ids[back] = id
	return vim.tbl_deep_extend("force", opts or {}, {
		mappings = {
			[back] = {
				char = "<C-k>",
				func = function()
					recall(id, -1)
				end,
			},
			liu_history_forward = {
				char = "<C-j>",
				func = function()
					recall(id, 1)
				end,
			},
			liu_caret_start = { char = "<Home>", func = move_to_start },
			liu_caret_start_ctrl = { char = "<C-a>", func = move_to_start },
			liu_caret_end = { char = "<End>", func = move_to_end },
			liu_caret_left = {
				char = "<C-b>",
				func = function()
					move_caret("<Left>", 1)
				end,
			},
			liu_caret_right = {
				char = "<C-f>",
				func = function()
					move_caret("<Right>", 1)
				end,
			},
			mark_all = "<M-a>",
			scroll_up = "",
			scroll_down = "",
		},
	})
end

-- grI uses the same history without exposing picker state or setup.
package.loaded["liu.picker_history"] = { with_history = with_history }

local function builtin(name, opts)
	return function()
		load_pick().builtin[name](opts, with_history(name))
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
		return require("mini.pick").default_match(items, inds, path and vim.fn.split(path, "\\zs") or query)
	end,
	choose = function(item)
		local pick = require("mini.pick")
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
	local history_opts = with_history("files")
	load_pick().builtin.files(nil, vim.tbl_extend("error", location_opts, history_opts))
end

local function extra(name, opts, id)
	return function()
		load_extra().pickers[name](opts, with_history(id or name))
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

local orig_select = vim.ui.select
vim.ui.select = function(items, opts, on_choice)
	local ok, pick = pcall(load_pick)
	if not ok then
		return orig_select(items, opts, on_choice)
	end
	return pick.ui_select(items, opts or {}, function(choice, index)
		on_choice(choice, index)
	end, with_history("ui_select"))
end
