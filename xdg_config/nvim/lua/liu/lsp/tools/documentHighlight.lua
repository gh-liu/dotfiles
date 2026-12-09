local api, lsp = vim.api, vim.lsp
local method = "textDocument/documentHighlight"
local ns = api.nvim_create_namespace("nvim.lsp.references")

local function get_targets()
	local cursor = api.nvim_win_get_cursor(0)
	local current, targets = nil, {}
	for _, m in ipairs(api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
		local from, to = { m[2] + 1, m[3] }, { m[4].end_row + 1, m[4].end_col }
		-- Marks with the same start are adjacent, even if their ranges differ.
		local previous = targets[#targets]
		if not previous or previous[1] ~= from[1] or previous[2] ~= from[2] then
			targets[#targets + 1] = from
		end
		if
			cursor[1] >= from[1]
			and cursor[1] <= to[1]
			and (cursor[1] > from[1] or cursor[2] >= from[2])
			and (cursor[1] < to[1] or cursor[2] < to[2])
		then
			current = #targets
		end
	end
	return targets, current
end

local function jump(count)
	local targets, idx = get_targets()
	if not idx then
		return
	end
	idx = (idx + count - 1) % #targets + 1
	vim.cmd.normal({ "m`", bang = true })
	api.nvim_win_set_cursor(0, targets[idx])
	vim.notify(("Reference [%d/%d]"):format(idx, #targets), vim.log.levels.INFO)
	vim.cmd.normal({ "zv", bang = true })
end

local tracker = require("liu.utils").lsp_cursor_tracker({
	method = method,
	group_prefix = "liu/lsp_doc_hi",
	debounce_ms = 200,
	check_enabled = true,
	atoms = { motion = true, jump = true, visual = true, insert = true },
	on_clear = lsp.util.buf_clear_references,
	should_update = function()
		return select(2, get_targets()) == nil
	end,
	on_request = function(update, is_current)
		lsp.buf_request(update.buf, method, function(client)
			return {
				textDocument = lsp.util.make_text_document_params(update.buf),
				position = vim.pos.cursor(update.buf, update.cursor):to_lsp(client.offset_encoding),
			}
		end, function(_, result, ctx)
			if not is_current(update) or not result then
				return
			end
			local client = lsp.get_client_by_id(ctx.client_id)
			if client and client.attached_buffers[update.buf] then
				lsp.util.buf_highlight_references(update.buf, result, client.offset_encoding)
			end
		end, function() end)
	end,
	on_attach_extra = function(group, buf, self)
		api.nvim_create_autocmd("ModeChanged", {
			group = group,
			buf = buf,
			callback = function()
				local m = api.nvim_get_mode().mode:sub(1, 1)
				if m == "i" or m == "R" then
					self.clear(buf)
				end
			end,
		})
		vim.keymap.set("n", "]w", function()
			jump(vim.v.count1)
		end, { buf = buf })
		vim.keymap.set("n", "[w", function()
			jump(-vim.v.count1)
		end, { buf = buf })
	end,
})

return { on_attach = tracker.on_attach }
