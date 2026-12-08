-- Shared utility functions.
local api = vim.api

--- Creates a debounced function that delays execution until after `ms` ms.
---@param ms number
---@param fn function
---@return function
local function debounce(ms, fn)
	local timer = vim.uv.new_timer()
	local gen = 0
	return function(...)
		if not timer or timer:is_closing() then
			return
		end
		local argc, argv = select("#", ...), { ... }
		gen = gen + 1
		local call_gen = gen
		timer:stop()
		timer:start(ms, 0, function()
			if call_gen ~= gen then
				return
			end
			timer:stop()
			vim.schedule(function()
				if call_gen == gen then
					fn(unpack(argv, 1, argc))
				end
			end)
		end)
	end
end

--- Builds a CmdAtom-driven, debounced, stale-safe LSP cursor feedback tool.
local function lsp_cursor_tracker(opts)
	local pending

	local function has_client(buf, exclude_id)
		for _, c in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
			if c.id ~= exclude_id and c:supports_method(opts.method, buf) then
				return true
			end
		end
		return false
	end

	local function is_current(update)
		return pending == update
			and api.nvim_get_current_win() == update.win
			and api.nvim_get_current_buf() == update.buf
			and api.nvim_buf_get_changedtick(update.buf) == update.tick
			and vim.deep_equal(api.nvim_win_get_cursor(update.win), update.cursor)
	end

	local debounced = debounce(opts.debounce_ms, function(update)
		if is_current(update) and (not opts.check_enabled or has_client(update.buf)) then
			opts.on_request(update, is_current)
		end
	end)

	local tracker = {}
	function tracker.clear(buf)
		if pending and pending.buf == buf then
			pending = nil
		end
		opts.on_clear(buf)
	end

	function tracker.update(buf)
		if api.nvim_get_current_buf() ~= buf then
			return
		end
		if opts.on_before_update then
			opts.on_before_update(buf)
		else
			tracker.clear(buf)
		end
		local win = api.nvim_get_current_win()
		pending = {
			buf = buf,
			win = win,
			cursor = api.nvim_win_get_cursor(win),
			tick = api.nvim_buf_get_changedtick(buf),
		}
		debounced(pending)
	end

	function tracker.on_attach(client, buf)
		if not client or not client:supports_method(opts.method, buf) then
			return
		end
		local group_name = opts.group_prefix .. buf
		local group = api.nvim_create_augroup(group_name, { clear = true })

		api.nvim_create_autocmd("CmdAtom", {
			group = group,
			callback = function(ev)
				if ev.buf ~= buf or api.nvim_get_current_buf() ~= buf or not opts.atoms[ev.data.type] then
					return
				end
				if opts.check_enabled and not has_client(buf) then
					return tracker.clear(buf)
				end
				if not opts.should_update or opts.should_update(buf) then
					tracker.update(buf)
				end
			end,
		})
		api.nvim_create_autocmd("BufLeave", {
			group = group,
			buffer = buf,
			callback = function()
				tracker.clear(buf)
			end,
		})
		api.nvim_create_autocmd("LspDetach", {
			group = group,
			callback = function(ev)
				if ev.buf == buf and not has_client(buf, ev.data.client_id) then
					tracker.clear(buf)
					pcall(api.nvim_del_augroup_by_name, group_name)
				end
			end,
		})
		if opts.on_attach_extra then
			opts.on_attach_extra(group, buf, tracker)
		end
	end

	return tracker
end

return {
	debounce = debounce,
	lsp_cursor_tracker = lsp_cursor_tracker,
}
