-- mini.files workflow extensions (base setup in lua/liu/pack.lua; bookmarks in mini_files_bookmarks.lua):
--   <leader>e / <leader>E / :DirOpen  open at current file/ancestor, cwd, or explicit dir
--   gx / `- / <CR> / <leader><CR>     OS open, terminal in dir, open-and-close, synchronize
--   Highlights argv files with Todo, deletes matching buffers on unlink, and clamps reused-float topline.
if vim.g.loaded_mini_files ~= nil then
	return
end
vim.g.loaded_mini_files = true

local api = vim.api
local aug_files = api.nvim_create_augroup("liu/mini_files", { clear = true })

local function real_bufname(bufnr)
	local bufname = api.nvim_buf_get_name(bufnr)
	local namespace = bufname:match("^(%a%a+):")
	if not namespace then
		return bufname
	end
	local real_fn = namespace:sub(1, 1):upper() .. namespace:sub(2) .. "Real"
	if vim.fn.exists("*" .. real_fn) == 0 then
		return bufname
	end
	local ok, real = pcall(vim.fn[real_fn], bufname)
	return (ok and type(real) == "string" and #real > 0) and real or bufname
end

-- Section: Highlight command-line files

local argv_set
api.nvim_create_autocmd("User", {
	group = aug_files,
	pattern = "MiniFilesExplorerClose",
	callback = function()
		argv_set = nil
	end,
})

-- Depends on MiniFiles.setup() running first in lua/liu/pack.lua.
local ok, MiniFiles = pcall(require, "mini.files")
if ok then
	MiniFiles.config.content.highlight = function(fs_entry)
		if fs_entry.fs_type == "file" then
			if not argv_set then
				argv_set = {}
				for _, arg in ipairs(vim.fn.argv()) do
					local abs = vim.fs.abspath(arg)
					argv_set[abs] = true
					local real = vim.uv.fs_realpath(abs)
					if real then
						argv_set[real] = true
					end
				end
			end
			if argv_set[fs_entry.path] then
				return "Todo"
			end
		end
		return MiniFiles.default_highlight(fs_entry)
	end
end

-- Section: Open and synchronize entries

api.nvim_create_autocmd("User", {
	group = aug_files,
	pattern = "MiniFilesBufferCreate",
	callback = function(args)
		local mf = require("mini.files")
		local buf = args.data.buf_id
		vim.b[buf].completion = false

		vim.keymap.set("n", "gx", function()
			local entry = mf.get_fs_entry()
			if entry and entry.path then
				vim.ui.open(entry.path)
			end
		end, { buf = buf, desc = "OS open" })

		vim.keymap.set("n", "`-", function()
			local entry = mf.get_fs_entry()
			local dir = entry and entry.path and vim.fs.dirname(entry.path)
			if not dir then
				local st = mf.get_explorer_state()
				dir = st and st.branch and st.branch[st.depth_focus]
			end
			if not dir then
				return
			end
			if mf.close() == false then
				return
			end
			vim.cmd("bo new | lcd " .. vim.fn.fnameescape(dir) .. " | terminal")
		end, { buf = buf, desc = "Open terminal in current dir" })

		vim.keymap.set("n", "<CR>", function()
			mf.go_in({ close_on_file = true })
		end, { buf = buf, desc = "Go in (close on file)" })

		vim.keymap.set("n", "<leader><CR>", mf.synchronize, { buf = buf, desc = "Synchronize changes" })
	end,
})

-- Section: Adjust explorer windows

api.nvim_create_autocmd("User", {
	group = aug_files,
	pattern = "MiniFilesWindowUpdate",
	callback = function(args)
		local win = args.data.win_id
		local buf = args.data.buf_id
		if vim.wo[win][0].signcolumn ~= "no" then
			vim.wo[win][0].signcolumn = "no"
		end
		-- mini.files resizes a reused float before switching its buffer, so
		-- jumpoptions+=view can restore a stale topline that hides top entries.
		local max_top = math.max(1, api.nvim_buf_line_count(buf) - api.nvim_win_get_height(win) + 1)
		api.nvim_win_call(win, function()
			if vim.fn.winsaveview().topline > max_top then
				vim.fn.winrestview({ topline = max_top })
			end
		end)
	end,
})

-- Section: Remove buffers for deleted files

api.nvim_create_autocmd("User", {
	group = aug_files,
	pattern = "MiniFilesActionDelete",
	callback = function(args)
		local target = args.data.from
		for _, buf in ipairs(api.nvim_list_bufs()) do
			if api.nvim_buf_is_valid(buf) and api.nvim_buf_get_name(buf) == target then
				local ok, bufremove = pcall(require, "mini.bufremove")
				if ok then
					bufremove.delete(buf, false)
				end
				break
			end
		end
	end,
})

-- Section: Open the explorer

vim.keymap.set("n", "<leader>E", function()
	local mf = require("mini.files")
	if mf.close() == nil then
		mf.open(vim.fn.getcwd())
	end
end, { desc = "Toggle mini.files at cwd" })

vim.keymap.set("n", "<leader>e", function()
	local mf = require("mini.files")
	if mf.close() ~= nil then
		return
	end
	local bufname = real_bufname(0)
	local is_dir = vim.fn.isdirectory(bufname) == 1
	local dirs = {}
	if is_dir then
		dirs[1] = bufname
	elseif bufname == "" or (vim.fn.filereadable(bufname) == 0 and vim.fn.isdirectory(vim.fs.dirname(bufname)) == 0) then
		bufname = vim.fs.normalize(vim.fn.getcwd())
		dirs[1] = bufname
	end
	for dir in vim.fs.parents(bufname) do
		dirs[#dirs + 1] = dir
	end
	local count = vim.v.count1
	local open_file = count == 1 and vim.fn.filereadable(bufname) == 1
	mf.open(open_file and bufname or dirs[math.min(count, #dirs)])
end, { desc = "Toggle mini.files at current file or ancestor" })

api.nvim_create_user_command("DirOpen", function(opts)
	require("mini.files").open(opts.args)
end, { complete = "dir", nargs = 1, desc = "Open directory in mini.files" })
