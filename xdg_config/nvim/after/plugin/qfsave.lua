if vim.g.loaded_qfsave then
	return
end
vim.g.loaded_qfsave = true

local api = vim.api
local uv = vim.uv

local MAX_CFILE_LINE_BYTES = 4095

local function is_uri(path)
	return type(path) == "string" and path:match("^%w[%w+.-]*://") ~= nil
end

local function normalize_path(path)
	if is_uri(path) then
		return path
	end
	return vim.fs.normalize(vim.fs.abspath(path), { expand_env = false })
end

local function serialize_items(items)
	local lines = {}
	local expected = {}
	local skipped = 0

	for idx, item in ipairs(items) do
		local bufnr = item.bufnr
		local name = (type(bufnr) == "number" and bufnr > 0 and api.nvim_buf_is_valid(bufnr))
				and api.nvim_buf_get_name(bufnr)
			or ""
		if name == "" then
			skipped = skipped + 1
		else
			local path = is_uri(name) and name or vim.fs.abspath(name)
			local lnum = math.max(0, tonumber(item.lnum) or 0)
			local col = math.max(0, tonumber(item.col) or 0)
			local text = tostring(item.text or ""):gsub("[\r\n]+", " ")
			if text == "" then
				-- Default %m matches .\+; an empty message falls back to %f:%l:%m and drops col.
				text = " "
			end
			local line = ("%s:%d:%d:%s"):format(path, lnum, col, text)
			if #line > MAX_CFILE_LINE_BYTES then
				return nil,
					nil,
					skipped,
					("Entry %d exceeds :cfile %d-byte line limit"):format(idx, MAX_CFILE_LINE_BYTES)
			end
			lines[#lines + 1] = line
			expected[#expected + 1] = {
				src_idx = idx,
				path = normalize_path(path),
				lnum = lnum,
				col = col,
			}
		end
	end

	return lines, expected, skipped, nil
end

local function validate_roundtrip(lines, expected)
	local default_efm = api.nvim_get_option_info2("errorformat", {}).default
	local parsed = vim.fn.getqflist({ lines = lines, efm = default_efm }).items or {}
	if #parsed ~= #expected then
		return ("Round-trip check failed: expected %d entries, default errorformat parsed %d"):format(
			#expected,
			#parsed
		)
	end
	for i, exp in ipairs(expected) do
		local got = parsed[i]
		local got_name = (got and got.bufnr and got.bufnr > 0 and api.nvim_buf_is_valid(got.bufnr))
				and api.nvim_buf_get_name(got.bufnr)
			or ""
		local got_path = got_name ~= "" and normalize_path(got_name) or ""
		if
			not got
			or got.valid ~= 1
			or got_path ~= exp.path
			or got.lnum ~= exp.lnum
			or got.col ~= exp.col
		then
			return (
				"Round-trip check failed at entry %d: default errorformat parsed '%s:%d:%d' instead of '%s:%d:%d'"
			):format(
				exp.src_idx,
				got_name,
				got and got.lnum or -1,
				got and got.col or -1,
				exp.path,
				exp.lnum,
				exp.col
			)
		end
	end
	return nil
end

local function write_lines(dest, lines, bang)
	local flags = bang and "w" or "wx"
	local fd, open_err, open_code = uv.fs_open(dest, flags, 420)
	if not fd then
		if open_code == "EEXIST" then
			return "File exists (add ! to override): " .. dest
		end
		return "Cannot open " .. dest .. ": " .. tostring(open_err)
	end
	local content = table.concat(lines, "\n") .. "\n"
	local ok_write, write_err = uv.fs_write(fd, content, 0)
	local ok_close, close_err = uv.fs_close(fd)
	if not ok_write then
		return "Cannot write " .. dest .. ": " .. tostring(write_err)
	end
	if not ok_close then
		return "Cannot close " .. dest .. ": " .. tostring(close_err)
	end
	return nil
end

local function save_list(kind, items, opts)
	if #items == 0 then
		vim.notify(kind .. " list is empty", vim.log.levels.ERROR)
		return
	end
	local dest = vim.fn.expand(opts.args)
	if dest == "" then
		vim.notify("Target file path is empty", vim.log.levels.ERROR)
		return
	end

	local lines, expected, skipped, ser_err = serialize_items(items)
	if ser_err then
		vim.notify(ser_err, vim.log.levels.ERROR)
		return
	end
	if #lines == 0 then
		vim.notify(kind .. " list has no saveable file entries", vim.log.levels.ERROR)
		return
	end

	local val_err = validate_roundtrip(lines, expected)
	if val_err then
		vim.notify(val_err, vim.log.levels.ERROR)
		return
	end

	local write_err = write_lines(dest, lines, opts.bang)
	if write_err then
		vim.notify(write_err, vim.log.levels.ERROR)
		return
	end

	local suffix = skipped > 0 and (" (skipped %d non-file entries)"):format(skipped) or ""
	vim.notify(("Saved %d %s entries to %s%s"):format(#lines, kind:lower(), dest, suffix), vim.log.levels.INFO)
end

api.nvim_create_user_command("Csave", function(opts)
	save_list("Quickfix", vim.fn.getqflist(), opts)
end, {
	nargs = 1,
	complete = "file",
	bang = true,
	desc = "Save quickfix list for :cfile",
})

api.nvim_create_user_command("Lsave", function(opts)
	save_list("Location", vim.fn.getloclist(0), opts)
end, {
	nargs = 1,
	complete = "file",
	bang = true,
	desc = "Save location list for :lfile",
})
