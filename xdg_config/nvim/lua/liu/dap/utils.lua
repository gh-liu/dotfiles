local api, dap, lpeg = vim.api, require("dap"), vim.lpeg
local P, S, C = lpeg.P, lpeg.S, lpeg.C
local concat = function(a, b)
	return a .. b
end

local ws = S(" \t\r\n")
local single_q = P("'") * C((1 - P("'")) ^ 0) * P("'")
local double_q = P('"') * lpeg.Cf(C(P("")) * (P("\\") * C(S('"\\')) + C(1 - P('"'))) ^ 0, concat) * P('"')
local unquoted = P("\\") * C(P(1)) + C(1 - ws - S("'\"\\"))
local arg = lpeg.Cf((single_q + double_q + unquoted) ^ 1, concat)
local arguments = ws ^ 0 * lpeg.Ct((arg * (ws ^ 1 * arg) ^ 0) ^ -1) * ws ^ 0 * -P(1)

local M = {}

M.args_fn = function()
	return coroutine.create(function(co)
		vim.ui.input({ prompt = "Enter arguments: " }, function(args)
			local argv = args ~= nil and arguments:match(args) or nil
			if not argv then
				if args ~= nil then
					vim.notify("Invalid debug arguments: check quotes and escapes", vim.log.levels.ERROR)
				end
				return coroutine.resume(co, dap.ABORT)
			end
			vim.cmd.stopinsert()
			coroutine.resume(co, argv)
		end)
	end)
end

M.closest_node = function(lang, query_name, captures)
	local parser = vim.treesitter.get_parser(0, lang)
	local trees = parser and parser:parse()
	local tree = trees and trees[1]
	local query = tree and vim.treesitter.query.get(lang, query_name)
	if not query then
		return nil, nil
	end
	local closest, cap_name
	for _, match in query:iter_matches(tree:root(), 0, 0, api.nvim_win_get_cursor(0)[1]) do
		for id, nodes in pairs(match) do
			local name = query.captures[id]
			if vim.list_contains(captures, name) and #nodes > 0 then
				closest, cap_name = nodes[#nodes], name
			end
		end
	end
	return closest, cap_name
end

return M
