-- Auto-marks external stdlib (Rust/Zig/Go) and Python .venv library files as readonly and nomodifiable.
if vim.g.loaded_lib_readonly ~= nil then
	return
end
vim.g.loaded_lib_readonly = true

local api = vim.api
local g = api.nvim_create_augroup("liu/lib_readonly", { clear = true })

---@type { prefix: string, ext?: string }[]
local readonly_rules = {}
local registered_keys = {}
local bufread_registered = false

-- Section: Apply read-only path rules

local function matches_rule(bufname, rule)
	return vim.startswith(bufname, rule.prefix) and (not rule.ext or vim.endswith(bufname, rule.ext))
end

local function apply_if_readonly(buf, rules)
	if not api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
		return
	end
	local bufname = api.nvim_buf_get_name(buf)
	if bufname == "" then
		return
	end
	bufname = vim.uv.fs_realpath(bufname) or bufname
	for _, rule in ipairs(rules or readonly_rules) do
		if matches_rule(bufname, rule) then
			vim.bo[buf].readonly = true
			vim.bo[buf].modifiable = false
			return
		end
	end
end

local function register_rule(prefix, ext, trigger_buf)
	if not prefix or prefix == "" then
		return
	end
	prefix = vim.uv.fs_realpath(prefix) or prefix
	if not vim.endswith(prefix, "/") then
		prefix = prefix .. "/"
	end
	local key = prefix .. "\0" .. (ext or "")
	if not registered_keys[key] then
		registered_keys[key] = true
		local rule = { prefix = prefix, ext = ext }
		readonly_rules[#readonly_rules + 1] = rule
		if not bufread_registered then
			bufread_registered = true
			api.nvim_create_autocmd("BufRead", {
				group = g,
				callback = function(ev)
					apply_if_readonly(ev.buf)
				end,
			})
		end
		-- Files may already be loaded by the time a new rule is discovered.
		local new_rules = { rule }
		for _, buf in ipairs(api.nvim_list_bufs()) do
			if buf ~= trigger_buf and api.nvim_buf_is_loaded(buf) then
				apply_if_readonly(buf, new_rules)
			end
		end
	end
	apply_if_readonly(trigger_buf)
end

-- Section: Discover compiler standard libraries

local async_specs = {
	rust = {
		cmd = { "rustc", "--print", "sysroot" },
		ext = ".rs",
		parse = function(s)
			local root = vim.trim(s)
			return root ~= "" and (root .. "/lib/rustlib/src/rust") or nil
		end,
	},
	zig = {
		cmd = { "zig", "env" },
		ext = ".zig",
		parse = function(s)
			return s:match([[%.std_dir = "([^"]+)"]])
		end,
	},
	go = {
		cmd = { "go", "env", "GOROOT" },
		ext = ".go",
		parse = function(s)
			local root = vim.trim(s)
			return root ~= "" and (root .. "/src") or nil
		end,
	},
}

for lang, spec in pairs(async_specs) do
	api.nvim_create_autocmd("FileType", {
		group = g,
		pattern = lang,
		once = true,
		callback = function(ev)
			if vim.fn.executable(spec.cmd[1]) == 0 then
				return
			end
			local buf = ev.buf
			pcall(vim.system, spec.cmd, { text = true }, vim.schedule_wrap(function(obj)
				if obj and obj.code == 0 and obj.stdout then
					register_rule(spec.parse(obj.stdout), spec.ext, buf)
				end
			end))
		end,
	})
end

-- Section: Recognize Python virtual environments

api.nvim_create_autocmd("FileType", {
	group = g,
	pattern = "python",
	callback = function(ev)
		local root = vim.fs.root(ev.buf, { ".venv" })
		if root then
			register_rule(root .. "/.venv/lib", nil, ev.buf)
		end
	end,
})
