local api = vim.api
local autocmd = api.nvim_create_autocmd

local image_group = api.nvim_create_augroup("liu/image_preview", { clear = true })
local png_pattern = "*.[pP][nN][gG]"
local preview, image_supported
local preview_pending = false
local function clear_image()
	local old = preview
	if not old then
		return
	end
	preview = nil
	vim.ui.img.del(old.image)
	if api.nvim_win_is_valid(old.canvas) then
		api.nvim_win_close(old.canvas, true)
	end
end

local function image_position(winid)
	local win = vim.fn.getwininfo(winid)[1]
	return { row = win.winrow + win.winbar, col = win.wincol, width = win.width, height = win.height }
end

local function canvas_geometry(rect)
	return { relative = "editor", row = rect.row - 1, col = rect.col - 1, width = rect.width, height = rect.height }
end

local function show_image(img, bytes)
	local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
	local rect = image_position(win)
	local canvas_buf = api.nvim_create_buf(false, true)
	vim.bo[canvas_buf].bufhidden = "wipe"
	local config = canvas_geometry(rect)
	config.style, config.border, config.focusable, config.noautocmd = "minimal", "none", false, true
	local canvas = api.nvim_open_win(canvas_buf, false, config)
	vim.wo[canvas].winblend = 0
	local ok, image = pcall(img.set, bytes, rect)
	if not ok then
		api.nvim_win_close(canvas, true)
		error(image)
	end
	preview = { image = image, canvas = canvas, win = win, buf = buf, rect = rect }
end

autocmd({ "BufReadPost", "BufEnter", "WinEnter" }, {
	group = image_group,
	pattern = png_pattern,
	desc = "Preview the active window's PNG via the Kitty graphics protocol",
	callback = function(args)
		if args.event == "BufReadPost" and preview and args.buf == preview.buf then
			clear_image()
		end
		if preview_pending then
			return
		end
		-- Wait for the buffer switch and window layout to settle.
		preview_pending = true
		vim.schedule(function()
			local function active_png()
				local name = api.nvim_buf_get_name(0)
				if vim.bo.buftype == "" and name:sub(-4):lower() == ".png" then
					return name
				end
			end

			local img = vim.ui.img
			local path = active_png()
			local supported = image_supported
			if img and path and not preview and supported == nil then
				supported = img._supported()
				if #api.nvim_list_uis() > 0 then
					image_supported = supported
				end
				-- The capability probe can process events while it waits for a response.
				path = active_png()
			end
			preview_pending = false
			if not (img and supported and path) or preview then
				return
			end
			local ok, bytes = pcall(vim.fn.readblob, path)
			if ok and bytes:sub(1, 8) == "\137PNG\r\n\26\n" then
				show_image(img, bytes)
			end
		end)
	end,
})
autocmd({ "BufLeave", "WinLeave" }, { group = image_group, pattern = png_pattern, callback = clear_image })
autocmd("WinClosed", {
	group = image_group,
	callback = function(args)
		if preview and preview.canvas == tonumber(args.match) then
			vim.ui.img.del(preview.image)
			preview = nil
		end
	end,
})
autocmd("WinResized", {
	group = image_group,
	callback = function()
		if not preview or not api.nvim_win_is_valid(preview.canvas) then
			return
		end
		local rect = image_position(preview.win)
		if not vim.deep_equal(rect, preview.rect) then
			api.nvim_win_set_config(preview.canvas, canvas_geometry(rect))
			vim.ui.img.set(preview.image, rect)
			preview.rect = rect
		end
	end,
})
