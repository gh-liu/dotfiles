-- Shared utility functions.

--- Creates a debounced function that delays execution until after `ms` ms
--- have elapsed since the last invocation.
---@param ms number
---@param fn function
---@param opts? { cleanup?: boolean }
---@return function|(function, function)
local function debounce(ms, fn, opts)
	local timer = vim.uv.new_timer()
	local gen = 0
	local closed = false

	local function debounced(...)
		if closed or not timer or timer:is_closing() then
			return
		end
		local argc = select("#", ...)
		local argv = { ... }
		gen = gen + 1
		local call_gen = gen
		timer:stop()
		timer:start(ms, 0, function()
			if closed or call_gen ~= gen then
				return
			end
			timer:stop()
			vim.schedule(function()
				if not closed and call_gen == gen then
					fn(unpack(argv, 1, argc))
				end
			end)
		end)
	end

	if opts and opts.cleanup then
		return debounced, function()
			closed = true
			gen = gen + 1
			if timer and not timer:is_closing() then
				timer:stop()
				timer:close()
			end
		end
	end
	return debounced
end

return {
	debounce = debounce,
}
