--- VSCode-like lightbulb.
--- Implementation inspired from https://github.com/nvimdev/lspsaga.nvim/blob/main/lua/lspsaga/codeaction/lightbulb.lua

local M = {}

local api = vim.api
local lsp = vim.lsp
local utils = require("liu.utils")

local lb_icon = "💡"
local lb_icon_priority = 20
local lb_icon_hl = "DiagnosticSignHint"
local lb_name = "liu/lsp_lightbulb"
local lb_namespace = api.nvim_create_namespace(lb_name)
local code_action_method = lsp.protocol.Methods.textDocument_codeAction

local debounce_ms = 500

local latest_updated_bufnr = nil
local pending_update

--- Updates the lightbulb.
---@param bufnr number? buffer number
---@param line number? clear the lightbulb of the buffer if the line is nil.
local function update_extmark(bufnr, line)
	if not bufnr or not api.nvim_buf_is_valid(bufnr) then
		return
	end

	api.nvim_buf_clear_namespace(bufnr, lb_namespace, 0, -1)

	if not line then
		return
	end

	pcall(vim.api.nvim_buf_set_extmark, bufnr, lb_namespace, line, -1, {
		-- sign
		sign_text = lb_icon,
		priority = lb_icon_priority,
		sign_hl_group = lb_icon_hl,
		-- end of line
		-- virt_text = { {
		-- 	" " .. lb_icon,
		-- 	lb_icon_hl,
		-- } },
		-- hl_mode = "combine",
	})

	latest_updated_bufnr = bufnr
end

---@param diagnostics vim.Diagnostic[]
---@param line integer # 0-based line
---@param col integer # 0-based column
---@return vim.Diagnostic[]
local function filter_diagnostic_at_cursor(diagnostics, line, col)
	return vim.iter(diagnostics)
		:filter(function(diag)
			local end_lnum = diag.end_lnum or diag.lnum
			local end_col = diag.end_col or diag.col
			if line < diag.lnum or line > end_lnum then
				return false
			end
			if line == diag.lnum and col < diag.col then
				return false
			end
			if line == end_lnum and col > end_col then
				return false
			end
			return true
		end)
		:totable()
end

local function clear_update(bufnr)
	if pending_update and pending_update.buf == bufnr then
		pending_update = nil
	end
	update_extmark(bufnr)
end

local function is_current(update)
	return pending_update == update
		and api.nvim_get_current_win() == update.win
		and api.nvim_get_current_buf() == update.buf
		and api.nvim_buf_get_changedtick(update.buf) == update.tick
		and vim.deep_equal(api.nvim_win_get_cursor(update.win), update.cursor)
end

local function render(update)
	if not is_current(update) then
		return
	end
	local bufnr, cursor = update.buf, update.cursor
	local line, col = cursor[1] - 1, cursor[2]

	local params_with_diag = function(client, buf)
		local position = vim.pos.cursor(buf, cursor):to_lsp(client.offset_encoding)
		local params = {
			textDocument = lsp.util.make_text_document_params(buf),
			range = { start = position, ["end"] = position },
		}

		local ns_id = lsp.diagnostic.get_namespace(client.id)
		local diagnostics = vim.diagnostic.get(buf, { namespace = ns_id })
		client:_provider_foreach("textDocument/diagnostic", function(cap)
			local namespace = lsp.diagnostic.get_namespace(client.id, true, cap.identifier)
			vim.list_extend(diagnostics, vim.diagnostic.get(buf, { namespace = namespace }))
		end)
		diagnostics = filter_diagnostic_at_cursor(diagnostics, line, col)

		local extra_param = {
			context = {
				diagnostics = lsp.diagnostic.from(diagnostics),
				triggerKind = lsp.protocol.CodeActionTriggerKind.Automatic,
			},
		}
		return vim.tbl_extend("force", params, extra_param)
	end

	local has_actions = false
	lsp.buf_request(bufnr, code_action_method, params_with_diag, function(_, res, _)
		if not is_current(update) then
			return
		end
		if res and #res > 0 then
			has_actions = true
			update_extmark(bufnr, line)
		elseif not has_actions then
			update_extmark(bufnr)
		end
	end, function() end)
end

local debounced_render = utils.debounce(debounce_ms, render)
local function update(bufnr)
	if api.nvim_get_current_buf() ~= bufnr then
		return
	end
	update_extmark(latest_updated_bufnr)
	local win = api.nvim_get_current_win()
	pending_update = {
		buf = bufnr,
		win = win,
		cursor = api.nvim_win_get_cursor(win),
		tick = api.nvim_buf_get_changedtick(bufnr),
	}
	debounced_render(pending_update)
end

local buf_group_name_fn = function(bufnr)
	return lb_name .. tostring(bufnr)
end

---@param client vim.lsp.Client
---@param bufnr integer
M.on_attach = function(client, bufnr)
	if not client or not client:supports_method(code_action_method, bufnr) then
		return true
	end

	local buf_group_name = buf_group_name_fn(bufnr)
	local lb_buf_group = api.nvim_create_augroup(buf_group_name, { clear = true })
	api.nvim_create_autocmd({ "CursorHold" }, {
		group = lb_buf_group,
		desc = "Update lightbulb when holding the cursor(only execute once when attach)",
		buffer = bufnr,
		callback = function()
			update(bufnr)
		end,
		once = true,
	})

	api.nvim_create_autocmd("CmdAtom", {
		group = lb_buf_group,
		desc = "Update lightbulb on user cursor actions (typed motion/jump; insert end)",
		callback = function(ev)
			if ev.buf ~= bufnr or api.nvim_get_current_buf() ~= bufnr then
				return
			end
			local type = ev.data.type
			if type == "motion" or type == "jump" or type == "insert" then
				update(bufnr)
			end
		end,
	})

	api.nvim_create_autocmd({ "InsertEnter", "BufLeave" }, {
		group = lb_buf_group,
		desc = "Update lightbulb when entering insert mode or leaving the buffer",
		buffer = bufnr,
		callback = function()
			clear_update(bufnr)
		end,
	})
end

api.nvim_create_autocmd("LspDetach", {
	group = api.nvim_create_augroup(lb_name .. "_detach", { clear = true }),
	desc = "Detach code action lightbulb",
	callback = function(args)
		local buf = args.buf
		local remaining = vim.tbl_filter(function(c)
			return c.id ~= args.data.client_id and c:supports_method(code_action_method, buf)
		end, lsp.get_clients({ bufnr = buf }))
		if #remaining == 0 then
			clear_update(buf)
			pcall(api.nvim_del_augroup_by_name, buf_group_name_fn(buf))
		end
	end,
})

return M
