-- https://github.com/fatih/gomodifytags
-- :Gomodifytags[!] [ARGS] - Modify struct tags for Go struct fields (bang overrides existing tags).
local api = vim.api

vim.api.nvim_buf_create_user_command(0, "Gomodifytags", function(args)
	package.loaded["liu._gomodifytags"].run(args)
end, {
	range = true,
	bang = true,
	nargs = "*",
	desc = "Modify Go struct tags",
	complete = function(...)
		return package.loaded["liu._gomodifytags"].complete(...)
	end,
})

local undo = 'execute "silent! delcommand -buffer Gomodifytags"'
vim.b.undo_ftplugin = vim.b.undo_ftplugin and (vim.b.undo_ftplugin .. " | " .. undo) or undo

if package.loaded["liu._gomodifytags"] then
	return
end

local function get_config()
	local function get_var(name, default)
		if vim.b[name] ~= nil then
			return vim.b[name]
		end
		if vim.g[name] ~= nil then
			return vim.g[name]
		end
		return default
	end
	return {
		default_tags = get_var("gomodifytags_tags", { "json", "xml" }),
		default_options = get_var("gomodifytags_options", { "omitempty" }),
		skip_unexported = get_var("gomodifytags_skip_unexported", true),
		transform = get_var("gomodifytags_transform", "snakecase"),
		sort = get_var("gomodifytags_sort", false),
	}
end

local tag_pair
local function get_tag_pair()
	if not tag_pair then
		local lpeg = vim.lpeg
		local P, S, C = lpeg.P, lpeg.S, lpeg.C
		local value = (P("\\") * P(1) + (1 - S('"\\'))) ^ 0
		tag_pair = S(" \t\r\n") ^ 0 * C((1 - S(' \t\r\n:"')) ^ 1) * P(':"') * C(value) * P('"') * lpeg.Cp()
	end
	return tag_pair
end

local function parse_struct_tags(tag_string)
	local pair = get_tag_pair()
	local order, tags = {}, {}
	local text, pos = tag_string or "", 1
	while true do
		local key, value, next_pos = pair:match(text, pos)
		if not key then
			return order, tags
		end
		if tags[key] == nil then
			order[#order + 1] = key
		end
		tags[key], pos = value, next_pos
	end
end

local function extract_tags_from_lines(start_line, end_line)
	local tags_set = {}
	for linenr = start_line, end_line do
		local gotagstr = vim.fn.getline(linenr):match("`([^`]*)`")
		if gotagstr then
			local order, tags = parse_struct_tags(gotagstr)
			for _, key in ipairs(order) do
				if tags[key] ~= "-" then
					tags_set[key] = true
				end
			end
		end
	end
	return vim.tbl_keys(tags_set)
end

local function split_csv(value)
	return vim.split(value or "", ",", { plain = true, trimempty = true })
end

local target_prefixes = { "-struct", "-offset", "-field", "-all" }
local transforms = { "snakecase", "camelcase", "lispcase", "pascalcase", "titlecase", "keep" }
local templates = { "{field}", "field_name={field}", "{field}={value}", "{name}:{type}" }
local default_flags = {
	"-add-tags=", "-remove-tags=", "-clear-tags",
	"-add-options=", "-remove-options=", "-clear-options",
	"-transform=", "-template=", "-skip-unexported", "-sort", "-all",
}

local function prefixed(prefix, items)
	return vim.tbl_map(function(item)
		return prefix .. item
	end, items)
end

---@param args vim.api.keyset.create_user_command.command_args
local function run(args)
	if vim.bo.ft ~= "go" then
		return vim.notify("Gomodifytags: requires Go filetype", vim.log.levels.WARN)
	end
	if vim.fn.executable("gomodifytags") == 0 then
		return vim.notify("Gomodifytags: gomodifytags executable not found", vim.log.levels.ERROR)
	end
	local bufnr = api.nvim_get_current_buf()
	local filename = api.nvim_buf_get_name(bufnr)
	if filename == "" then
		return vim.notify("Gomodifytags: buffer has no filename", vim.log.levels.WARN)
	end

	local changedtick = vim.b[bufnr].changedtick
	local cfg = get_config()
	local cmd = { "gomodifytags", "-file", filename, "-format", "json" }

	local has_target = vim.iter(args.fargs):any(function(arg)
		return vim.iter(target_prefixes):any(function(prefix)
			return vim.startswith(arg, prefix)
		end)
	end)
	if not has_target then
		vim.list_extend(cmd, { "-line", args.line1 .. "," .. args.line2 })
	end
	if cfg.skip_unexported then
		cmd[#cmd + 1] = "-skip-unexported"
	end
	if cfg.transform ~= "snakecase" then
		vim.list_extend(cmd, { "-transform", cfg.transform })
	end
	if cfg.sort then
		cmd[#cmd + 1] = "-sort"
	end

	local scan_start = has_target and 1 or args.line1
	local scan_end = has_target and api.nvim_buf_line_count(bufnr) or args.line2
	for _, arg in ipairs(args.fargs) do
		local opt_flag, option = arg:match("^(%-%a+%-options)=all=(.*)$")
		if opt_flag == "-add-options" or opt_flag == "-remove-options" then
			local tags_list = extract_tags_from_lines(scan_start, scan_end)
			if #tags_list > 0 then
				cmd[#cmd + 1] = opt_flag .. "=" .. table.concat(vim.tbl_map(function(t)
					return t .. "=" .. option
				end, tags_list), ",")
			else
				vim.notify("Gomodifytags: no existing tags found to expand " .. arg, vim.log.levels.WARN)
			end
		elseif arg == "-remove-tags=all" then
			local tags_list = extract_tags_from_lines(scan_start, scan_end)
			if #tags_list > 0 then
				cmd[#cmd + 1] = "-remove-tags=" .. table.concat(tags_list, ",")
			else
				vim.notify("Gomodifytags: no existing tags found to expand " .. arg, vim.log.levels.WARN)
			end
		else
			cmd[#cmd + 1] = arg
		end
	end

	if
		args.bang
		and vim.iter(args.fargs):any(function(arg)
			return vim.startswith(arg, "-add-tags")
		end)
	then
		cmd[#cmd + 1] = "-override"
	end

	local stdin_data
	if vim.bo[bufnr].modified then
		local lines = api.nvim_buf_get_lines(bufnr, 0, -1, false)
		local content = table.concat(lines, "\n")
		if #lines > 0 and lines[#lines] ~= "" then
			content = content .. "\n"
		end
		stdin_data = filename .. "\n" .. #content .. "\n" .. content
		cmd[#cmd + 1] = "-modified"
	end

	vim.system(cmd, { text = true, stdin = stdin_data }, function(out)
		if out.code ~= 0 then
			return vim.schedule(function()
				local msg = (out.stderr and out.stderr ~= "" and vim.trim(out.stderr)) or "unknown error"
				vim.notify("Gomodifytags: " .. msg, vim.log.levels.ERROR)
			end)
		end
		if out.stdout == "" then
			return
		end
		local ok, result = pcall(vim.json.decode, out.stdout)
		if not ok then
			return vim.schedule(function()
				vim.notify("Gomodifytags: JSON parse error", vim.log.levels.ERROR)
			end)
		end
		if result and result.lines then
			vim.schedule(function()
				if type(result.errors) == "table" and #result.errors > 0 then
					vim.notify("Gomodifytags: " .. table.concat(result.errors, "; "), vim.log.levels.WARN)
				end
				if not api.nvim_buf_is_valid(bufnr) then
					return
				end
				if not vim.bo[bufnr].modifiable then
					return vim.notify("Gomodifytags: buffer is not modifiable", vim.log.levels.WARN)
				end
				if vim.b[bufnr].changedtick ~= changedtick then
					return vim.notify("Gomodifytags: buffer changed during command, skip applying result", vim.log.levels.WARN)
				end
				local start, finish = result.start or 1, result["end"] or (result.start or 1)
				api.nvim_buf_set_lines(bufnr, start - 1, finish, false, result.lines)
			end)
		end
	end)
end

---@param arg_lead string
---@param cmd_line string
---@return string[]
local function complete(arg_lead, cmd_line)
	local cfg = get_config()
	local start_line, end_line = vim.fn.line("."), vim.fn.line(".")
	if cmd_line:match("^%s*'<,'>") then
		start_line, end_line = vim.fn.line("'<"), vim.fn.line("'>")
	end
	local function filter_prefix(list)
		return vim.tbl_filter(function(item)
			return vim.startswith(item, arg_lead)
		end, list)
	end

	if arg_lead:match("^%-add%-tags=") then
		local prefix_part = (arg_lead:match("^%-add%-tags=(.*)$") or ""):match("^(.*,)") or ""
		local existing = split_csv(prefix_part)
		local candidates = {}
		for _, tag in ipairs(cfg.default_tags) do
			if not vim.list_contains(existing, tag) then
				candidates[#candidates + 1] = "-add-tags=" .. prefix_part .. tag
			end
		end
		return filter_prefix(candidates)
	elseif arg_lead:match("^%-remove%-tags=") then
		local result = prefixed("-remove-tags=", extract_tags_from_lines(start_line, end_line))
		result[#result + 1] = "-remove-tags=all"
		return filter_prefix(result)
	elseif arg_lead:match("^%-add%-options=") then
		if arg_lead:match("^%-add%-options=all=") then
			return filter_prefix(prefixed("-add-options=all=", cfg.default_options))
		end
		local result = {}
		for _, tag in ipairs(extract_tags_from_lines(start_line, end_line)) do
			vim.list_extend(result, prefixed("-add-options=" .. tag .. "=", cfg.default_options))
		end
		result[#result + 1] = "-add-options=all="
		return filter_prefix(result)
	elseif arg_lead:match("^%-remove%-options=") then
		if arg_lead:match("^%-remove%-options=all=") then
			return filter_prefix(prefixed("-remove-options=all=", cfg.default_options))
		end
		local seen, opts = {}, {}
		for linenr = start_line, end_line do
			local gotagstr = vim.fn.getline(linenr):match("`([^`]*)`")
			if gotagstr then
				local order, tags = parse_struct_tags(gotagstr)
				for _, tag in ipairs(order) do
					local parts = split_csv(tags[tag])
					for idx = 2, #parts do
						local key = tag .. "=" .. parts[idx]
						if not seen[key] then
							seen[key] = true
							opts[#opts + 1] = "-remove-options=" .. key
						end
					end
				end
			end
		end
		opts[#opts + 1] = "-remove-options=all="
		return filter_prefix(opts)
	elseif arg_lead:match("^%-transform=") then
		return filter_prefix(prefixed("-transform=", transforms))
	elseif arg_lead:match("^%-template=") then
		return filter_prefix(prefixed("-template=", templates))
	end
	return filter_prefix(default_flags)
end
package.loaded["liu._gomodifytags"] = { run = run, complete = complete }
