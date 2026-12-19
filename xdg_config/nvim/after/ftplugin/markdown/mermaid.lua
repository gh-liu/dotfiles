-- Browser links for Mermaid diagrams in Markdown fenced blocks.
local api = vim.api
local namespace = api.nvim_create_namespace("liu/mermaid")

local undo = ("call nvim_buf_clear_namespace(0, %d, 0, -1) | unlet! b:mermaid_changedtick"):format(namespace)
vim.b.undo_ftplugin = vim.b.undo_ftplugin and (vim.b.undo_ftplugin .. " | " .. undo) or undo

if vim.g.loaded_mermaid ~= nil then
	return
end
vim.g.loaded_mermaid = true

-- Section: Locate Mermaid fences via Treesitter

local mermaid_query
local function get_query()
	if not mermaid_query then
		mermaid_query = vim.treesitter.query.parse(
			"markdown",
			[[
			(fenced_code_block
				(fenced_code_block_delimiter) @open
				(info_string (language) @lang)
				(code_fence_content) @content
				(fenced_code_block_delimiter) @close) @block
			]]
		)
	end
	return mermaid_query
end

local function in_blockquote(node)
	local parent = node:parent()
	while parent do
		if parent:type() == "block_quote" then
			return true
		end
		parent = parent:parent()
	end
	return false
end

local function parse_blocks(buf)
	local ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
	if not ok or not parser then
		return {}
	end
	local tree = parser:parse()[1]
	if not tree then
		return {}
	end
	local query = get_query()
	local blocks = {}
	for _, match in query:iter_matches(tree:root(), buf, 0, -1, { all = true }) do
		local open_node, lang_node, close_node, block_node
		for id, nodes in pairs(match) do
			local name = query.captures[id]
			if name == "open" then
				open_node = nodes[1]
			elseif name == "lang" then
				lang_node = nodes[1]
			elseif name == "close" then
				close_node = nodes[#nodes]
			elseif name == "block" then
				block_node = nodes[1]
			end
		end
		if
			open_node
			and lang_node
			and close_node
			and block_node
			and open_node:id() ~= close_node:id()
			and not in_blockquote(block_node)
			and vim.treesitter.get_node_text(lang_node, buf) == "mermaid"
		then
			local open_row = open_node:start()
			local indent = #(vim.treesitter.get_node_text(open_node, buf):match("^ *") or "")
			local _, lang_col = lang_node:start()
			local close_row = close_node:start()
			if close_row > open_row + 1 then
				local raw_lines = api.nvim_buf_get_lines(buf, open_row + 1, close_row, false)
				local dedented = {}
				for i, line in ipairs(raw_lines) do
					local spaces = #(line:match("^ *") or "")
					dedented[i] = line:sub(math.min(spaces, indent) + 1)
				end
				blocks[#blocks + 1] = {
					start_row = open_row,
					col = lang_col,
					code = table.concat(dedented, "\n"),
				}
			end
		end
	end
	return blocks
end

-- Section: Show browser links

local function refresh(buf)
	api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	for _, block in ipairs(parse_blocks(buf)) do
		local payload = vim.json.encode({ code = block.code, mermaid = { theme = "default" } })
		local encoded = vim.base64.encode(payload):gsub("+", "-"):gsub("/", "_"):gsub("=+$", "")
		api.nvim_buf_set_extmark(buf, namespace, block.start_row, block.col, {
			end_col = block.col + #"mermaid",
			hl_group = "Underlined",
			url = "https://mermaid.ink/svg/base64:" .. encoded,
		})
	end
end

api.nvim_set_decoration_provider(namespace, {
	on_win = function(_, _, buf)
		if vim.bo[buf].filetype == "markdown" then
			local tick = api.nvim_buf_get_changedtick(buf)
			if vim.b[buf].mermaid_changedtick ~= tick then
				refresh(buf)
				vim.b[buf].mermaid_changedtick = tick
			end
		end
		return false
	end,
})
