-- Project pickers, keymaps, and persistent query history.
local pick = require("mini.pick")
local extra = require("mini.extra")
local history = require("liu.picker_history")

history.setup()

pick.registry.liu_grep_word = function()
	local word = vim.fn.expand("<cword>")
	if word == "" then
		return
	end
	local case = vim.o.ignorecase and (vim.o.smartcase and "--smart-case" or "--ignore-case") or "--case-sensitive"
	return pick.builtin.cli({
		command = {
			"rg",
			"--column",
			"--line-number",
			"--no-heading",
			"--color=never",
			"--field-match-separator",
			"\\x00",
			"-wF",
			case,
			"--",
			word,
		},
	}, history.with_history("grep_word", { source = { name = "Grep word: " .. word } }))
end

pick.registry.liu_registers = function()
	local item = extra.pickers.registers(
		nil,
		history.with_history("registers", {
			source = { choose = function() end },
		})
	)
	if not item then
		return
	end
	if not vim.bo.modifiable then
		vim.notify("Cannot paste register into non-modifiable buffer", vim.log.levels.WARN)
		return
	end
	local reg = item.regname
	if reg == "=" and item.regcontents == "" then
		return
	end
	local ok, lines = pcall(vim.fn.getreg, reg, reg ~= "=", true)
	if not ok then
		vim.notify(("Failed to read register %s: %s"):format(reg, lines), vim.log.levels.WARN)
		return
	end
	if #lines > 0 then
		vim.api.nvim_put(lines, vim.fn.getregtype(reg), true, true)
	end
end

pick.registry.liu_recent = function()
	return extra.pickers.oldfiles({ current_dir = true, preserve_order = true }, history.with_history("recent"))
end

local function workspace_symbols()
	local buf = vim.api.nvim_get_current_buf()
	local method = "workspace/symbol"
	if #vim.lsp.get_clients({ bufnr = buf, method = method }) == 0 then
		vim.notify("No LSP client supports workspace symbols", vim.log.levels.WARN)
		return
	end
	local cancel
	local function cancel_request()
		if cancel then
			cancel()
			cancel = nil
		end
	end
	local item = pick.start(history.with_history("workspace_symbols", {
		source = {
			name = "Workspace symbols",
			items = {},
			match = function()
				cancel_request()
				local query = table.concat(pick.get_picker_query())
				local tick = pick.get_querytick()
				if query ~= "" then
					-- A late response must not replace the next query or reopen a closed picker.
					cancel = vim.lsp.buf_request_all(buf, method, { query = query }, function(results)
						if not pick.is_picker_active() or pick.get_querytick() ~= tick then
							return
						end
						cancel = nil
						local items = {}
						for id, response in pairs(results) do
							if response.err then
								vim.schedule(function()
									vim.notify(
										response.err.message or vim.inspect(response.err),
										vim.log.levels.ERROR
									)
								end)
							end
							local client = vim.lsp.get_client_by_id(id)
							if client and response.result then
								vim.list_extend(
									items,
									vim.lsp.util.symbols_to_items(response.result, buf, client.offset_encoding)
								)
							end
						end
						for _, entry in ipairs(items) do
							entry.path = entry.filename
							if entry.filename then
								local rel = vim.fn.fnamemodify(entry.filename, ":.")
								entry.text = string.format("%s│%d│ %s", rel, entry.lnum or 1, entry.text or "")
							end
						end
						pick.set_picker_items(items, { do_match = false, querytick = tick })
					end)
				end
				return {}
			end,
		},
	}))
	cancel_request()
	return item
end

local function document_symbols()
	extra.pickers.lsp({ scope = "document_symbol" }, history.with_history("document_symbols"))
end

local function diagnostics()
	local all = vim.v.count > 0
	extra.pickers.diagnostic(
		{ scope = all and "all" or "current" },
		history.with_history(all and "diagnostics" or "diagnostics_buffer")
	)
end

local function builtin(name, opts)
	return function()
		pick.builtin[name](opts, history.with_history(name))
	end
end

local maps = {
	{
		"m",
		function()
			extra.pickers.marks(nil, history.with_history("marks"))
		end,
		"Marks",
	},
	{ "b", builtin("buffers"), "Buffers" },
	{ "h", builtin("help"), "Help tags" },
	{ "r", pick.registry.liu_registers, "Paste register" },
	{ "f", builtin("files"), "Files" },
	{ "g", builtin("grep_live", { tool = "rg" }), "Live grep" },
	{ "w", pick.registry.liu_grep_word, "Grep word under cursor" },
	{ "o", pick.registry.liu_recent, "Recent files in current directory" },
	{ "d", diagnostics, "Diagnostics (count: all buffers)" },
	{
		"s",
		function()
			if vim.v.count > 0 then
				workspace_symbols()
			else
				document_symbols()
			end
		end,
		"Document symbols (count: workspace)",
	},
	{ "O", document_symbols, "Document symbols" },
}
for _, mapping in ipairs(maps) do
	vim.keymap.set("n", "<leader>s" .. mapping[1], mapping[2], { desc = mapping[3] })
end

vim.ui.select = function(items, opts, on_choice)
	return pick.ui_select(items, opts or {}, function(choice, index)
		on_choice(choice, index)
	end, history.with_history("ui_select"))
end
