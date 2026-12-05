require("liu.dap.events")

local adapters_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "lua", "liu", "dap", "adapters")
for name, type in vim.fs.dir(adapters_dir) do
	if type == "file" and name:sub(-4) == ".lua" then
		require("liu.dap.adapters." .. name:sub(1, -5))
	end
end

local dap = require("dap")
dap.defaults.fallback.switchbuf = "usetab,uselast"
-- dap.defaults.fallback.focus_terminal = true
-- dap.defaults.fallback.force_external_terminal = true
-- dap.defaults.fallback.external_terminal = {
-- 	command = "tmux",
-- 	args = {
-- 		"split-pane",
-- 		"-c",
-- 		"#{pane_current_path}",
-- 	},
-- }

-- :h dap-providers-configs
dap.providers.configs["g:dap_configurations"] = function(bufnr)
	local g = vim.g.dap_configurations
	if type(g) ~= "table" then
		return {}
	end
	return g[vim.bo[bufnr].filetype] or {}
end

vim.api.nvim_set_hl(0, "DebugLine", { link = "CursorLine", default = true })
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

local api = vim.api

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
		local lines = api.nvim_buf_get_lines(0, opts.line1 - 1, opts.line2, false)
		local expr = table.concat(lines, "\n")
		return expr ~= "" and expr or nil
	end
	return nil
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
local dap_cmds = {
	DapRunLast = {
		fn = function()
			if vim.g.dap_last_config then
				dap.run(vim.g.dap_last_config)
				print(vim.g.dap_last_config.name)
			else
				dap.run_last()
			end
		end,
		opts = { nargs = 0 },
	},
	DapStatus = {
		fn = function()
			vim.api.nvim_echo({ { dap.status(), "Debug" } }, false, {})
		end,
		opts = { nargs = 0 },
	},
	DapRunToCursor = {
		fn = function()
			dap.run_to_cursor()
		end,
		opts = { nargs = 0 },
	},
	DapStepBack = {
		fn = function()
			dap.step_back()
		end,
		opts = { nargs = 0 },
	},
	DapDown = {
		fn = function()
			dap.down()
		end,
		opts = { nargs = 0 },
	},
	DapUp = {
		fn = function()
			dap.up()
		end,
		opts = { nargs = 0 },
	},
	DapFocusFrame = {
		fn = function()
			dap.focus_frame()
		end,
		opts = { nargs = 0 },
	},
	DapHover = {
		fn = function(opts)
			dap_hover(resolve_dap_expr(opts))
		end,
		opts = { nargs = "?", range = true },
	},
	DapPreview = {
		fn = function(opts)
			dap_preview(resolve_dap_expr(opts))
		end,
		opts = { nargs = "?", range = true },
	},
	DapScopes = {
		fn = function()
			toggle_sidebar("scopes")
		end,
		opts = { nargs = 0 },
	},
	DapFrames = {
		fn = function()
			toggle_sidebar("frames")
		end,
		opts = { nargs = 0 },
	},
	DapThreads = {
		fn = function()
			toggle_sidebar("threads")
		end,
		opts = { nargs = 0 },
	},
}

for name, spec in pairs(dap_cmds) do
	api.nvim_create_user_command(name, spec.fn, spec.opts)
end

vim.api.nvim_create_autocmd({ "FileType" }, {
	pattern = "dap-float",
	callback = function(ev)
		local buf = ev.buf
		vim.keymap.set("n", "q", "<cmd>quit<cr>", { buffer = buf })
	end,
})

vim.api.nvim_create_autocmd({ "BufWinEnter" }, {
	pattern = "dap-*",
	callback = function(ev)
		local win = vim.api.nvim_get_current_win()
		vim.wo[win][0].signcolumn = "no"
		vim.wo[win][0].foldcolumn = "0"
		vim.wo[win][0].number = false
		vim.wo[win][0].relativenumber = false
	end,
})

vim.api.nvim_create_autocmd("FileType", {
	pattern = "dap-repl",
	group = vim.api.nvim_create_augroup("liu/dap/repl-setup", { clear = true }),
	callback = function(ev)
		vim.cmd([[syntax match Debug '^dap>']])

		vim.b.blink_cmp_sources = { "buffer", "omni" }

		local win = vim.api.nvim_get_current_win()
		-- vim.wo[win].winfixbuf = true

		api.nvim_create_autocmd({ "BufEnter" }, {
			callback = function(ev)
				if vim.fn.winnr("$") < 2 then
					vim.cmd.quit({ bang = true, mods = { silent = true } })
				end
			end,
			buffer = ev.buf,
		})
	end,
})
