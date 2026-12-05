-- https://github.com/fatih/gomodifytags
-- :Gomodifytags[!] [ARGS] - Modify struct tags for Go struct fields (bang overrides existing tags).

local api = vim.api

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
			return order, tags, text:sub(pos):match("^%s*$") ~= nil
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

local function capitalize(word)
	return word:sub(1, 1):upper() .. word:sub(2)
end

local function transform_embedded_name(field_expr, transform)
	local name = vim.trim(field_expr):gsub("^%*", ""):gsub("%b[]", ""):match("([%w_]+)$")
	if not name or transform == "keep" then
		return name
	end

	local words, current = {}, ""
	for i = 1, #name do
		local ch = name:sub(i, i)
		local next_ch = i < #name and name:sub(i + 1, i + 1) or nil
		if ch:match("[%l%d]") then
			current = current .. ch
		elseif ch:match("%u") then
			if current ~= "" and (current:match("[%l%d]$") or (next_ch and next_ch:match("%l"))) then
				words[#words + 1] = current:lower()
				current = ch
			else
				current = current .. ch
			end
		elseif current ~= "" then
			words[#words + 1] = current:lower()
			current = ""
		end
	end
	if current ~= "" then
		words[#words + 1] = current:lower()
	end

	if transform == "lispcase" then
		return table.concat(words, "-")
	elseif transform == "camelcase" then
		local out = { words[1] or "" }
		for i = 2, #words do
			out[#out + 1] = capitalize(words[i])
		end
		return table.concat(out)
	elseif transform == "pascalcase" or transform == "titlecase" then
		return table.concat(vim.tbl_map(capitalize, words), transform == "titlecase" and " " or "")
	end
	return table.concat(words, "_")
end

local tag_flags = {
	["-transform"] = "transform",
	["-template"] = "template",
	["-add-tags"] = "add_tags",
	["-remove-tags"] = "remove_tags",
	["-add-options"] = "add_options",
	["-remove-options"] = "remove_options",
}
local bool_flags = {
	["-sort"] = "sort",
	["-skip-unexported"] = "skip_unexported",
	["-override"] = "override",
	["-clear-tags"] = "clear_tags",
	["-clear-options"] = "clear_options",
}

local function parse_tag_options(value)
	local options = {}
	for _, item in ipairs(split_csv(value)) do
		local key, name = item:match("^([^=]+)=(.+)$")
		if key then
			options[key] = options[key] or {}
			options[key][#options[key] + 1] = name
		end
	end
	return options
end

local function parse_embedded_actions(argv, cfg, bang)
	local actions = {
		transform = cfg.transform,
		sort = cfg.sort,
		skip_unexported = cfg.skip_unexported,
		override = bang,
	}
	local i = 1
	while i <= #argv do
		local arg = argv[i]
		local flag, value = arg:match("^([^=]+)=(.*)$")
		flag = flag or arg
		if tag_flags[flag] then
			if value == nil then
				i = i + 1
				value = argv[i]
			end
			actions[tag_flags[flag]] = value
		elseif bool_flags[flag] then
			actions[bool_flags[flag]] = value ~= "false"
		end
		i = i + 1
	end

	-- Upstream gomodifytags already handles embedded fields natively when -skip-unexported=false.
	if not actions.skip_unexported then
		return nil
	end
	actions.add_tags = split_csv(actions.add_tags)
	actions.remove_tags = split_csv(actions.remove_tags)
	actions.add_options = parse_tag_options(actions.add_options)
	actions.remove_options = parse_tag_options(actions.remove_options)
	if
		#actions.add_tags > 0
		or #actions.remove_tags > 0
		or actions.clear_tags
		or next(actions.add_options)
		or next(actions.remove_options)
		or actions.clear_options
	then
		return actions
	end
end

local function is_exported_embedded(field_expr)
	local name = vim.trim(field_expr):gsub("^%*", ""):gsub("%b[]", "")
	return (name:match("([^.]+)$") or name):match("^%u") ~= nil
end

local function apply_embedded_add_tags(line, actions)
	local indent, body = line:match("^(%s*)(.*)$")
	if not body or body == "" or body:match("^//") or body:match("^/%*") then
		return line
	end

	local prefix, tag_string, suffix = body:match("^(.-)%s*`([^`]*)`(.*)$")
	if not prefix then
		prefix, suffix = body:match("^(.-)(%s*//.*)$")
		prefix, suffix, tag_string = prefix or body, suffix or "", nil
	else
		suffix = suffix or ""
	end

	local field_expr = vim.trim(prefix)
	if field_expr == "" or field_expr == "}" or field_expr:gsub("%b[]", ""):find("%s") then
		return line
	end
	if actions.skip_unexported and not is_exported_embedded(field_expr) then
		return line
	end

	local transformed = transform_embedded_name(field_expr, actions.transform)
	if not transformed then
		return line
	end
	if actions.template and actions.template ~= "" then
		local placeholder = actions.template:find("{field}", 1, true) and "{field}" or "%$field"
		transformed = actions.template:gsub(placeholder, function()
			return transformed
		end)
	end

	local order, tags, valid = parse_struct_tags(tag_string)
	if not valid then
		return line
	end
	if actions.clear_tags then
		order, tags = {}, {}
	elseif #actions.remove_tags > 0 then
		local remove_set = {}
		for _, k in ipairs(actions.remove_tags) do
			remove_set[k] = true
			tags[k] = nil
		end
		order = vim.tbl_filter(function(k)
			return not remove_set[k]
		end, order)
	end
	local existing_options = {}
	for _, key in ipairs(order) do
		local parts = vim.split(tags[key], ",", { plain = true })
		tags[key] = table.remove(parts, 1)
		local remove = actions.remove_options[key] or {}
		existing_options[key] = not actions.clear_options and vim.tbl_filter(function(opt)
			return not vim.list_contains(remove, opt)
		end, parts) or {}
	end
	for _, tag in ipairs(actions.add_tags) do
		local key, name = tag:match("^([^:]+):(.*)$")
		key, name = key or tag, name or transformed
		if tags[key] == nil then
			order[#order + 1] = key
			existing_options[key] = {}
			tags[key] = vim.json.encode(name):sub(2, -2):gsub("`", "\\x60")
		elseif actions.override then
			tags[key] = vim.json.encode(name):sub(2, -2):gsub("`", "\\x60")
		end
	end

	if actions.sort then
		table.sort(order)
	end
	local parts = {}
	for _, key in ipairs(order) do
		local options = existing_options[key]
		for _, opt in ipairs(actions.add_options[key] or {}) do
			if not vim.list_contains(options, opt) then
				options[#options + 1] = opt
			end
		end
		local opt_str = #options > 0 and "," .. table.concat(options, ",") or ""
		parts[#parts + 1] = ('%s:"%s%s"'):format(key, tags[key], opt_str)
	end
	if #parts == 0 then
		return indent .. field_expr .. suffix
	end
	return indent .. field_expr .. " `" .. table.concat(parts, " ") .. "`" .. suffix
end

local embedded_query
local function apply_embedded_field_fallback(bufnr, start, finish, lines, argv, cfg, bang)
	local actions = parse_embedded_actions(argv, cfg, bang)
	if not actions then
		return lines
	end

	-- Parse the complete file so the fallback never mistakes code/comments/strings for fields.
	local source = api.nvim_buf_get_lines(bufnr, 0, start - 1, false)
	vim.list_extend(source, lines)
	vim.list_extend(source, api.nvim_buf_get_lines(bufnr, finish, -1, false))
	local text = table.concat(source, "\n")
	local ok, parser = pcall(vim.treesitter.get_string_parser, text, "go")
	if not ok then
		return lines
	end
	local tree = parser:parse()[1]
	if not embedded_query then
		local qok, query = pcall(vim.treesitter.query.parse, "go", "(field_declaration !name type: (_)) @embedded")
		if not qok then
			return lines
		end
		embedded_query = query
	end
	for _, field in embedded_query:iter_captures(tree:root(), text, start - 1, start - 1 + #lines) do
		local row, _, end_row = field:range()
		local index = row - start + 2
		if row == end_row and lines[index] then
			lines[index] = apply_embedded_add_tags(lines[index], actions)
		end
	end
	return lines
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

api.nvim_create_user_command("Gomodifytags", function(args)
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

	if args.bang and args.args:match("%-add%-tags") then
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
				if vim.b[bufnr].changedtick ~= changedtick then
					return vim.notify("Gomodifytags: buffer changed during command, skip applying result", vim.log.levels.WARN)
				end
				local start, finish = result.start or 1, result["end"] or (result.start or 1)
				local lines = apply_embedded_field_fallback(bufnr, start, finish, result.lines, cmd, cfg, args.bang)
				api.nvim_buf_set_lines(bufnr, start - 1, finish, false, lines)
			end)
		end
	end)
end, {
	range = true,
	bang = true,
	nargs = "*",
	complete = function(argLead, cmdLine)
		local cfg = get_config()
		local start_line, end_line = vim.fn.line("."), vim.fn.line(".")
		if cmdLine:match("^%s*'<,'>") then
			start_line, end_line = vim.fn.line("'<"), vim.fn.line("'>")
		end
		local function filter_prefix(list)
			return vim.tbl_filter(function(item)
				return vim.startswith(item, argLead)
			end, list)
		end

		if argLead:match("^%-add%-tags=") then
			local prefix_part = (argLead:match("^%-add%-tags=(.*)$") or ""):match("^(.*,)") or ""
			local existing = split_csv(prefix_part)
			local candidates = {}
			for _, tag in ipairs(cfg.default_tags) do
				if not vim.list_contains(existing, tag) then
					candidates[#candidates + 1] = "-add-tags=" .. prefix_part .. tag
				end
			end
			return filter_prefix(candidates)
		elseif argLead:match("^%-remove%-tags=") then
			local result = prefixed("-remove-tags=", extract_tags_from_lines(start_line, end_line))
			result[#result + 1] = "-remove-tags=all"
			return filter_prefix(result)
		elseif argLead:match("^%-add%-options=") then
			if argLead:match("^%-add%-options=all=") then
				return filter_prefix(prefixed("-add-options=all=", cfg.default_options))
			end
			local result = {}
			for _, tag in ipairs(extract_tags_from_lines(start_line, end_line)) do
				vim.list_extend(result, prefixed("-add-options=" .. tag .. "=", cfg.default_options))
			end
			result[#result + 1] = "-add-options=all="
			return filter_prefix(result)
		elseif argLead:match("^%-remove%-options=") then
			if argLead:match("^%-remove%-options=all=") then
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
		elseif argLead:match("^%-transform=") then
			return filter_prefix(prefixed("-transform=", transforms))
		elseif argLead:match("^%-template=") then
			return filter_prefix(prefixed("-template=", templates))
		end
		return filter_prefix(default_flags)
	end,
})
