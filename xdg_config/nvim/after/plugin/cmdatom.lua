-- CmdAtom-driven enhancements. See |CmdAtom| and |repeat.txt|.
local api = vim.api
local aug = api.nvim_create_augroup("liu/cmdatom", { clear = true })

-- 1. "." in operator-pending mode repeats the last motion (`d.`, `y.`, `c.`).
local motion
local function remember_motion(atom)
	if atom.changed then
		return
	elseif atom.type == "motion" then
		motion = atom
	elseif atom.type == "mapping" then
		for _, step in ipairs(atom.atoms or {}) do
			remember_motion(step)
		end
	end
end
api.nvim_create_autocmd("CmdAtom", {
	group = aug,
	pattern = { "motion", "mapping" },
	callback = function(ev)
		remember_motion(ev.data)
	end,
})
vim.keymap.set("o", ".", function()
	if not motion or motion.keys == "" or (not motion.keys and (not motion.lhs or motion.lhs == "")) then
		return "<Esc>"
	elseif motion.keys then
		return motion.keys
	end
	api.nvim_feedkeys(motion.lhs, "mi", false)
	return ""
end, { expr = true })

-- 2. Highlight lines/chars changed by undo/redo (`u`, `<C-r>`, `g-`, `g+`, :undo/:redo/:earlier/:later).
local undo_ns = api.nvim_create_namespace("liu/undo_diff")
local undo_attached = {}
local undo_last_change = {}

local function attach_undo_tracker(buf)
	if
		undo_attached[buf]
		or not api.nvim_buf_is_loaded(buf)
		or vim.bo[buf].buftype ~= ""
		or not vim.bo[buf].modifiable
	then
		return
	end
	local ok, attached = pcall(api.nvim_buf_attach, buf, false, {
		on_bytes = function(_, b, _, start_row, start_col, _, old_end_row, old_end_col, _, new_end_row, new_end_col)
			if old_end_row == 0 and new_end_row == 0 then
				local len = math.max(old_end_col, new_end_col, 1)
				local dir = old_end_col < new_end_col and "add" or (old_end_col > new_end_col and "del" or "chg")
				undo_last_change[b] = { start_row, start_col, start_row, start_col + len, dir }
			else
				local dir = new_end_row > old_end_row and "add" or (old_end_row > new_end_row and "del" or "chg")
				local change_end = start_row + math.max(new_end_row, 1)
				undo_last_change[b] = { start_row, 0, change_end, 0, dir }
			end
		end,
		on_detach = function(_, b)
			undo_attached[b] = nil
			undo_last_change[b] = nil
		end,
	})
	if ok and attached then
		undo_attached[buf] = true
	end
end

api.nvim_create_autocmd({ "BufEnter", "BufNewFile", "BufReadPost" }, {
	group = aug,
	callback = function(ev)
		attach_undo_tracker(ev.buf)
	end,
})
api.nvim_create_autocmd("VimEnter", {
	group = aug,
	once = true,
	callback = function()
		for _, buf in ipairs(api.nvim_list_bufs()) do
			attach_undo_tracker(buf)
		end
	end,
})

local undo_normal_cmds = { u = true, U = true, ["<C-R>"] = true, ["g-"] = true, ["g+"] = true }
local undo_excmds = { undo = true, redo = true, earlier = true, later = true }
local function is_undo_atom(d)
	if not d.changed then
		return false
	elseif d.type == "normal" then
		return undo_normal_cmds[d.cmd] == true
	elseif d.type == "excmd" then
		local ok, cmd = pcall(api.nvim_parse_cmd, d.text or "", {})
		return ok and undo_excmds[cmd.cmd] == true
	end
	return false
end

api.nvim_create_autocmd("CmdAtom", {
	group = aug,
	callback = function(ev)
		if not is_undo_atom(ev.data) then
			return
		end
		local buf = ev.buf
		local r = undo_last_change[buf]
		if not r or not api.nvim_buf_is_valid(buf) then
			return
		end
		local dir = r[5] or "chg"
		if r[1] == r[3] and dir ~= "del" then
			vim.hl.range(buf, undo_ns, dir == "add" and "DiffAdd" or "DiffChange", { r[1], r[2] }, { r[3], r[4] }, {
				regtype = "v",
				timeout = vim.o.timeoutlen,
			})
		elseif dir == "del" then
			local row = math.min(r[1], math.max(0, api.nvim_buf_line_count(buf) - 1))
			vim.hl.range(buf, undo_ns, "DiffDelete", { row, 0 }, { row, vim.v.maxcol }, {
				regtype = "V",
				timeout = vim.o.timeoutlen,
			})
		else
			local hl = dir == "add" and "DiffAdd" or "DiffChange"
			local end_row = math.min(math.max(r[3] - 1, r[1]), api.nvim_buf_line_count(buf) - 1)
			vim.hl.range(buf, undo_ns, hl, { r[1], 0 }, { end_row, vim.v.maxcol }, {
				regtype = "V",
				timeout = vim.o.timeoutlen,
			})
		end
	end,
})

-- 3. Retrospective macro: [count]<leader>@ drafts last [count] actions in cmdwin; <leader>@ replays.
local atom_ring = {}
local macro_lhs = vim.keycode("<leader>@")
api.nvim_create_autocmd("CmdAtom", {
	group = aug,
	callback = function(ev)
		local atom = ev.data
		local lhs = atom.lhs or ""
		if
			atom.keys == ""
			or (atom.keys == nil and lhs == "")
			or lhs:gsub("^%d+", "") == macro_lhs
			or not api.nvim_buf_is_valid(ev.buf)
			or vim.fn.getcmdwintype() ~= ""
			or (atom.type == "excmd" and (atom.text or ""):match("^lua%s+vim%.g%.atom_macro%s*="))
		then
			return
		end
		atom_ring[#atom_ring + 1] = atom
		if #atom_ring > 20 then
			table.remove(atom_ring, 1)
		end
	end,
})
vim.keymap.set("n", "<leader>@", function()
	local count = vim.v.count
	vim.schedule(function()
		if count == 0 then
			if not vim.g.atom_macro then
				return vim.notify("No saved atom macro")
			end
			for _, step in ipairs(vim.g.atom_macro) do
				api.nvim_feedkeys(vim.keycode(step.keys or step.lhs), step.keys and "n" or "m", false)
			end
			return
		elseif #atom_ring == 0 then
			return vim.notify("No recorded actions")
		end
		local parts = {}
		for i = math.max(1, #atom_ring - count + 1), #atom_ring do
			local atom = atom_ring[i]
			parts[#parts + 1] = ("{%s=%q},"):format(atom.keys and "keys" or "lhs", vim.fn.keytrans(atom.keys or atom.lhs))
		end
		api.nvim_feedkeys((":lua vim.g.atom_macro = { %s }"):format(table.concat(parts, " ")) .. vim.keycode("<C-f>"), "n", false)
	end)
end, { desc = "Replay atom macro; use a count to edit recent actions" })
