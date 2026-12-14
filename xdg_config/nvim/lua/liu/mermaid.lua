-- Mermaid preview and browser-link fallback for Markdown fenced blocks.
-- - :MermaidPreview renders the block under cursor via local `selkie` into a centered
--   floating window using `vim.ui.img` (Kitty Graphics Protocol), cached per session by
--   content+theme and cleaned up on q/<Esc>/leave.
-- - Browser fallback: an `on_win` decoration provider (`changedtick`-cached) attaches
--   persistent URL extmarks on the `mermaid` fence label for OSC 8 click or `gx`
--   (rendered on demand via mermaid.ink).
-- - Uses Neovim's built-in Markdown Treesitter parser (ignores nested/unclosed/blockquote fences).
-- - Regression test: tests/mermaid.lua
local api = vim.api
local M = {}

local namespace = api.nvim_create_namespace("liu/mermaid")
local preview_group = api.nvim_create_augroup("liu/mermaid-preview", { clear = true })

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
					end_row = close_row,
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

-- Lazily register decoration provider once a markdown buffer is opened.
local provider_registered = false
function M.ensure_provider()
	if provider_registered then
		return
	end
	provider_registered = true
	api.nvim_set_decoration_provider(namespace, {
		on_win = function(_, _, buf)
			local tick = api.nvim_buf_get_changedtick(buf)
			if vim.bo[buf].filetype ~= "markdown" then
				if vim.b[buf].mermaid_changedtick then
					api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
					vim.b[buf].mermaid_changedtick = nil
				end
			elseif vim.b[buf].mermaid_changedtick ~= tick then
				refresh(buf)
				vim.b[buf].mermaid_changedtick = tick
			end
			return false
		end,
	})
end

local png_cache, png_cache_order = {}, {}
local MAX_CACHE_ENTRIES = 32
local active_preview, active_job
local request_seq = 0

-- Section: Cache and size rendered diagrams

local function cache_put(key, data)
	if not png_cache[key] then
		png_cache_order[#png_cache_order + 1] = key
		if #png_cache_order > MAX_CACHE_ENTRIES then
			png_cache[table.remove(png_cache_order, 1)] = nil
		end
	end
	png_cache[key] = data
end

local function png_dimensions(bytes)
	if type(bytes) ~= "string" or #bytes < 24 or bytes:sub(1, 8) ~= "\137PNG\r\n\026\n" or bytes:sub(13, 16) ~= "IHDR" then
		return nil
	end
	local b1, b2, b3, b4, b5, b6, b7, b8 = bytes:byte(17, 24)
	local w = ((b1 * 256 + b2) * 256 + b3) * 256 + b4
	local h = ((b5 * 256 + b6) * 256 + b7) * 256 + b8
	return (w > 0 and h > 0) and w or nil, h
end

local function fit_cells(px_w, px_h, max_cols, max_rows)
	local target_ratio = (px_w / px_h) * 2.0 -- terminal cells are ~2x taller than wide
	local cols = math.min(max_cols, math.max(20, math.ceil(px_w / 8)))
	local rows = math.max(1, math.floor(cols / target_ratio + 0.5))
	if rows > max_rows then
		rows = max_rows
		cols = math.max(1, math.min(max_cols, math.floor(rows * target_ratio + 0.5)))
	end
	return cols, rows
end

-- Section: Open and close the floating preview

local function close_preview()
	local preview = active_preview
	if not preview then
		return
	end
	active_preview = nil
	api.nvim_clear_autocmds({ group = preview_group })
	if preview.img_id then
		pcall(vim.ui.img.del, preview.img_id)
	end
	if preview.win and api.nvim_win_is_valid(preview.win) then
		pcall(api.nvim_win_close, preview.win, true)
	end
end

local function show_preview(png_bytes)
	local px_w, px_h = png_dimensions(png_bytes)
	if not px_w then
		vim.notify("selkie did not return a valid PNG image", vim.log.levels.ERROR)
		return false
	end

	close_preview()

	local border = vim.o.winborder ~= "" and vim.o.winborder or "single"
	local has_frame = border ~= "none" and border ~= "shadow"
	local pad = has_frame and 2 or (border == "shadow" and 1 or 0)
	local max_cols = math.min(math.max(1, vim.o.columns - pad), math.max(10, math.floor(vim.o.columns * 0.85) - pad))
	local usable_lines = vim.o.lines - vim.o.cmdheight - 2
	local max_rows = math.min(math.max(1, usable_lines - pad), math.max(5, math.floor(usable_lines * 0.85) - pad))
	local cols, rows = fit_cells(px_w, px_h, max_cols, max_rows)

	local buf = api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].modifiable = false

	local win_opts = {
		relative = "editor",
		width = cols,
		height = rows,
		row = math.max(0, math.floor((vim.o.lines - rows - pad) / 2)),
		col = math.max(0, math.floor((vim.o.columns - cols - pad) / 2)),
		style = "minimal",
		border = border,
		zindex = 50,
	}
	if has_frame then
		win_opts.title, win_opts.title_pos = " Mermaid ", "center"
		win_opts.footer, win_opts.footer_pos = " q / <Esc> close ", "center"
	end

	local ok_win, win = pcall(api.nvim_open_win, buf, true, win_opts)
	if not ok_win then
		pcall(api.nvim_buf_delete, buf, { force = true })
		vim.notify("Failed to open Mermaid preview window: " .. tostring(win), vim.log.levels.ERROR)
		return false
	end
	vim.wo[win][0].winhl = "Normal:NormalFloat,FloatBorder:FloatBorder"

	vim.cmd("redraw")
	local pos = vim.fn.screenpos(win, 1, 1)
	local ok, img_id = pcall(vim.ui.img.set, png_bytes, {
		row = pos.row > 0 and pos.row or (win_opts.row + (has_frame and 2 or 1)),
		col = pos.col > 0 and pos.col or (win_opts.col + (has_frame and 2 or 1)),
		width = cols,
		height = rows,
		zindex = 50,
	})
	if not ok then
		if api.nvim_win_is_valid(win) then
			pcall(api.nvim_win_close, win, true)
		end
		vim.notify("Failed to display Mermaid preview: " .. tostring(img_id), vim.log.levels.ERROR)
		return false
	end

	active_preview = { win = win, buf = buf, img_id = img_id }
	for _, lhs in ipairs({ "q", "<Esc>" }) do
		vim.keymap.set("n", lhs, close_preview, { buf = buf, nowait = true, silent = true })
	end
	vim.bo[buf].filetype = "mermaid-preview"

	api.nvim_clear_autocmds({ group = preview_group })
	api.nvim_create_autocmd({ "WinClosed", "BufLeave", "VimResized" }, {
		group = preview_group,
		callback = function(ev)
			if not active_preview then
				api.nvim_clear_autocmds({ group = preview_group })
			elseif
				(ev.event == "WinClosed" and tonumber(ev.match) == active_preview.win)
				or (ev.event == "BufLeave" and ev.buf == active_preview.buf)
				or ev.event == "VimResized"
			then
				close_preview()
			end
		end,
	})
	return true
end

-- Section: Render the diagram under the cursor

function M.preview_current()
	if not vim.ui.img then
		return vim.notify("vim.ui.img is not available in this Neovim version", vim.log.levels.ERROR)
	end
	local origin_win = api.nvim_get_current_win()
	local buf = api.nvim_get_current_buf()
	local row = api.nvim_win_get_cursor(origin_win)[1] - 1
	local block
	for _, candidate in ipairs(parse_blocks(buf)) do
		if row >= candidate.start_row and row <= candidate.end_row then
			block = candidate
			break
		end
	end
	if not block then
		return vim.notify("Cursor is not inside a Mermaid code block", vim.log.levels.WARN)
	end

	local theme = vim.o.background == "light" and "default" or "dark"
	local cache_key = vim.fn.sha256(theme .. "\0" .. block.code)
	request_seq = request_seq + 1
	local seq = request_seq
	if active_job then
		pcall(active_job.kill, active_job, 15)
		active_job = nil
	end
	if png_cache[cache_key] then
		return show_preview(png_cache[cache_key])
	end
	if vim.fn.executable("selkie") ~= 1 then
		return vim.notify("selkie not found in PATH", vim.log.levels.ERROR)
	end

	active_job = vim.system(
		{ "selkie", "-i", "-", "-o", "-", "-e", "png", "-t", theme, "-q" },
		{ stdin = block.code, text = false, timeout = 10000 },
		vim.schedule_wrap(function(obj)
			if seq ~= request_seq then
				return
			end
			active_job = nil
			if api.nvim_get_current_win() ~= origin_win or api.nvim_get_current_buf() ~= buf then
				return
			end
			if obj.code ~= 0 then
				local msg = (obj.stderr and obj.stderr ~= "") and vim.trim(obj.stderr)
					or ("selkie exited with code " .. tostring(obj.code))
				return vim.notify("Mermaid preview failed: " .. msg, vim.log.levels.ERROR)
			end
			if show_preview(obj.stdout) then
				cache_put(cache_key, obj.stdout)
			end
		end)
	)
end

return M
