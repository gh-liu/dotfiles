--- VSCode-like code-action lightbulb in the sign column.
local api, lsp = vim.api, vim.lsp
local method = lsp.protocol.Methods.textDocument_codeAction
local ns = api.nvim_create_namespace("liu/lsp_lightbulb")
local latest_buf

local function update_extmark(buf, line)
	if not buf or not api.nvim_buf_is_valid(buf) then
		return
	end
	api.nvim_buf_clear_namespace(buf, ns, 0, -1)
	if line then
		pcall(api.nvim_buf_set_extmark, buf, ns, line, -1, {
			sign_text = "💡",
			priority = 20,
			sign_hl_group = "DiagnosticSignHint",
		})
		latest_buf = buf
	end
end

local function diag_at_cursor(diagnostics, line, col)
	return vim.tbl_filter(function(d)
		local el, ec = d.end_lnum or d.lnum, d.end_col or d.col
		return line >= d.lnum and line <= el and (line ~= d.lnum or col >= d.col) and (line ~= el or col <= ec)
	end, diagnostics)
end

local tracker = require("liu.utils").lsp_cursor_tracker({
	method = method,
	group_prefix = "liu/lsp_lightbulb",
	debounce_ms = 500,
	atoms = { motion = true, jump = true, insert = true },
	on_clear = update_extmark,
	on_before_update = function()
		update_extmark(latest_buf)
	end,
	on_request = function(update, is_current)
		local buf, line, col = update.buf, update.cursor[1] - 1, update.cursor[2]
		local has_actions = false
		lsp.buf_request(buf, method, function(client, b)
			local pos = vim.pos.cursor(b, update.cursor):to_lsp(client.offset_encoding)
			local diags = vim.diagnostic.get(b, { namespace = lsp.diagnostic.get_namespace(client.id) })
			if type(client._provider_foreach) == "function" then
				client:_provider_foreach("textDocument/diagnostic", function(cap)
					vim.list_extend(
						diags,
						vim.diagnostic.get(b, { namespace = lsp.diagnostic.get_namespace(client.id, true, cap.identifier) })
					)
				end)
			end
			return {
				textDocument = lsp.util.make_text_document_params(b),
				range = { start = pos, ["end"] = pos },
				context = {
					diagnostics = lsp.diagnostic.from(diag_at_cursor(diags, line, col)),
					triggerKind = lsp.protocol.CodeActionTriggerKind.Automatic,
				},
			}
		end, function(_, res)
			if not is_current(update) then
				return
			end
			if res and #res > 0 then
				has_actions = true
				update_extmark(buf, line)
			elseif not has_actions then
				update_extmark(buf)
			end
		end, function() end)
	end,
	on_attach_extra = function(group, buf, self)
		api.nvim_create_autocmd("CursorHold", {
			group = group,
			buf = buf,
			once = true,
			callback = function()
				self.update(buf)
			end,
		})
		api.nvim_create_autocmd("InsertEnter", {
			group = group,
			buf = buf,
			callback = function()
				self.clear(buf)
			end,
		})
	end,
})

return { on_attach = tracker.on_attach }
