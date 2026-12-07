-- CmdAtom-driven enhancements (see |CmdAtom| and |repeat.txt|):
--   1. Operator-pending "." repeats the last recorded motion (d., y., c.).
--   2. Briefly highlights lines/chars changed by undo/redo (u, U, <C-r>, g-/g+, :undo/:redo).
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

vim.keymap.set("o", ".", function()
	if not motion or motion.keys == "" or (not motion.keys and (not motion.lhs or motion.lhs == "")) then
		return "<Esc>"
	elseif motion.keys then
		return motion.keys
	end
	api.nvim_feedkeys(motion.lhs, "mi", false)
	return ""
end, { expr = true, desc = "Repeat last motion" })

-- 2. Highlight lines/chars changed by undo/redo (`u`, `U`, `<C-r>`, `g-`, `g+`, :undo/:redo/:earlier/:later).
local undo_ns = api.nvim_create_namespace("liu/undo_diff")
local undo_changes = {} -- buf -> reusable { start_row, start_col, end_row, end_col, dir }

local function attach_undo_tracker(buf)
	if
		undo_changes[buf]
		or not api.nvim_buf_is_loaded(buf)
		or vim.bo[buf].buftype ~= ""
		or not vim.bo[buf].modifiable
	then
		return
	end
	local rec = { 0, 0, 0, 0, nil }
	local ok, attached = pcall(api.nvim_buf_attach, buf, false, {
		on_bytes = function(_, _, _, start_row, start_col, _, old_end_row, old_end_col, _, new_end_row, new_end_col)
			if old_end_row == 0 and new_end_row == 0 then
				local len = math.max(old_end_col, new_end_col, 1)
				rec[1], rec[2], rec[3], rec[4] = start_row, start_col, start_row, start_col + len
				rec[5] = old_end_col < new_end_col and "add" or (old_end_col > new_end_col and "del" or "chg")
			else
				rec[1], rec[2], rec[3], rec[4] = start_row, 0, start_row + math.max(new_end_row, 1), 0
				rec[5] = new_end_row > old_end_row and "add" or (old_end_row > new_end_row and "del" or "chg")
			end
		end,
		on_detach = function(_, b)
			undo_changes[b] = nil
		end,
	})
	if ok and attached then
		undo_changes[buf] = rec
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

local function highlight_undo(buf)
	local r = undo_changes[buf]
	if not r or not r[5] or not api.nvim_buf_is_valid(buf) then
		return
	end
	local dir = r[5]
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
end

-- Single CmdAtom dispatcher for motion tracking and undo/redo highlighting.
api.nvim_create_autocmd("CmdAtom", {
	group = aug,
	callback = function(ev)
		local atom = ev.data
		if atom.type == "motion" or atom.type == "mapping" then
			remember_motion(atom)
		end
		if is_undo_atom(atom) then
			highlight_undo(ev.buf)
		end
	end,
})
