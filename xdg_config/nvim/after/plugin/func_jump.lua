-- Cross-language Treesitter function jumps on [m / ]m / [M / ]M.
-- Normal mode lands on the function name when available (falling back to start);
-- Visual and Operator-pending modes preserve the full function boundary.
if vim.g.loaded_func_jump ~= nil then
	return
end
vim.g.loaded_func_jump = true

local api = vim.api

---@param node TSNode
---@return TSNode?
local function resolve_func_name(node)
	local target = node
	local ntype = target:type()
	if ntype == "decorated_definition" then
		target = target:field("definition")[1] or target
	elseif ntype == "export_statement" then
		target = target:field("declaration")[1] or target
	end

	local name = target:field("name")[1]
	if name then
		local name_type = name:type()
		if name_type == "dot_index_expression" then
			name = name:field("field")[1] or name
		elseif name_type == "method_index_expression" then
			name = name:field("method")[1] or name
		end
		return name
	end

	local parent = target:parent()
	if parent and parent:type() == "variable_declarator" and parent:field("value")[1] == target then
		return parent:field("name")[1]
	end
	return nil
end

---@param buf integer
---@param node TSNode
---@return integer, integer
local function node_end_pos(buf, node)
	local sr, _, er, ec = node:range()
	if ec == 0 and er > sr then
		local line = api.nvim_buf_get_lines(buf, er - 1, er, false)[1] or ""
		return er, math.max(0, #line - 1)
	end
	return er + 1, math.max(0, ec - 1)
end

---@param a integer[]
---@param b integer[]
---@return integer
local function cmp_pos(a, b)
	if a[1] ~= b[1] then
		return a[1] - b[1]
	end
	return a[2] - b[2]
end

---@param buf integer
---@param use_end boolean
---@param land_on_name boolean
---@return { start: integer[], target: integer[] }[]?
local function collect_targets(buf, use_end, land_on_name)
	local ok_parser, parser = pcall(vim.treesitter.get_parser, buf)
	if not ok_parser or not parser then
		return nil
	end
	local lang = parser:lang()
	local ok_query, query = pcall(vim.treesitter.query.get, lang, "textobjects")
	if not ok_query or not query then
		return nil
	end

	local trees = parser:parse()
	local tree = trees and trees[1]
	if not tree then
		return nil
	end

	local captured_nodes = {}
	local nodes = {}
	for id, node in query:iter_captures(tree:root(), buf, 0, -1) do
		if query.captures[id] == "function.outer" then
			local key = node:id()
			if not captured_nodes[key] then
				captured_nodes[key] = node
				nodes[#nodes + 1] = node
			end
		end
	end

	local items = {}
	local seen = {}
	for _, node in ipairs(nodes) do
		local parent = node:parent()
		local skip = false
		if parent and captured_nodes[parent:id()] then
			local ptype = parent:type()
			if
				(ptype == "decorated_definition" and parent:field("definition")[1] == node)
				or (ptype == "export_statement" and parent:field("declaration")[1] == node)
			then
				skip = true
			end
		end
		if not skip then
			local start_pos, target_pos
			if use_end then
				local er, ec = node_end_pos(buf, node)
				start_pos = { er, ec }
				target_pos = { er, ec }
			else
				local sr, sc = node:start()
				start_pos = { sr + 1, sc }
				if land_on_name then
					local name = resolve_func_name(node)
					if name then
						local nr, nc = name:start()
						target_pos = { nr + 1, nc }
					else
						target_pos = start_pos
					end
				else
					target_pos = start_pos
				end
			end
			local key = target_pos[1] .. ":" .. target_pos[2]
			if not seen[key] then
				seen[key] = true
				items[#items + 1] = { start = start_pos, target = target_pos }
			end
		end
	end

	table.sort(items, function(a, b)
		return cmp_pos(a.target, b.target) < 0
	end)
	return items
end

---@param lhs string
---@param forward boolean
---@param use_end boolean
local function jump(lhs, forward, use_end)
	local count = vim.v.count1
	local mode = api.nvim_get_mode().mode
	local is_normal = mode == "n"
	local items = collect_targets(0, use_end, is_normal)
	if not items then
		local prefix = vim.v.count == 0 and "" or tostring(vim.v.count)
		vim.cmd.normal({ args = { prefix .. lhs }, bang = true })
		return
	end

	local cursor = api.nvim_win_get_cursor(0)
	local candidates = {}
	if forward then
		for _, item in ipairs(items) do
			if cmp_pos(item.start, cursor) > 0 then
				candidates[#candidates + 1] = item.target
			end
		end
	else
		for i = #items, 1, -1 do
			if cmp_pos(items[i].target, cursor) < 0 then
				candidates[#candidates + 1] = items[i].target
			end
		end
	end

	local dest = candidates[count] or candidates[#candidates]
	if not dest then
		return
	end

	if is_normal then
		vim.cmd("normal! m'")
	end
	api.nvim_win_set_cursor(0, dest)
	if is_normal then
		vim.cmd("normal! zv")
	elseif vim.fn.foldclosed(dest[1]) ~= -1 then
		vim.cmd("normal! zo")
	end
end

local specs = {
	{ "[m", false, false, "Previous function start" },
	{ "]m", true, false, "Next function start" },
	{ "[M", false, true, "Previous function end" },
	{ "]M", true, true, "Next function end" },
}

for _, spec in ipairs(specs) do
	local lhs, forward, use_end, desc = spec[1], spec[2], spec[3], spec[4]
	vim.keymap.set({ "n", "x", "o" }, lhs, function()
		jump(lhs, forward, use_end)
	end, { desc = desc })
end

-- Remove buffer-local ftplugin [m/]m/[M/]M (e.g. python, ruby) when a Treesitter textobjects query exists.
api.nvim_create_autocmd("FileType", {
	group = api.nvim_create_augroup("liu/func_jump", { clear = true }),
	callback = function(ev)
		local lang = vim.treesitter.language.get_lang(ev.match)
		if not lang or #vim.treesitter.query.get_files(lang, "textobjects") == 0 then
			return
		end
		for _, spec in ipairs(specs) do
			local lhs = spec[1]
			for _, mode in ipairs({ "n", "x", "o" }) do
				local m = vim.fn.maparg(lhs, mode, false, true)
				if m and m.buffer == 1 then
					pcall(vim.keymap.del, mode, lhs, { buffer = ev.buf })
				end
			end
		end
	end,
})
