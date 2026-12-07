-- JSON buffer transformations via jq: :FromJsonText, :ToJsonText, and :FormatJsonText[!] [filter].
---@param args string[]
local function run_jq(args)
	if vim.fn.executable("jq") == 0 then
		vim.notify("jq executable not found", vim.log.levels.ERROR)
		return
	end
	local buf = vim.api.nvim_get_current_buf()
	if not vim.bo[buf].modifiable then
		vim.notify("jq: buffer is not modifiable", vim.log.levels.ERROR)
		return
	end
	local input = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
	local res = vim.system(vim.list_extend({ "jq" }, args), { stdin = input }):wait()
	if res.code ~= 0 then
		local err = vim.trim((res.stderr and res.stderr ~= "" and res.stderr) or res.stdout or "jq failed")
		vim.notify("jq: " .. err, vim.log.levels.ERROR)
		return
	end
	local out = (res.stdout or ""):gsub("\n$", "")
	local lines = out == "" and {} or vim.split(out, "\n", { plain = true })
	vim.bo[buf].filetype = "json"
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
end

vim.api.nvim_create_user_command("FromJsonText", function()
	run_jq({ "-c", "fromjson" })
end, { nargs = 0 })

vim.api.nvim_create_user_command("ToJsonText", function()
	run_jq({ "-c", "tojson" })
end, { nargs = 0 })

vim.api.nvim_create_user_command("FormatJsonText", function(opts)
	local args = {}
	if opts.bang then
		args[#args + 1] = "-c"
	end
	args[#args + 1] = "--"
	args[#args + 1] = opts.args ~= "" and opts.args or "."
	run_jq(args)
end, { bang = true, nargs = "*" })
