local api, dap = vim.api, require("dap")
local output = require("liu.dap.output")

for _, file in ipairs(api.nvim_get_runtime_file("dap/*.lua", true)) do
	dofile(file)
end

dap.defaults.fallback.switchbuf = "usetab,uselast"
output.setup(dap)
dap.providers.configs["g:dap_configurations"] = function(bufnr)
	local g = vim.g.dap_configurations
	return type(g) == "table" and g[vim.bo[bufnr].filetype] or {}
end

api.nvim_set_hl(0, "DebugLine", { link = "CursorLine", default = true })
for name, s in pairs({
	DapStopped = { "", "ModeMsg", "ModeMsg" },
	DapLogPoint = { "", "Tag", "Tag" },
	DapBreakpoint = { "", "Debug", "DebugLine" },
	DapBreakpointCondition = { "", "Conditional", "Conditional" },
	DapBreakpointRejected = { "", "ErrorMsg", "" },
}) do
	vim.fn.sign_define(name, { text = s[1], texthl = s[2], numhl = s[2], linehl = s[3] })
end

local sidebars = {}
local function toggle_sidebar(kind)
	if not sidebars[kind] then
		local w = require("dap.ui.widgets")
		sidebars[kind] = w.sidebar(w[kind], {}, "leftabove 30vnew")
	end
	sidebars[kind].toggle()
end

local function resolve_expr(opts)
	if opts.args ~= "" then
		return opts.args
	end
	if opts.range > 0 then
		local expr = table.concat(api.nvim_buf_get_lines(0, opts.line1 - 1, opts.line2, false), "\n")
		return expr ~= "" and expr or nil
	end
end

local function visual_expr()
	local region = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), {
		type = vim.fn.mode(),
		exclusive = vim.o.selection == "exclusive",
	})
	vim.cmd.normal({ args = { vim.keycode("<Esc>") }, bang = true })
	return table.concat(region, "\n")
end

local expr_ops = {
	DapHover = function(expr)
		require("dap.ui.widgets").hover(expr)
	end,
	DapPreview = function(expr)
		require("dap.ui.widgets").preview(expr, { listener = { "event_stopped" } })
	end,
}
for name, fn in pairs(expr_ops) do
	vim.keymap.set("x", "<Plug>(" .. name .. ")", function()
		fn(visual_expr())
	end)
	api.nvim_create_user_command(name, function(opts)
		fn(resolve_expr(opts))
	end, { nargs = "?", range = true })
end

for name, fn in pairs({
	DapRunLast = dap.run_last,
	DapRunToCursor = dap.run_to_cursor,
	DapScopes = function()
		toggle_sidebar("scopes")
	end,
	DapFrames = function()
		toggle_sidebar("frames")
	end,
}) do
	api.nvim_create_user_command(name, fn, { nargs = 0 })
end
api.nvim_create_user_command("DapOutput", function(opts)
	if opts.bang then
		output.clear()
		return
	end
	local wincmd = opts.mods ~= "" and (opts.mods .. " split") or nil
	output.toggle(wincmd)
end, { nargs = 0, bang = true, desc = "Toggle DAP ANSI output window (! clears)" })

local aug = api.nvim_create_augroup("liu/dap/ui", { clear = true })
api.nvim_create_autocmd("FileType", {
	group = aug,
	pattern = "dap-float",
	callback = function(ev)
		vim.keymap.set("n", "q", "<cmd>quit<cr>", { buf = ev.buf })
	end,
})
api.nvim_create_autocmd("FileType", {
	group = aug,
	pattern = "dap-*",
	callback = function(ev)
		for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
			vim.wo[win][0].signcolumn, vim.wo[win][0].foldcolumn = "no", "0"
			vim.wo[win][0].number, vim.wo[win][0].relativenumber = false, false
		end
	end,
})
api.nvim_create_autocmd("FileType", {
	pattern = "dap-repl",
	group = aug,
	callback = function(ev)
		vim.cmd([[syntax match Debug '^dap>']])
		vim.b[ev.buf].blink_cmp_sources = { "buffer", "omni" }
		api.nvim_create_autocmd("BufEnter", {
			group = api.nvim_create_augroup("liu/dap/repl-autoquit-" .. ev.buf, { clear = true }),
			buf = ev.buf,
			callback = function()
				if vim.fn.winnr("$") < 2 then
					vim.cmd.quit({ bang = true, mods = { silent = true } })
				end
			end,
		})
	end,
})
