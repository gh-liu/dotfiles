-- JSON buffer/range transformations via jq: :[range]FromJsonText, :[range]ToJsonText, and :[range]FormatJsonText[!] [filter].
if vim.g.loaded_jq ~= nil then
	return
end
vim.g.loaded_jq = true

---@param args string[]
---@param opts vim.api.keyset.create_user_command.command_args
local function run_jq(args, opts)
	if vim.fn.executable("jq") == 0 then
		vim.notify("jq executable not found", vim.log.levels.ERROR)
		return
	end
	local buf = vim.api.nvim_get_current_buf()
	if not vim.bo[buf].modifiable then
		vim.notify("jq: buffer is not modifiable", vim.log.levels.ERROR)
		return
	end
	local total = vim.api.nvim_buf_line_count(buf)
	local start_row = opts.line1 - 1
	local end_row = opts.line2
	local full_buf = start_row == 0 and end_row == total
	local input = table.concat(vim.api.nvim_buf_get_lines(buf, start_row, end_row, false), "\n")
	local res = vim.system(vim.list_extend({ "jq" }, args), { stdin = input }):wait()
	if res.code ~= 0 then
		local err = vim.trim((res.stderr and res.stderr ~= "" and res.stderr) or res.stdout or "jq failed")
		vim.notify("jq: " .. err, vim.log.levels.ERROR)
		return
	end
	local out = (res.stdout or ""):gsub("\n$", "")
	local lines = out == "" and {} or vim.split(out, "\n", { plain = true })
	vim.api.nvim_buf_set_lines(buf, start_row, end_row, false, lines)
	if full_buf then
		vim.bo[buf].filetype = "json"
	end
end

vim.api.nvim_create_user_command("FromJsonText", function(opts)
	run_jq({ "-c", "fromjson" }, opts)
end, { nargs = 0, range = "%", desc = "Decode JSON string in buffer or range via jq" })

vim.api.nvim_create_user_command("ToJsonText", function(opts)
	run_jq({ "-c", "tojson" }, opts)
end, { nargs = 0, range = "%", desc = "Encode buffer or range JSON as JSON string via jq" })

vim.api.nvim_create_user_command("FormatJsonText", function(opts)
	local args = {}
	if opts.bang then
		args[#args + 1] = "-c"
	end
	args[#args + 1] = "--"
	args[#args + 1] = opts.args ~= "" and opts.args or "."
	run_jq(args, opts)
end, { bang = true, nargs = "*", range = "%", desc = "Format or filter JSON in buffer or range via jq" })
