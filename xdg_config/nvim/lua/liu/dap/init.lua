local api = vim.api
local dap = require("dap")

local adapters_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "lua", "liu", "dap", "adapters")
if vim.uv.fs_stat(adapters_dir) then
	for name, kind in vim.fs.dir(adapters_dir) do
		if kind == "file" and name:sub(-4) == ".lua" then
			require("liu.dap.adapters." .. name:sub(1, -5))
		end
	end
end

dap.defaults.fallback.switchbuf = "usetab,uselast"

-- :h dap-providers-configs
dap.providers.configs["g:dap_configurations"] = function(bufnr)
	local g = vim.g.dap_configurations
	return type(g) == "table" and g[vim.bo[bufnr].filetype] or {}
end

api.nvim_set_hl(0, "DebugLine", { link = "CursorLine", default = true })
local signs = {
	DapStopped = { text = "", texthl = "ModeMsg", numhl = "ModeMsg", linehl = "ModeMsg" },
	DapLogPoint = { text = "", texthl = "Tag", numhl = "Tag", linehl = "Tag" },
	DapBreakpoint = { text = "", texthl = "Debug", numhl = "Debug", linehl = "DebugLine" },
	DapBreakpointCondition = { text = "", texthl = "Conditional", numhl = "Conditional", linehl = "Conditional" },
	DapBreakpointRejected = { text = "", texthl = "ErrorMsg", numhl = "ErrorMsg", linehl = "" },
}
for name, opt in pairs(signs) do
	vim.fn.sign_define(name, opt)
end

local sidebars = {}
local function toggle_sidebar(kind)
	if not sidebars[kind] then
		local widgets = require("dap.ui.widgets")
		sidebars[kind] = widgets.sidebar(widgets[kind], {}, "leftabove 30vnew")
	end
	sidebars[kind].toggle()
end

local function resolve_dap_expr(opts)
	if opts.args ~= "" then
		return opts.args
	end
	if opts.range > 0 then
		local expr = table.concat(api.nvim_buf_get_lines(0, opts.line1 - 1, opts.line2, false), "\n")
		return expr ~= "" and expr or nil
	end
end

local function dap_hover(expr)
	require("dap.ui.widgets").hover(expr)
end

local function dap_preview(expr)
	require("dap.ui.widgets").preview(expr, { listener = { "event_stopped" } })
end

local function visual_expr()
	local region = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), {
		type = vim.fn.mode(),
		exclusive = vim.o.selection == "exclusive",
	})
	vim.cmd.normal({ args = { vim.keycode("<Esc>") }, bang = true })
	return table.concat(region, "\n")
end

vim.keymap.set("x", "<Plug>(DapHover)", function()
	dap_hover(visual_expr())
end)
vim.keymap.set("x", "<Plug>(DapPreview)", function()
	dap_preview(visual_expr())
end)

-- Supplement nvim-dap's built-in :Dap* commands (:h dap.txt)
local simple_cmds = {
	DapRunLast = dap.run_last,
	DapStatus = function()
		api.nvim_echo({ { dap.status(), "Debug" } }, false, {})
	end,
	DapRunToCursor = dap.run_to_cursor,
	DapStepBack = dap.step_back,
	DapDown = dap.down,
	DapUp = dap.up,
	DapFocusFrame = dap.focus_frame,
	DapScopes = function()
		toggle_sidebar("scopes")
	end,
	DapFrames = function()
		toggle_sidebar("frames")
	end,
	DapThreads = function()
		toggle_sidebar("threads")
	end,
}
for name, fn in pairs(simple_cmds) do
	api.nvim_create_user_command(name, fn, { nargs = 0 })
end

api.nvim_create_user_command("DapHover", function(opts)
	dap_hover(resolve_dap_expr(opts))
end, { nargs = "?", range = true })
api.nvim_create_user_command("DapPreview", function(opts)
	dap_preview(resolve_dap_expr(opts))
end, { nargs = "?", range = true })

local aug_dap_ui = api.nvim_create_augroup("liu/dap/ui", { clear = true })
api.nvim_create_autocmd("FileType", {
	group = aug_dap_ui,
	pattern = "dap-float",
	callback = function(ev)
		vim.keymap.set("n", "q", "<cmd>quit<cr>", { buf = ev.buf })
	end,
})
api.nvim_create_autocmd("FileType", {
	group = aug_dap_ui,
	pattern = "dap-*",
	callback = function(ev)
		for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
			vim.wo[win][0].signcolumn = "no"
			vim.wo[win][0].foldcolumn = "0"
			vim.wo[win][0].number = false
			vim.wo[win][0].relativenumber = false
		end
	end,
})
api.nvim_create_autocmd("FileType", {
	pattern = "dap-repl",
	group = aug_dap_ui,
	callback = function(ev)
		vim.cmd([[syntax match Debug '^dap>']])
		vim.b[ev.buf].blink_cmp_sources = { "buffer", "omni" }
		local repl_group = api.nvim_create_augroup("liu/dap/repl-autoquit-" .. ev.buf, { clear = true })
		api.nvim_create_autocmd("BufEnter", {
			group = repl_group,
			buf = ev.buf,
			callback = function()
				if vim.fn.winnr("$") < 2 then
					vim.cmd.quit({ bang = true, mods = { silent = true } })
				end
			end,
		})
	end,
})
