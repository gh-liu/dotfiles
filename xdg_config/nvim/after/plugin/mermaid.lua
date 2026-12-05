-- Click the language label (OSC 8), or use gx, to open the rendered diagram.
-- Rendering happens on mermaid.ink only when the link is opened.
-- Use :MermaidPreview to render the Mermaid block under the cursor into a
-- floating window via selkie and Neovim's built-in vim.ui.img API.
local api = vim.api
local namespace = api.nvim_create_namespace("liu/mermaid")

local function parse_blocks(buf)
	local blocks = {}
	local block
	for i, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
		local indent, fence, info = line:match("^( *)(`+)(.*)$")
		if not fence then
			indent, fence, info = line:match("^( *)(~+)(.*)$")
		end

		if block then
			if fence and fence:sub(1, 1) == block.marker and #fence >= block.length and info:match("^%s*$") then
				if block.col and #block.lines > 0 then
					blocks[#blocks + 1] = {
						start_row = block.row,
						end_row = i - 1,
						col = block.col,
						code = table.concat(block.lines, "\n"),
					}
				end
				block = nil
			else
				-- Markdown strips up to the opening fence's indentation.
				local spaces = #(line:match("^ *") or "")
				block.lines[#block.lines + 1] = line:sub(math.min(spaces, block.indent) + 1)
			end
		elseif fence and #fence >= 3 and (fence:sub(1, 1) ~= "`" or not info:find("`", 1, true)) then
			local whitespace, language = info:match("^(%s*)(%S+)")
			block = {
				row = i - 1,
				col = language == "mermaid" and (#indent + #fence + #whitespace) or nil,
				marker = fence:sub(1, 1),
				length = #fence,
				indent = #indent,
				lines = {},
			}
		end
	end
	return blocks
end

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
		-- Persistent marks also let the built-in gx discover URLs between redraws.
		return false
	end,
})

local png_cache = {}
local png_cache_order = {}
local MAX_CACHE_ENTRIES = 32
local preview_group = api.nvim_create_augroup("liu/mermaid-preview", { clear = true })
local active_preview
local request_seq = 0

local function cache_put(key, data)
	if not png_cache[key] then
		png_cache_order[#png_cache_order + 1] = key
		if #png_cache_order > MAX_CACHE_ENTRIES then
			local oldest = table.remove(png_cache_order, 1)
			png_cache[oldest] = nil
		end
	end
	png_cache[key] = data
end

local function png_dimensions(bytes)
	if type(bytes) ~= "string" or #bytes < 24 then
		return nil
	end
	if bytes:sub(1, 8) ~= "\137PNG\r\n\026\n" or bytes:sub(13, 16) ~= "IHDR" then
		return nil
	end
	local b1, b2, b3, b4, b5, b6, b7, b8 = bytes:byte(17, 24)
	local width = ((b1 * 256 + b2) * 256 + b3) * 256 + b4
	local height = ((b5 * 256 + b6) * 256 + b7) * 256 + b8
	if width <= 0 or height <= 0 then
		return nil
	end
	return width, height
end

local function fit_cells(px_w, px_h, max_cols, max_rows)
	-- Terminal cells are roughly twice as tall as they are wide.
	local cell_aspect = 2.0
	local target_ratio = (px_w / px_h) * cell_aspect
	local natural_cols = math.ceil(px_w / 8)
	local cols = math.min(max_cols, math.max(20, natural_cols))
	local rows = math.max(1, math.floor(cols / target_ratio + 0.5))
	if rows > max_rows then
		rows = max_rows
		cols = math.max(1, math.min(max_cols, math.floor(rows * target_ratio + 0.5)))
	end
	return cols, rows
end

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
	local pad_w = has_frame and 2 or (border == "shadow" and 1 or 0)
	local pad_h = has_frame and 2 or (border == "shadow" and 1 or 0)
	local avail_cols = math.max(1, vim.o.columns - pad_w)
	local avail_rows = math.max(1, vim.o.lines - vim.o.cmdheight - 2 - pad_h)
	local max_cols = math.min(avail_cols, math.max(10, math.floor(vim.o.columns * 0.85) - pad_w))
	local max_rows = math.min(avail_rows, math.max(5, math.floor((vim.o.lines - vim.o.cmdheight - 2) * 0.85) - pad_h))
	local cols, rows = fit_cells(px_w, px_h, max_cols, max_rows)

	local buf = api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].modifiable = false
	vim.bo[buf].filetype = "mermaid-preview"

	local win_opts = {
		relative = "editor",
		width = cols,
		height = rows,
		row = math.max(0, math.floor((vim.o.lines - rows - pad_h) / 2)),
		col = math.max(0, math.floor((vim.o.columns - cols - pad_w) / 2)),
		style = "minimal",
		border = border,
		zindex = 50,
	}
	if has_frame then
		win_opts.title = " Mermaid "
		win_opts.title_pos = "center"
		win_opts.footer = " q / <Esc> close "
		win_opts.footer_pos = "center"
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
	local img_row = pos.row > 0 and pos.row or (win_opts.row + (has_frame and 2 or 1))
	local img_col = pos.col > 0 and pos.col or (win_opts.col + (has_frame and 2 or 1))

	local ok, img_id = pcall(vim.ui.img.set, png_bytes, {
		row = img_row,
		col = img_col,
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

	api.nvim_clear_autocmds({ group = preview_group })
	api.nvim_create_autocmd({ "WinClosed", "BufLeave", "VimResized" }, {
		group = preview_group,
		callback = function(ev)
			if not active_preview then
				api.nvim_clear_autocmds({ group = preview_group })
				return
			end
			if ev.event == "WinClosed" and tonumber(ev.match) ~= active_preview.win then
				return
			end
			if ev.event == "BufLeave" and ev.buf ~= active_preview.buf then
				return
			end
			close_preview()
		end,
	})
	return true
end

local function block_at_cursor(buf, row)
	for _, block in ipairs(parse_blocks(buf)) do
		if row >= block.start_row and row <= block.end_row then
			return block
		end
	end
end

local active_job = nil

local function preview_current()
	if not vim.ui.img then
		vim.notify("vim.ui.img is not available in this Neovim version", vim.log.levels.ERROR)
		return
	end

	local origin_win = api.nvim_get_current_win()
	local buf = api.nvim_get_current_buf()
	local row = api.nvim_win_get_cursor(origin_win)[1] - 1
	local block = block_at_cursor(buf, row)
	if not block then
		vim.notify("Cursor is not inside a Mermaid code block", vim.log.levels.WARN)
		return
	end

	local theme = vim.o.background == "light" and "default" or "dark"
	local cache_key = vim.fn.sha256(theme .. "\0" .. block.code)
	request_seq = request_seq + 1
	local seq = request_seq
	if active_job then
		pcall(active_job.kill, active_job, 15)
		active_job = nil
	end

	local cached = png_cache[cache_key]
	if cached then
		show_preview(cached)
		return
	end

	if vim.fn.executable("selkie") ~= 1 then
		vim.notify("selkie not found in PATH", vim.log.levels.ERROR)
		return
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
				vim.notify("Mermaid preview failed: " .. msg, vim.log.levels.ERROR)
				return
			end
			if show_preview(obj.stdout) then
				cache_put(cache_key, obj.stdout)
			end
		end)
	)
end

api.nvim_create_user_command("MermaidPreview", preview_current, {
	desc = "Preview the Mermaid code block under the cursor with selkie",
})
