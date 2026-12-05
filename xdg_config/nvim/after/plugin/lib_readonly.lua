---@param cmd string[]
---@param parse fun(stdout: string): string?
---@return fun(): string?
local function cached_stdlib(cmd, parse)
	local done = false
	local result = nil
	return function()
		if not done then
			done = true
			if vim.fn.executable(cmd[1]) == 1 then
				local ok, obj = pcall(function()
					return vim.system(cmd, { text = true }):wait()
				end)
				if ok and obj and obj.code == 0 and obj.stdout then
					result = parse(obj.stdout)
				end
			end
		end
		return result
	end
end

local ft_specs = {
	rust = {
		once = true,
		pattern_fn = cached_stdlib({ "rustc", "--print", "sysroot" }, function(s)
			local root = vim.trim(s)
			return root ~= "" and (root .. "/lib/rustlib/src/rust/*.rs") or nil
		end),
	},
	zig = {
		once = true,
		pattern_fn = cached_stdlib({ "zig", "env" }, function(s)
			local dir = s:match([[%.std_dir = "([^"]+)"]])
			return dir and (dir .. "/*.zig") or nil
		end),
	},
	go = {
		once = true,
		pattern_fn = cached_stdlib({ "go", "env", "GOROOT" }, function(s)
			local root = vim.trim(s)
			return root ~= "" and (root .. "/src/*.go") or nil
		end),
	},
	python = {
		once = false,
		pattern_fn = function(buf)
			local root = vim.fs.root(buf, { ".venv" })
			return root and (root .. "/.venv/lib/*") or nil
		end,
	},
}

local g = vim.api.nvim_create_augroup("liu/lib_readonly", { clear = true })
local registered_patterns = {}

for lang, spec in pairs(ft_specs) do
	vim.api.nvim_create_autocmd("FileType", {
		group = g,
		pattern = lang,
		once = spec.once,
		callback = function(ev)
			local pattern = spec.pattern_fn(ev.buf)
			if not pattern then
				return
			end
			if not registered_patterns[pattern] then
				registered_patterns[pattern] = true
				vim.api.nvim_create_autocmd("BufRead", {
					group = g,
					pattern = pattern,
					command = "setlocal readonly | setlocal nomodifiable",
				})
			end
			local bufname = vim.api.nvim_buf_get_name(ev.buf)
			if bufname ~= "" and vim.fn.matchstr(bufname, vim.fn.glob2regpat(pattern)) ~= "" then
				vim.bo[ev.buf].readonly = true
				vim.bo[ev.buf].modifiable = false
			end
		end,
	})
end
