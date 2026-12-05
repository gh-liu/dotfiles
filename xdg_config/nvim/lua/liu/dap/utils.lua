local api = vim.api

local dap = require("dap")

local M = {}

local get_root = function()
	local root = vim.fs.root(0, ".git")
	if not root then
		root = vim.fn.getcwd(0)
	end
	return vim.fs.normalize(root)
end

local args_cache = {} ---@type table<string,table<string,boolean>>
setmetatable(args_cache, {
	__index = function(t, k)
		rawset(t, k, {})
		return t[k]
	end,
})

-- :h command-completion-custom
_G.DAP_ARGS_CACHE = function(ArgLead)
	local keys = vim.tbl_keys(args_cache[get_root()])
	if not ArgLead or ArgLead == "" then
		return keys
	end
	return vim.tbl_filter(function(item)
		return vim.startswith(item, ArgLead)
	end, keys)
end

local lpeg = vim.lpeg
local P, S, C = lpeg.P, lpeg.S, lpeg.C
local whitespace = S(" \t\r\n")
local single_quoted = P("'") * C((1 - P("'")) ^ 0) * P("'")
local double_quoted_char = P("\\") * C(S('"\\')) + C(1 - P('"'))
local double_quoted = P('"')
	* lpeg.Cf(C(P("")) * double_quoted_char ^ 0, function(value, char)
		return value .. char
	end)
	* P('"')
local unquoted = P("\\") * C(P(1)) + C(1 - whitespace - S("'\"\\"))
local argument = lpeg.Cf((single_quoted + double_quoted + unquoted) ^ 1, function(value, part)
	return value .. part
end)
local arguments = whitespace ^ 0 * lpeg.Ct((argument * (whitespace ^ 1 * argument) ^ 0) ^ -1) * whitespace ^ 0 * -P(1)

M.args_fn = function()
	return coroutine.create(function(dap_run_co)
		vim.ui.input({
			prompt = "Enter arguments: ",
			completion = "customlist,v:lua.DAP_ARGS_CACHE",
		}, function(args)
			if args == nil then
				coroutine.resume(dap_run_co, dap.ABORT)
				return
			end

			local argv = arguments:match(args)
			if not argv then
				vim.notify("Invalid debug arguments: check quotes and escapes", vim.log.levels.ERROR)
				coroutine.resume(dap_run_co, dap.ABORT)
				return
			end
			if #argv > 0 then
				args_cache[get_root()][args] = true
			end
			vim.cmd.stopinsert()
			coroutine.resume(dap_run_co, argv)
		end)
	end)
end

M.closest_node = function(lang, query_name, captures)
	local parser = vim.treesitter.get_parser(0, lang)
	if not parser then
		return nil, nil
	end
	local trees = parser:parse()
	local tree = trees and trees[1]
	if not tree then
		return nil, nil
	end
	local query = vim.treesitter.query.get(lang, query_name)
	if not query then
		return nil, nil
	end
	local closest_node, capture_name
	for _, match, _ in query:iter_matches(tree:root(), 0, 0, api.nvim_win_get_cursor(0)[1]) do
		for id, nodes in pairs(match) do
			for _, node in ipairs(nodes) do
				local name = query.captures[id]
				for _, cap in ipairs(captures) do
					if name == cap then
						closest_node = node
						capture_name = name
					end
				end
			end
		end
	end
	return closest_node, capture_name
end

M.filtered_pick_process = function()
	local opts = {}
	-- local input = vim.fn.input({
	-- 	prompt = "Search by process name (lua pattern), or hit enter to select from the process list: ",
	-- })
	-- opts["filter"] = input or ""
	return require("dap.utils").pick_process(opts)
end

---@alias liu.dap.console 'internalConsole'|'integratedTerminal'|'externalTerminal'|nil

return M
