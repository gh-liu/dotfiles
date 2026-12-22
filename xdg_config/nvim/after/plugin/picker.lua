-- Native floating picker core and project sources.
--
-- Public API:
--   _G._my_picker.open(opts)
--   _G._my_picker.select(items, opts, on_choice)
--   _G._my_picker.close()
--   _G._my_picker.is_active()
--
-- Source contract:
--   source.items (table | fun(filter): table) or source.search(filter, done) -> abort?
--   source.show(item, width?) -> { { text, hl_group? }, ... } (optional rich row chunks)
--   source.format_item(item) -> string (optional plain text / match ordinal)
--   source.choose(item, ctx) / source.preview(buf, item, ctx) (optional)
--   source.allow_marked = true (opt-in to <M-CR> quickfix export)
--
-- DDD architecture (single-file bounded contexts):
--   Part 1 — Picker Core
--     1. Matcher (Domain Service)        Pure fuzzy filtering & UTF-8 highlight spans
--     2. HistoryRepo (Repository)        Persistent per-source JSONL query history
--     3. View (UI Adapter)               Real input/results/preview floats & rendering
--     4. Session (Aggregate Root)        Query generation, selection, marks & finish
--     5. Application Service             Input bindings, open/select/close, _G._my_picker
--   Part 2 — Sources & Editor Integration
--     6. EditorActions (ACL)             File/buffer jumping, previews, quickfix export
--     7. ItemPresenters                  Rich highlighted rows (icons, dir/file, line)
--     8. Builtin Sources & Mappings      files, grep, buffers, help, oldfiles, marks, registers

if vim.g.loaded_picker ~= nil then
	return
end
vim.g.loaded_picker = true

local api = vim.api
local picker_display_limit = 2000

local function setup_highlights()
	api.nvim_set_hl(0, "PickerCurrent", { link = "PmenuSel", default = true })
	api.nvim_set_hl(0, "PickerMark", { link = "DiagnosticWarn", default = true })
	api.nvim_set_hl(0, "PickerMatch", { link = "PmenuMatch", default = true })
	api.nvim_set_hl(0, "PickerPreviewLine", { link = "Visual", default = true })
	api.nvim_set_hl(0, "PickerPrompt", { link = "Title", default = true })
	api.nvim_set_hl(0, "PickerIcon", { link = "Directory", default = true })
	api.nvim_set_hl(0, "PickerDir", { link = "Comment", default = true })
	api.nvim_set_hl(0, "PickerFile", { link = "Identifier", default = true })
	api.nvim_set_hl(0, "PickerPath", { link = "Directory", default = true })
	api.nvim_set_hl(0, "PickerLine", { link = "LineNr", default = true })
	api.nvim_set_hl(0, "PickerLabel", { link = "Special", default = true })
end

setup_highlights()
vim.api.nvim_create_autocmd("ColorScheme", {
	group = vim.api.nvim_create_augroup("picker/highlights", { clear = true }),
	callback = setup_highlights,
})

-- ============================================================================
-- Part 1: Picker Core
-- ============================================================================

local ns_results = api.nvim_create_namespace("picker/results")
local ns_preview = api.nvim_create_namespace("picker/preview")

local function sanitize_line(text)
	return tostring(text or ""):gsub("%z", "│"):gsub("[\r\n]+", " "):gsub("\t", " ")
end

local function display_width(text)
	return vim.fn.strdisplaywidth(text or "")
end

local function prefix_to_width(text, width)
	text = sanitize_line(text)
	if width <= 0 then
		return ""
	end
	if display_width(text) <= width then
		return text
	end
	local chars = vim.fn.strchars(text)
	for count = chars, 1, -1 do
		local prefix = vim.fn.strcharpart(text, 0, count, true)
		if display_width(prefix) <= width then
			return prefix
		end
	end
	return ""
end

local function suffix_to_width(text, width)
	text = sanitize_line(text)
	if width <= 0 then
		return ""
	end
	if display_width(text) <= width then
		return text
	end
	local chars = vim.fn.strchars(text)
	for count = chars, 1, -1 do
		local suffix = vim.fn.strcharpart(text, chars - count, count, true)
		if display_width(suffix) <= width then
			return suffix
		end
	end
	return ""
end

-- Filename-bearing entries keep the basename. When the full path does not fit,
-- shorten directory components with pathshorten(..., 2) before cutting further.
local function fit_path(path, width)
	path = sanitize_line(path)
	if width <= 0 then
		return ""
	end
	if display_width(path) <= width then
		return path
	end
	local shortened = vim.fn.pathshorten(path, 2)
	if display_width(shortened) <= width then
		return shortened
	end
	local base = shortened:match("([^/\\]+)$") or shortened
	local ellipsis = "…"
	local ell_w = display_width(ellipsis)
	if display_width(base) >= width then
		return suffix_to_width(base, width)
	end
	local budget = width - display_width(base) - ell_w
	if budget <= 0 then
		return ellipsis .. suffix_to_width(base, math.max(0, width - ell_w))
	end
	local dir = shortened:sub(1, #shortened - #base)
	return ellipsis .. suffix_to_width(dir, budget) .. base
end

local function fit_text(text, width)
	text = sanitize_line(text)
	if not width or display_width(text) <= width then
		return text
	end
	local ellipsis = "…"
	local ell_w = display_width(ellipsis)
	if width <= ell_w then
		return prefix_to_width(text, width)
	end
	return prefix_to_width(text, width - ell_w) .. ellipsis
end

-- ----------------------------------------------------------------------------
-- 1. Matcher (Domain Service)
-- ----------------------------------------------------------------------------

local Matcher = {}

--- Plain text used for fuzzy matching (never polluted by decorative icons).
function Matcher.ordinal(source, item)
	if source.format_item then
		local ok, text = pcall(source.format_item, item)
		if ok and text ~= nil then
			return sanitize_line(text)
		end
	end
	if type(item) == "table" then
		return sanitize_line(item.ordinal or item.text or item.path or "")
	end
	return sanitize_line(item)
end

--- Rich highlight chunks for display: { { text, hl_group? }, ... }.
function Matcher.present(source, item, width)
	if type(source.show) == "function" then
		local ok, chunks = pcall(source.show, item, width)
		if ok and type(chunks) == "table" and vim.islist(chunks) then
			local out = {}
			for _, chunk in ipairs(chunks) do
				if type(chunk) == "table" and chunk[1] ~= nil then
					out[#out + 1] = { sanitize_line(chunk[1]), chunk[2] }
				end
			end
			if #out > 0 then
				return out
			end
		end
	end
	return { { fit_text(Matcher.ordinal(source, item), width) } }
end

--- Return 1-based matched indices into `stritems` using Neovim native matchfuzzy.
function Matcher.match_indices(stritems, query, opts)
	local count = #stritems
	if count == 0 then
		return {}
	end
	if not query or query == "" then
		local all = {}
		for i = 1, count do
			all[i] = i
		end
		return all
	end

	local preserve_order = opts and opts.preserve_order or false
	local indexed = {}
	for i = 1, count do
		indexed[i] = { text = stritems[i], idx = i }
	end
	local matched = vim.fn.matchfuzzy(indexed, query, { key = "text", limit = count })
	local out = {}
	for i = 1, #matched do
		out[i] = matched[i].idx
	end
	if preserve_order then
		table.sort(out)
	end
	return out
end

--- Compute UTF-8 byte ranges `{ start_col, end_col }` for match highlighting.
function Matcher.highlight_spans(line, query)
	if not query or query == "" or line == "" then
		return nil
	end
	local ok, res = pcall(vim.fn.matchfuzzypos, { line }, query)
	if not ok or type(res) ~= "table" or type(res[2]) ~= "table" or type(res[2][1]) ~= "table" then
		return nil
	end
	local spans = {}
	for _, char_col in ipairs(res[2][1]) do
		local start_col = vim.fn.byteidx(line, char_col)
		local end_col = vim.fn.byteidx(line, char_col + 1)
		if start_col >= 0 then
			spans[#spans + 1] = { start_col, end_col >= 0 and end_col or #line }
		end
	end
	return spans
end

--- Build a static search function that caches source items and ordinals per session.
function Matcher.make_static_search(source)
	local raw_items = nil
	local ordinals = nil
	return function(filter, done)
		if raw_items == nil then
			local src_items = source.items
			raw_items = (type(src_items) == "function" and src_items(filter) or src_items) or {}
			ordinals = {}
			for i = 1, #raw_items do
				ordinals[i] = Matcher.ordinal(source, raw_items[i])
			end
		end
		local query = source.match_query and source.match_query(filter.query) or filter.query
		local inds = Matcher.match_indices(ordinals, query, { preserve_order = source.preserve_order })
		local matched = {}
		for i = 1, #inds do
			matched[i] = raw_items[inds[i]]
		end
		done(matched)
		return nil
	end
end

-- ----------------------------------------------------------------------------
-- 2. HistoryRepo (Repository)
-- ----------------------------------------------------------------------------

local HistoryRepo = {
	limit = 1000,
	cache = {},
}

function HistoryRepo.dir()
	return vim.fn.stdpath("state") .. "/picker-history"
end

function HistoryRepo.path(id)
	return HistoryRepo.dir() .. "/" .. id .. ".jsonl"
end

function HistoryRepo.warn(id, message)
	vim.schedule(function()
		vim.notify(("Picker history (%s): %s"):format(id, message), vim.log.levels.WARN)
	end)
end

function HistoryRepo.decode_line(line)
	local ok, decoded = pcall(vim.json.decode, line)
	if not ok then
		return nil
	end
	if type(decoded) == "string" and decoded ~= "" then
		return decoded
	end
	if vim.islist(decoded) and #decoded > 0 then
		for i = 1, #decoded do
			if type(decoded[i]) ~= "string" then
				return nil
			end
		end
		local joined = table.concat(decoded)
		if joined ~= "" then
			return joined
		end
	end
	return nil
end

function HistoryRepo.load(id)
	local path = HistoryRepo.path(id)
	if HistoryRepo.cache[path] then
		return HistoryRepo.cache[path]
	end
	local queries = {}
	HistoryRepo.cache[path] = queries
	local stat, _, code = vim.uv.fs_stat(path)
	if not stat and code == "ENOENT" then
		return queries
	end
	local ok, lines = pcall(vim.fn.readfile, path, "", -HistoryRepo.limit)
	if not ok then
		HistoryRepo.warn(id, tostring(lines))
		return queries
	end
	local invalid = false
	for _, line in ipairs(lines) do
		local query = HistoryRepo.decode_line(line)
		if query then
			if queries[#queries] ~= query then
				queries[#queries + 1] = query
			end
		else
			invalid = true
		end
	end
	if invalid then
		HistoryRepo.warn(id, "ignored invalid records")
	end
	return queries
end

function HistoryRepo.record(id, query)
	if not id or not query or query == "" then
		return
	end
	local queries = HistoryRepo.load(id)
	if queries[#queries] == query then
		return
	end
	queries[#queries + 1] = query
	if #queries > HistoryRepo.limit then
		table.remove(queries, 1)
	end

	local ok, mkdir_err = pcall(vim.fn.mkdir, HistoryRepo.dir(), "p", 448)
	if not ok then
		HistoryRepo.warn(id, tostring(mkdir_err))
		return
	end
	local fd, open_err = vim.uv.fs_open(HistoryRepo.path(id), "a", 384)
	if not fd then
		HistoryRepo.warn(id, open_err or "could not open history")
		return
	end
	-- Append a complete JSONL record compatible with existing char-array history files.
	local line = vim.json.encode(vim.fn.split(query, "\\zs")) .. "\n"
	local written, write_err = vim.uv.fs_write(fd, line, -1)
	local closed, close_err = vim.uv.fs_close(fd)
	if written ~= #line or not closed then
		HistoryRepo.warn(id, write_err or close_err or "incomplete history write")
	end
end

-- ----------------------------------------------------------------------------
-- 3. View (UI Adapter)
-- ----------------------------------------------------------------------------

local View = {}

function View.compute_layout(has_preview)
	local columns = math.max(vim.o.columns, 24)
	local avail_lines = math.max(vim.o.lines - vim.o.cmdheight, 10)
	local total_w = math.max(20, math.min(math.floor(columns * 0.94), 180))
	local total_h = math.max(7, math.min(math.floor(avail_lines * 0.84), 45))
	local body_h = math.max(3, total_h - 5)
	local left_col = math.max(0, math.floor((columns - total_w) / 2))
	local top_row = math.max(0, math.floor((avail_lines - total_h) / 2))

	local input_w = math.max(10, total_w - 2)
	local body_row = top_row + 3

	local show_preview = has_preview and total_w >= 60
	local results_w, preview_cfg
	if show_preview then
		results_w = math.max(10, math.floor((total_w - 4) * 0.5))
		local preview_w = math.max(10, total_w - 4 - results_w)
		preview_cfg = {
			relative = "editor",
			row = body_row,
			col = left_col + results_w + 2,
			width = preview_w,
			height = body_h,
			border = "single",
			title = " Preview ",
			title_pos = "left",
			style = "minimal",
			focusable = false,
			zindex = 50,
		}
	else
		results_w = input_w
	end

	local input_cfg = {
		relative = "editor",
		row = top_row,
		col = left_col,
		width = input_w,
		height = 1,
		border = "single",
		style = "minimal",
		zindex = 51,
	}

	local results_cfg = {
		relative = "editor",
		row = body_row,
		col = left_col,
		width = results_w,
		height = body_h,
		border = "single",
		style = "minimal",
		focusable = false,
		zindex = 50,
	}

	return input_cfg, results_cfg, preview_cfg
end

function View.configure_win(win, opts)
	local wo = vim.wo[win]
	wo.number = opts.number or false
	wo.relativenumber = false
	wo.signcolumn = "no"
	wo.foldcolumn = "0"
	wo.wrap = false
	wo.cursorline = false
	wo.spell = false
	wo.list = false
	wo.winfixbuf = true
	wo.winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,FloatTitle:FloatTitle,FloatFooter:FloatFooter"
	if opts.statuscolumn then
		wo.statuscolumn = opts.statuscolumn
	end
end

function View.create(title, has_preview, has_preview_fn)
	local input_buf = api.nvim_create_buf(false, true)
	vim.bo[input_buf].buftype = "nofile"
	vim.bo[input_buf].bufhidden = "wipe"
	vim.bo[input_buf].swapfile = false
	vim.bo[input_buf].buflisted = false
	vim.bo[input_buf].filetype = "picker_input"
	vim.b[input_buf].minipairs_disable = true
	vim.b[input_buf].minikeymap_disable = true
	vim.b[input_buf].completion = false

	local results_buf = api.nvim_create_buf(false, true)
	vim.bo[results_buf].buftype = "nofile"
	vim.bo[results_buf].bufhidden = "wipe"
	vim.bo[results_buf].swapfile = false
	vim.bo[results_buf].buflisted = false
	vim.bo[results_buf].filetype = "picker_results"
	vim.bo[results_buf].modifiable = false

	local preview_buf = nil
	if has_preview_fn then
		preview_buf = api.nvim_create_buf(false, true)
		vim.bo[preview_buf].buftype = "nofile"
		-- Keep preview buffer hidden when toggled off so <M-p> can reopen it.
		vim.bo[preview_buf].bufhidden = "hide"
		vim.bo[preview_buf].swapfile = false
		vim.bo[preview_buf].buflisted = false
		vim.bo[preview_buf].filetype = "picker_preview"
		vim.bo[preview_buf].modifiable = false
	end

	local input_cfg, results_cfg, preview_cfg = View.compute_layout(has_preview)
	input_cfg.title = " " .. title .. " "
	input_cfg.title_pos = "left"

	local results_win = api.nvim_open_win(results_buf, false, results_cfg)
	View.configure_win(results_win, {})

	local preview_win = nil
	if preview_buf and preview_cfg then
		preview_win = api.nvim_open_win(preview_buf, false, preview_cfg)
		View.configure_win(preview_win, { number = true })
	end

	local input_win = api.nvim_open_win(input_buf, true, input_cfg)
	View.configure_win(input_win, { statuscolumn = "%#PickerPrompt#> %*" })

	return {
		input_buf = input_buf,
		input_win = input_win,
		results_buf = results_buf,
		results_win = results_win,
		preview_buf = preview_buf,
		preview_win = preview_win,
	}
end

function View.close_win(win)
	if win and api.nvim_win_is_valid(win) then
		pcall(api.nvim_win_close, win, true)
	end
end

function View.delete_buf(buf)
	if buf and api.nvim_buf_is_valid(buf) then
		pcall(api.nvim_buf_delete, buf, { force = true })
	end
end

function View.destroy(view)
	-- Close each handle explicitly; never use ipairs on a list with optional nils.
	View.close_win(view.preview_win)
	View.close_win(view.results_win)
	View.close_win(view.input_win)
	View.delete_buf(view.preview_buf)
	View.delete_buf(view.results_buf)
	View.delete_buf(view.input_buf)
end

function View.read_input(view, fallback)
	if not api.nvim_buf_is_valid(view.input_buf) then
		return fallback or ""
	end
	local lines = api.nvim_buf_get_lines(view.input_buf, 0, -1, false)
	if #lines <= 1 then
		return lines[1] or ""
	end
	local single = table.concat(lines, " ")
	api.nvim_buf_set_lines(view.input_buf, 0, -1, false, { single })
	if api.nvim_win_is_valid(view.input_win) then
		pcall(api.nvim_win_set_cursor, view.input_win, { 1, #single })
	end
	return single
end

function View.update_chrome(session)
	local input_win = session.view.input_win
	if session.finished or not api.nvim_win_is_valid(input_win) then
		return
	end
	local count = #session.items
	local marked_n = session:marked_count()
	local footer
	if session.loading then
		footer = " ... "
	elseif marked_n > 0 then
		footer = (" %d/%d [%d] "):format(session.index, count, marked_n)
	else
		footer = (" %d/%d "):format(count > 0 and session.index or 0, count)
	end
	pcall(api.nvim_win_set_config, input_win, {
		title = " " .. session.title .. " ",
		title_pos = "left",
		footer = footer,
		footer_pos = "right",
	})
end

function View.render_results(session)
	local buf = session.view.results_buf
	if session.finished or not api.nvim_buf_is_valid(buf) then
		return
	end
	local items = session.items
	local limit = session.display_limit or picker_display_limit
	local render_start = 1
	if #items > limit then
		render_start = math.max(1, math.min(session.index - math.floor(limit / 2), #items - limit + 1))
	end
	local render_end = math.min(#items, render_start + limit - 1)
	session.render_start, session.render_end = render_start, render_end
	local lines, chunks_by_row = {}, {}
	local result_width = api.nvim_win_is_valid(session.view.results_win)
		and math.max(1, api.nvim_win_get_width(session.view.results_win) - 2)
		or 80
	for i = render_start, render_end do
		local row = i - render_start + 1
		local chunks = Matcher.present(session.source, items[i], result_width)
		chunks_by_row[row] = chunks
		local parts = {}
		for _, chunk in ipairs(chunks) do
			parts[#parts + 1] = chunk[1]
		end
		lines[row] = table.concat(parts)
	end

	vim.bo[buf].modifiable = true
	api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modifiable = false

	api.nvim_buf_clear_namespace(buf, ns_results, 0, -1)

	local has_marks = session:marked_count() > 0
	local hl_query = session.source.highlight_query and session.source.highlight_query(session.query) or session.query
	local do_match_hl = session.highlight_matches and hl_query ~= ""

	for i = render_start, render_end do
		local row = i - render_start
		if session.marked[i] == true then
			api.nvim_buf_set_extmark(buf, ns_results, row, 0, {
				virt_text = { { "* ", "PickerMark" } },
				virt_text_pos = "inline",
				priority = 160,
			})
		elseif has_marks then
			api.nvim_buf_set_extmark(buf, ns_results, row, 0, {
				virt_text = { { "  ", "NormalFloat" } },
				virt_text_pos = "inline",
				priority = 160,
			})
		end

		local byte_col = 0
		for _, chunk in ipairs(chunks_by_row[i - render_start + 1]) do
			local text, hl = chunk[1], chunk[2]
			local width = #text
			if hl and width > 0 then
				api.nvim_buf_set_extmark(buf, ns_results, row, byte_col, {
					end_col = byte_col + width,
					hl_group = hl,
					priority = 140,
				})
			end
			byte_col = byte_col + width
		end

		if do_match_hl and i - render_start < 200 then
			local display_line = lines[i - render_start + 1]
			local ordinal = Matcher.ordinal(session.source, items[i])
			local offset = display_line:find(ordinal, 1, true)
			local spans = Matcher.highlight_spans(ordinal, hl_query)
			if spans then
				for _, range in ipairs(spans) do
					local base = offset and vim.fn.byteidx(display_line, 0) + (#display_line:sub(1, offset - 1)) or 0
					local start_col, end_col = range[1] + base, range[2] + base
					if start_col >= 0 and start_col < #display_line and end_col > start_col then
						api.nvim_buf_set_extmark(buf, ns_results, row, start_col, {
							end_col = end_col,
							hl_group = "PickerMatch",
							priority = 150,
						})
					end
				end
			end
		end
	end

	if #items > 0 and session.index >= render_start and session.index <= render_end then
		api.nvim_buf_set_extmark(buf, ns_results, session.index - render_start, 0, {
			line_hl_group = "PickerCurrent",
			priority = 100,
		})
		if api.nvim_win_is_valid(session.view.results_win) then
			pcall(api.nvim_win_set_cursor, session.view.results_win, { session.index - render_start + 1, 0 })
		end
	end
end

function View.update_preview(session)
	local buf = session.view.preview_buf
	local win = session.view.preview_win
	if
		session.finished
		or not session.preview_enabled
		or not session.source.preview
		or not buf
		or not api.nvim_buf_is_valid(buf)
		or not win
		or not api.nvim_win_is_valid(win)
	then
		return
	end

	local item = session.items[session.index]
	vim.bo[buf].modifiable = true
	api.nvim_buf_clear_namespace(buf, ns_preview, 0, -1)
	pcall(vim.treesitter.stop, buf)
	vim.bo[buf].syntax = ""

	if item == nil then
		api.nvim_buf_set_lines(buf, 0, -1, false, {})
		vim.bo[buf].modifiable = false
		return
	end

	local ctx = {
		win = win,
		query = session.query,
		cwd = session.cwd,
		ns = ns_preview,
		highlight_line = function(lnum)
			local line_count = api.nvim_buf_line_count(buf)
			if lnum and lnum >= 1 and lnum <= line_count then
				api.nvim_buf_set_extmark(buf, ns_preview, lnum - 1, 0, {
					line_hl_group = "PickerPreviewLine",
					priority = 100,
				})
				pcall(api.nvim_win_set_cursor, win, { lnum, 0 })
				pcall(api.nvim_win_call, win, function()
					vim.cmd("normal! zz")
				end)
			end
		end,
	}

	local ok, err = pcall(session.source.preview, buf, item, ctx)
	if not ok then
		api.nvim_buf_set_lines(buf, 0, -1, false, { "Preview error: " .. tostring(err) })
	end
	vim.bo[buf].modifiable = false
end

function View.relayout(session)
	local view = session.view
	if session.finished or not api.nvim_win_is_valid(view.input_win) or not api.nvim_win_is_valid(view.results_win) then
		return
	end
	local want_preview = session.preview_enabled and session.source.preview ~= nil
	local input_cfg, results_cfg, preview_cfg = View.compute_layout(want_preview)
	pcall(api.nvim_win_set_config, view.input_win, input_cfg)
	pcall(api.nvim_win_set_config, view.results_win, results_cfg)
	if preview_cfg then
		if view.preview_win and api.nvim_win_is_valid(view.preview_win) then
			pcall(api.nvim_win_set_config, view.preview_win, preview_cfg)
		elseif view.preview_buf and api.nvim_buf_is_valid(view.preview_buf) then
			view.preview_win = api.nvim_open_win(view.preview_buf, false, preview_cfg)
			View.configure_win(view.preview_win, { number = true })
		end
	elseif view.preview_win and api.nvim_win_is_valid(view.preview_win) then
		View.close_win(view.preview_win)
		view.preview_win = nil
	end
	View.update_chrome(session)
	View.update_preview(session)
end

function View.scroll_preview(session, direction)
	local win = session.view.preview_win
	if not win or not api.nvim_win_is_valid(win) then
		return
	end
	pcall(api.nvim_win_call, win, function()
		local step = math.max(1, math.floor(api.nvim_win_get_height(0) / 2))
		local line = api.nvim_win_get_cursor(0)[1]
		local total = api.nvim_buf_line_count(0)
		local target = math.max(1, math.min(total, line + direction * step))
		api.nvim_win_set_cursor(0, { target, 0 })
		vim.cmd("normal! zz")
	end)
end

-- ----------------------------------------------------------------------------
-- 4. Session (Aggregate Root)
-- ----------------------------------------------------------------------------

local active_session = nil
local session_seq = 0
local open_seq = 0

local Session = {}
Session.__index = Session

-- Forward declaration for default marked-to-quickfix action defined in Part 2.
local default_choose_marked

function Session.new(opts, view, augroup)
	local source = opts.source
	local is_static = type(source.search) ~= "function"
	session_seq = session_seq + 1
	return setmetatable({
		id = session_seq,
		source = source,
		search_fn = is_static and Matcher.make_static_search(source) or source.search,
		highlight_matches = source.highlight_matches ~= nil and source.highlight_matches or is_static,
		origin_win = opts.origin_win,
		origin_buf = opts.origin_buf,
		cwd = opts.cwd,
		title = opts.title,
		history_id = opts.history_id,
		history_cursor = nil,
		history_draft = nil,
		view = view,
		preview_enabled = opts.has_preview,
		display_limit = opts.display_limit or source.display_limit,
		query = "",
		generation = 0,
		task = nil,
		loading = false,
		items = {},
		index = 0,
		marked = {},
		finished = false,
		suppress_change = false,
		augroup = augroup,
		on_confirm = opts.on_confirm,
		on_cancel = opts.on_cancel,
		on_choose_marked = opts.on_choose_marked,
	}, Session)
end

function Session:marked_count()
	local n = 0
	for _ in pairs(self.marked) do
		n = n + 1
	end
	return n
end

function Session:collect_marked()
	local list = {}
	for index = 1, #self.items do
		if self.marked[index] then
			list[#list + 1] = self.items[index]
		end
	end
	return list
end

function Session:abort_inflight()
	local task = self.task
	self.task = nil
	if task and task.abort then
		local abort_fn = task.abort
		task.abort = nil
		pcall(abort_fn)
	end
end

function Session:request_search(force)
	if self.finished then
		return
	end
	local query = View.read_input(self.view, self.query)
	if not force and query == self.query and self.generation > 0 then
		return
	end

	-- Invalidate the old task before invoking its abort callback.
	self.generation = self.generation + 1
	local gen = self.generation
	self:abort_inflight()
	self.query = query
	self.loading = true
	self.items = {}
	self.index = 0
	self.marked = {}
	View.render_results(self)
	View.update_chrome(self)

	local filter = { query = query, cwd = self.cwd }
	local task = { generation = gen, completed = false, abort = nil }
	self.task = task

	local function apply(items)
		if self.finished or self.task ~= task or task.completed or gen ~= self.generation then
			return
		end
		task.completed = true
		task.abort = nil
		self.loading = false
		self.marked = {}
		self.items = type(items) == "table" and items or {}
		self.index = #self.items > 0 and 1 or 0
		View.render_results(self)
		View.update_preview(self)
		View.update_chrome(self)
	end

	local function done(items)
		if self.finished or self.task ~= task or task.completed or gen ~= self.generation then
			return
		end
		if vim.in_fast_event() then
			vim.schedule(function()
				apply(items)
			end)
		else
			apply(items)
		end
	end

	local ok, abort_fn = pcall(self.search_fn, filter, done)
	if not ok then
		self.loading = false
		vim.schedule(function()
			vim.notify("Picker search error: " .. tostring(abort_fn), vim.log.levels.ERROR)
		end)
		apply({})
		return
	end

	if type(abort_fn) == "function" and not task.completed and not self.finished and gen == self.generation then
		task.abort = abort_fn
	end

	if self.loading then
		View.update_chrome(self)
	end
end

function Session:set_query(query)
	if self.finished or not api.nvim_buf_is_valid(self.view.input_buf) then
		return
	end
	query = tostring(query or ""):gsub("[\r\n]+", " ")
	self.suppress_change = true
	api.nvim_buf_set_lines(self.view.input_buf, 0, -1, false, { query })
	if api.nvim_win_is_valid(self.view.input_win) then
		pcall(api.nvim_win_set_cursor, self.view.input_win, { 1, #query })
	end
	self.suppress_change = false
	self:request_search(false)
end

function Session:step_history(step)
	if self.finished or not self.history_id then
		return
	end
	local queries = HistoryRepo.load(self.history_id)
	if #queries == 0 then
		return
	end
	local current = self.history_cursor or (#queries + 1)
	local next_cursor = math.max(1, math.min(#queries + 1, current + step))
	if next_cursor == current then
		return
	end
	if not self.history_cursor then
		self.history_draft = View.read_input(self.view, self.query)
	end
	if next_cursor > #queries then
		local restored = self.history_draft or ""
		self.history_cursor = nil
		self.history_draft = nil
		self:set_query(restored)
		return
	end
	self.history_cursor = next_cursor
	self:set_query(queries[next_cursor])
end

function Session:move_selection(delta)
	local count = #self.items
	if count == 0 then
		return
	end
	self.index = ((self.index - 1 + delta) % count) + 1
	View.render_results(self)
	View.update_preview(self)
	View.update_chrome(self)
end

function Session:toggle_mark()
	if self.source.allow_marked ~= true then
		return
	end
	local index = self.index
	if self.items[index] == nil then
		return
	end
	if self.marked[index] then
		self.marked[index] = nil
	else
		self.marked[index] = true
	end
	if #self.items > 1 then
		self.index = (self.index % #self.items) + 1
	end
	View.render_results(self)
	View.update_preview(self)
	View.update_chrome(self)
end

function Session:toggle_mark_all()
	if self.source.allow_marked ~= true then
		return
	end
	local items = self.items
	if #items == 0 then
		return
	end
	local all_marked = true
	for i = 1, #items do
		if not self.marked[i] then
			all_marked = false
			break
		end
	end
	if all_marked then
		for i = 1, #items do
			self.marked[i] = nil
		end
	else
		for i = 1, #items do
			self.marked[i] = true
		end
	end
	View.render_results(self)
	View.update_chrome(self)
end

function Session:toggle_preview()
	if self.source.preview == nil then
		return
	end
	self.preview_enabled = not self.preview_enabled
	View.relayout(self)
end

function Session:confirm(action)
	local current_query = View.read_input(self.view, self.query)
	if current_query ~= self.query then
		self:request_search(true)
		return
	end
	if self.loading then
		return
	end
	local item = self.items[self.index]
	if item == nil then
		self:finish({ kind = "cancel" })
		return
	end
	self:finish({ kind = "confirm", item = item, action = action })
end

function Session:confirm_marked()
	if self.source.allow_marked ~= true then
		self:confirm(nil)
		return
	end
	local current_query = View.read_input(self.view, self.query)
	if current_query ~= self.query then
		self:request_search(true)
		return
	end
	if self.loading then
		return
	end
	local marked = self:collect_marked()
	if #marked == 0 then
		local cur = self.items[self.index]
		if cur ~= nil then
			marked = { cur }
		end
	end
	if #marked == 0 then
		self:finish({ kind = "cancel" })
		return
	end
	self:finish({ kind = "marked", items = marked })
end

function Session:finish(outcome)
	if self.finished then
		return
	end
	self.finished = true

	local final_query = View.read_input(self.view, self.query)
	self.query = final_query
	if self.history_id and final_query ~= "" then
		HistoryRepo.record(self.history_id, final_query)
	end

	self:abort_inflight()
	if self.source.on_close then
		pcall(self.source.on_close)
	end

	if active_session == self then
		active_session = nil
	end

	if self.augroup then
		pcall(api.nvim_del_augroup_by_id, self.augroup)
	end

	if vim.fn.mode():sub(1, 1) == "i" then
		vim.cmd.stopinsert()
	end

	View.destroy(self.view)

	if self.origin_win and api.nvim_win_is_valid(self.origin_win) then
		pcall(api.nvim_set_current_win, self.origin_win)
	end

	local ctx = {
		query = final_query,
		cwd = self.cwd,
		title = self.title,
		source = self.source,
		origin_win = self.origin_win,
		origin_buf = self.origin_buf,
		action = outcome and outcome.action or nil,
	}

	if outcome and outcome.kind == "confirm" then
		local handler = self.on_confirm or self.source.choose
		if handler then
			handler(outcome.item, ctx)
		end
	elseif outcome and outcome.kind == "marked" then
		local handler = self.on_choose_marked or self.source.choose_marked or default_choose_marked
		handler(outcome.items, ctx)
	elseif self.on_cancel then
		self.on_cancel(ctx)
	end
end

function Session:handle()
	return {
		refresh = function()
			self:request_search(true)
		end,
		set_title = function(new_title)
			self.title = new_title
			View.update_chrome(self)
		end,
		get_query = function()
			return View.read_input(self.view, self.query)
		end,
		set_query = function(new_query)
			self:set_query(new_query)
		end,
		close = function()
			self:finish({ kind = "cancel" })
		end,
	}
end

-- ----------------------------------------------------------------------------
-- 5. Application Service & Public API
-- ----------------------------------------------------------------------------

local function bind_input(session, opts)
	local input_buf = session.view.input_buf
	local input_win = session.view.input_win
	local handle = session:handle()

	local function map(modes, lhs, rhs)
		vim.keymap.set(modes, lhs, rhs, { buf = input_buf, nowait = true, silent = true })
	end

	-- Navigation
	map({ "i", "n" }, "<Down>", function()
		session:move_selection(1)
	end)
	map({ "i", "n" }, "<C-n>", function()
		session:move_selection(1)
	end)
	map({ "i", "n" }, "<Up>", function()
		session:move_selection(-1)
	end)
	map({ "i", "n" }, "<C-p>", function()
		session:move_selection(-1)
	end)

	-- Confirm / cancel
	map({ "i", "n" }, "<CR>", function()
		session:confirm(nil)
	end)
	map({ "i", "n" }, "<C-s>", function()
		session:confirm("split")
	end)
	map({ "i", "n" }, "<C-v>", function()
		session:confirm("vsplit")
	end)
	map({ "i", "n" }, "<C-t>", function()
		session:confirm("tab")
	end)
	map({ "i", "n" }, "<Esc>", function()
		session:finish({ kind = "cancel" })
	end)
	map({ "i", "n" }, "<C-c>", function()
		session:finish({ kind = "cancel" })
	end)

	-- Marking and quickfix
	map({ "i", "n" }, "<Tab>", function()
		session:toggle_mark()
	end)
	map({ "i", "n" }, "<M-a>", function()
		session:toggle_mark_all()
	end)
	map({ "i", "n" }, "<M-CR>", function()
		session:confirm_marked()
	end)

	-- Query history
	map({ "i", "n" }, "<C-k>", function()
		session:step_history(-1)
	end)
	map({ "i", "n" }, "<C-j>", function()
		session:step_history(1)
	end)

	-- Readline input editing
	map("i", "<C-a>", "<Home>")
	map("i", "<C-e>", "<End>")
	map("i", "<C-b>", "<Left>")
	map("i", "<C-f>", "<Right>")
	map("i", "<C-u>", function()
		if session.finished or not api.nvim_buf_is_valid(input_buf) then
			return
		end
		local line = api.nvim_buf_get_lines(input_buf, 0, 1, false)[1] or ""
		local col = api.nvim_win_get_cursor(input_win)[2]
		local rest = line:sub(col + 1)
		session.suppress_change = true
		api.nvim_buf_set_lines(input_buf, 0, 1, false, { rest })
		pcall(api.nvim_win_set_cursor, input_win, { 1, 0 })
		session.suppress_change = false
		session:request_search(false)
	end)

	-- Preview controls
	map({ "i", "n" }, "<PageDown>", function()
		View.scroll_preview(session, 1)
	end)
	map({ "i", "n" }, "<PageUp>", function()
		View.scroll_preview(session, -1)
	end)
	map({ "i", "n" }, "<M-p>", function()
		session:toggle_preview()
	end)

	-- Source-specific mappings (use pairs so a nil first table never skips the second)
	for _, tbl in pairs({ session.source.mappings, opts.mappings }) do
		if type(tbl) == "table" then
			for lhs, fn in pairs(tbl) do
				if type(fn) == "function" then
					map({ "i", "n" }, lhs, function()
						fn(handle)
					end)
				end
			end
		end
	end

	-- Input & lifecycle autocmds
	api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
		group = session.augroup,
		buffer = input_buf,
		callback = function()
			if not session.suppress_change then
				session:request_search(false)
			end
		end,
	})
	api.nvim_create_autocmd("WinClosed", {
		group = session.augroup,
		callback = function(ev)
			local closed_win = tonumber(ev.match)
			if closed_win == session.view.input_win or closed_win == session.view.results_win then
				session:finish({ kind = "cancel" })
			end
		end,
	})
	api.nvim_create_autocmd("BufWipeout", {
		group = session.augroup,
		buffer = input_buf,
		callback = function()
			session:finish({ kind = "cancel" })
		end,
	})
	api.nvim_create_autocmd("VimResized", {
		group = session.augroup,
		callback = function()
			View.relayout(session)
		end,
	})
end

local function is_active()
	return active_session ~= nil and not active_session.finished
end

local function close()
	if active_session then
		active_session:finish({ kind = "cancel" })
	end
end

local function open(opts)
	opts = opts or {}
	local source = assert(opts.source, "picker.open requires opts.source")

	open_seq = open_seq + 1
	local my_open_seq = open_seq
	if active_session then
		active_session:finish({ kind = "cancel" })
		-- If on_cancel synchronously opened a newer picker, let the newer one win.
		if open_seq ~= my_open_seq then
			return
		end
	end

	local history_id = opts.history or source.history
	if history_id ~= nil then
		assert(type(history_id) == "string" and history_id:match("^[%w_]+$"), "Invalid picker history ID")
	end

	local title = opts.title or source.name or "Picker"
	local has_preview = source.preview ~= nil and opts.preview ~= false
	local origin_win = api.nvim_get_current_win()
	local origin_buf = api.nvim_get_current_buf()
	local cwd = opts.cwd or source.cwd or vim.fn.getcwd()

	local view = View.create(title, has_preview, source.preview ~= nil)
	local augroup = api.nvim_create_augroup("picker/session/" .. (session_seq + 1), { clear = true })
	local session = Session.new({
		source = source,
		origin_win = origin_win,
		origin_buf = origin_buf,
		cwd = cwd,
		title = title,
		history_id = history_id,
		display_limit = opts.display_limit,
		has_preview = has_preview,
		on_confirm = opts.on_confirm,
		on_cancel = opts.on_cancel,
		on_choose_marked = opts.on_choose_marked,
	}, view, augroup)
	active_session = session

	bind_input(session, opts)

	if opts.initial_query and opts.initial_query ~= "" then
		session.suppress_change = true
		api.nvim_buf_set_lines(view.input_buf, 0, -1, false, { opts.initial_query })
		pcall(api.nvim_win_set_cursor, view.input_win, { 1, #opts.initial_query })
		session.suppress_change = false
	end

	vim.cmd.startinsert({ bang = true })
	session:request_search(true)
end

local function select_ui(items, opts, on_choice)
	opts = opts or {}
	assert(type(on_choice) == "function", "vim.ui.select requires an on_choice callback")
	if type(items) ~= "table" then
		on_choice(nil, nil)
		return
	end

	local max_idx = #items
	for k in pairs(items) do
		if type(k) == "number" and k >= 1 and k == math.floor(k) and k > max_idx then
			max_idx = k
		end
	end
	if max_idx == 0 then
		on_choice(nil, nil)
		return
	end

	local format_item = opts.format_item or tostring
	local entries = {}
	for i = 1, max_idx do
		local value = items[i]
		local ok, label = pcall(format_item, value)
		entries[i] = {
			value = value,
			idx = i,
			text = ok and tostring(label) or tostring(value),
		}
	end

	local prompt = type(opts.prompt) == "string" and opts.prompt:gsub("[:%s]+$", "") or ""
	if prompt == "" then
		prompt = "Select"
	end

	local preview_fn = nil
	if type(opts.preview_item) == "function" then
		preview_fn = function(buf, entry, ctx)
			local data = opts.preview_item(entry.value)
			if type(data) ~= "table" then
				return
			end
			api.nvim_buf_set_lines(buf, 0, -1, false, {})
			if data.buf and api.nvim_buf_is_valid(data.buf) then
				local lines = api.nvim_buf_get_lines(data.buf, 0, -1, false)
				api.nvim_buf_set_lines(buf, 0, -1, false, lines)
				if data.pos and data.pos[1] then
					ctx.highlight_line(data.pos[1])
				end
			elseif vim.islist(data) then
				api.nvim_buf_set_lines(buf, 0, -1, false, data)
			end
		end
	end

	open({
		source = {
			name = prompt,
			items = entries,
			format_item = function(entry)
				return entry.text
			end,
			preview = preview_fn,
		},
		history = "ui_select",
		on_confirm = function(entry)
			if entry ~= nil then
				on_choice(entry.value, entry.idx)
			else
				on_choice(nil, nil)
			end
		end,
		on_cancel = function()
			on_choice(nil, nil)
		end,
	})
end

_G._my_picker = {
	open = open,
	select = select_ui,
	close = close,
	is_active = is_active,
}

-- ============================================================================
-- Part 2: Sources and Usage
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 6. EditorActions (Anti-Corruption Layer for Neovim side effects)
-- ----------------------------------------------------------------------------

local EditorActions = {}

function EditorActions.is_abs_path(path)
	return type(path) == "string" and (path:sub(1, 1) == "/" or path:match("^%a:[/\\]") ~= nil)
end

function EditorActions.resolve_path(path, cwd)
	if EditorActions.is_abs_path(path) then
		return path
	end
	return (cwd or vim.fn.getcwd()) .. "/" .. path
end

function EditorActions.normalize_path(path)
	if not path or path == "" then
		return ""
	end
	local abs = vim.fn.fnamemodify(path, ":p")
	local real = vim.uv.fs_realpath(abs) or abs
	return (real:gsub("\\", "/"):gsub("/+$", ""))
end

function EditorActions.open_cmd(action)
	if action == "split" then
		return "split"
	elseif action == "vsplit" then
		return "vsplit"
	elseif action == "tab" then
		return "tabedit"
	end
	return "edit"
end

function EditorActions.jump_to_pos(lnum, col)
	if not lnum or lnum <= 0 then
		return
	end
	local line_count = api.nvim_buf_line_count(0)
	local target_lnum = math.max(1, math.min(line_count, lnum))
	local line = api.nvim_buf_get_lines(0, target_lnum - 1, target_lnum, false)[1] or ""
	local target_col = col and col > 0 and math.min(col - 1, math.max(#line - 1, 0)) or 0
	pcall(api.nvim_win_set_cursor, 0, { target_lnum, target_col })
	pcall(vim.cmd, "normal! zvzz")
end

function EditorActions.open_location(item, ctx)
	local action = ctx and ctx.action
	if type(item) == "table" and item.bufnr and api.nvim_buf_is_valid(item.bufnr) then
		if action == "split" then
			vim.cmd("split")
		elseif action == "vsplit" then
			vim.cmd("vsplit")
		elseif action == "tab" then
			vim.cmd("tabnew")
		end
		api.nvim_win_set_buf(0, item.bufnr)
		EditorActions.jump_to_pos(item.lnum, item.col)
		return
	end

	local path = type(item) == "string" and item or (type(item) == "table" and item.path)
	if not path or path == "" then
		return
	end
	local full = EditorActions.resolve_path(path, ctx and ctx.cwd)
	if vim.bo.buftype ~= "" or vim.wo.winfixbuf then
		vim.cmd("botright split")
	end
	vim.cmd(EditorActions.open_cmd(action) .. " " .. vim.fn.fnameescape(full))
	if type(item) == "table" then
		EditorActions.jump_to_pos(item.lnum, item.col)
	end
end

function EditorActions.item_to_qf(item, source, cwd)
	if type(item) == "string" then
		return { filename = EditorActions.resolve_path(item, cwd), lnum = 1, col = 1, text = item }
	end
	if type(item) ~= "table" then
		return nil
	end
	if item.path == nil and item.filename == nil and item.bufnr == nil then
		return nil
	end
	local filename = item.filename or item.path
	if filename then
		filename = EditorActions.resolve_path(filename, cwd)
	end
	local entry = {
		bufnr = item.bufnr,
		filename = filename,
		lnum = item.lnum or 1,
		col = item.col or 1,
		text = sanitize_line(item.line or item.text or Matcher.ordinal(source, item)),
	}
	if item.end_lnum then
		entry.end_lnum = item.end_lnum
	end
	if item.end_col then
		entry.end_col = item.end_col
	end
	return entry
end

default_choose_marked = function(items, ctx)
	if #items == 0 then
		return
	end
	local qf_items = {}
	for _, item in ipairs(items) do
		local entry = EditorActions.item_to_qf(item, ctx.source, ctx.cwd)
		if entry then
			qf_items[#qf_items + 1] = entry
		end
	end
	if #qf_items == 0 then
		if ctx.source.choose then
			ctx.source.choose(items[1], ctx)
		end
		return
	end
	local title = ctx.title .. (ctx.query ~= "" and (" : " .. ctx.query) or "")
	vim.fn.setqflist({}, " ", { items = qf_items, title = title, nr = "$" })
	vim.cmd("botright copen")
end

function EditorActions.apply_syntax(buf, path)
	local ft = vim.filetype.match({ filename = path, buf = buf })
	if not ft or ft == "" then
		return
	end
	local lang = vim.treesitter.language.get_lang(ft) or ft
	local ok = pcall(vim.treesitter.start, buf, lang)
	if not ok then
		pcall(function()
			vim.bo[buf].syntax = ft
		end)
	end
end

function EditorActions.preview_file(buf, path, lnum, ctx)
	if not path or path == "" then
		api.nvim_buf_set_lines(buf, 0, -1, false, {})
		return
	end
	local full = EditorActions.resolve_path(path, ctx.cwd)
	local stat = vim.uv.fs_stat(full)
	if not stat or stat.type ~= "file" then
		api.nvim_buf_set_lines(buf, 0, -1, false, { "Not a file: " .. path })
		return
	end
	if stat.size > 2 * 1024 * 1024 then
		api.nvim_buf_set_lines(buf, 0, -1, false, { "File too large to preview: " .. path })
		return
	end
	local limit = (lnum and lnum > 300) and (lnum + 200) or 400
	local ok, lines = pcall(vim.fn.readfile, full, "", limit)
	if not ok then
		api.nvim_buf_set_lines(buf, 0, -1, false, { "Cannot read: " .. path })
		return
	end
	for i = 1, math.min(#lines, 20) do
		if lines[i]:find("\0", 1, true) then
			api.nvim_buf_set_lines(buf, 0, -1, false, { "[Binary file] " .. path })
			return
		end
	end
	api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	EditorActions.apply_syntax(buf, full)
	if lnum and lnum > 0 then
		ctx.highlight_line(lnum)
	else
		pcall(api.nvim_win_set_cursor, ctx.win, { 1, 0 })
	end
end

function EditorActions.preview_buffer(buf, bufnr, lnum, ctx)
	if bufnr and api.nvim_buf_is_valid(bufnr) and api.nvim_buf_is_loaded(bufnr) then
		local lines = api.nvim_buf_get_lines(bufnr, 0, 500, false)
		api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		local name = api.nvim_buf_get_name(bufnr)
		if name ~= "" then
			EditorActions.apply_syntax(buf, name)
		end
		if lnum and lnum > 0 then
			ctx.highlight_line(lnum)
		else
			pcall(api.nvim_win_set_cursor, ctx.win, { 1, 0 })
		end
		return
	end
	if bufnr and api.nvim_buf_is_valid(bufnr) then
		EditorActions.preview_file(buf, api.nvim_buf_get_name(bufnr), lnum, ctx)
	else
		api.nvim_buf_set_lines(buf, 0, -1, false, {})
	end
end

-- ----------------------------------------------------------------------------
-- 7. ItemPresenters (Custom highlighted row formatters)
-- ----------------------------------------------------------------------------

local ItemPresenters = {}

local function file_icon(path)
	local ok, icons = pcall(require, "mini.icons")
	if ok and icons and type(icons.get) == "function" then
		local icon, hl = icons.get("file", path)
		if icon and icon ~= "" then
			return icon, hl or "PickerIcon"
		end
	end
	return nil, nil
end

local function chunks_width(chunks)
	local width = 0
	for _, chunk in ipairs(chunks) do
		width = width + display_width(chunk[1])
	end
	return width
end

local function append_path_chunks(chunks, path, width)
	path = sanitize_line(path)
	local shown = width and fit_path(path, width) or path
	local dir, base = shown:match("^(.+[/\\])([^/\\]+)$")
	if dir and base then
		chunks[#chunks + 1] = { dir, "PickerDir" }
		chunks[#chunks + 1] = { base, "PickerFile" }
	else
		chunks[#chunks + 1] = { shown, "PickerFile" }
	end
end

function ItemPresenters.file(item, width)
	local path = sanitize_line(type(item) == "table" and (item.path or item.filename) or item)
	local chunks = {}
	local icon, icon_hl = file_icon(path)
	if icon then
		chunks[#chunks + 1] = { icon .. " ", icon_hl }
	end
	local used = chunks_width(chunks)
	append_path_chunks(chunks, path, width and math.max(1, width - used) or nil)
	return chunks
end

function ItemPresenters.buffer(item, width)
	local path = sanitize_line(item.text or "[No Name]")
	local chunks = { { ("%3d "):format(item.bufnr or 0), "PickerLine" } }
	local icon, icon_hl = file_icon(path)
	if icon then
		chunks[#chunks + 1] = { icon .. " ", icon_hl }
	end
	local used = chunks_width(chunks)
	append_path_chunks(chunks, path, width and math.max(1, width - used) or nil)
	return chunks
end

function ItemPresenters.grep(item, width)
	local path = sanitize_line(item.path or "")
	local loc = (":%s:%s │ "):format(item.lnum or "", item.col or "")
	local chunks = {}
	local icon, icon_hl = file_icon(path)
	if icon then
		chunks[#chunks + 1] = { icon .. " ", icon_hl }
	end
	local reserved = chunks_width(chunks) + display_width(loc)
	local path_width = width and math.max(1, width - reserved) or nil
	chunks[#chunks + 1] = { path_width and fit_path(path, path_width) or path, "PickerPath" }
	chunks[#chunks + 1] = { loc, "PickerLine" }
	local used = chunks_width(chunks)
	local text = sanitize_line(item.line or item.text or "")
	chunks[#chunks + 1] = { width and fit_text(text, math.max(0, width - used)) or text }
	return chunks
end

function ItemPresenters.mark(item, width)
	local loc = (":%s:%s"):format(item.lnum or "", item.col or "")
	local chunks = {
		{ sanitize_line(item.mark or ""), "PickerLabel" },
		{ " │ ", "PickerLine" },
	}
	local reserved = chunks_width(chunks) + display_width(loc)
	if item.path then
		append_path_chunks(chunks, sanitize_line(item.path), width and math.max(1, width - reserved) or nil)
	else
		chunks[#chunks + 1] = { "[current buffer]", "PickerDir" }
	end
	chunks[#chunks + 1] = { loc, "PickerLine" }
	return chunks
end

function ItemPresenters.register(item, width)
	local prefix = {
		{ sanitize_line(item.regname or ""), "PickerLabel" },
		{ " │ ", "PickerLine" },
	}
	local used = chunks_width(prefix)
	local text = sanitize_line(item.regcontents or "")
	prefix[#prefix + 1] = { width and fit_text(text, math.max(0, width - used)) or text }
	return prefix
end

-- ----------------------------------------------------------------------------
-- 8. Builtin Sources & Project Integration
-- ----------------------------------------------------------------------------

local Sources = {}

local grep_debounce_ms = 80

-- Files (<leader>sf) with path:line support
do
	local function split_file_query(query)
		if not query then
			return nil, nil
		end
		return query:match("^(.+):([0-9]*)$")
	end

	local function files_command()
		if vim.fn.executable("rg") == 1 then
			return { "rg", "--files", "--color=never" }, "rg"
		elseif vim.fn.executable("fd") == 1 then
			return { "fd", "--type=f", "--color=never" }, "fd"
		elseif vim.fn.executable("git") == 1 then
			return {
				"git",
				"-c",
				"core.quotepath=false",
				"ls-files",
				"--deduplicate",
				"--cached",
				"--others",
				"--exclude-standard",
			},
				"git"
		end
		return nil, "fallback"
	end

	function Sources.files(opts)
		opts = opts or {}
		local cwd = opts.cwd or vim.fn.getcwd()
		local cmd, tool = files_command()

		local all_files = nil
		local pending = nil
		local proc = nil
		local closed = false

		local function filter_files(query)
			local path_query = split_file_query(query)
			local effective = path_query or query
			local inds = Matcher.match_indices(all_files, effective)
			local out = {}
			for i = 1, #inds do
				out[i] = all_files[inds[i]]
			end
			return out
		end

		if not cmd then
			local list = {}
			for rel, kind in vim.fs.dir(cwd, { depth = math.huge }) do
				if kind == "file" then
					list[#list + 1] = rel
				end
			end
			all_files = list
		else
			proc = vim.system(cmd, { cwd = cwd, text = true }, function(res)
				proc = nil
				if closed then
					return
				end
				local list = {}
				if res.code == 0 and res.stdout and res.stdout ~= "" then
					for line in res.stdout:gmatch("[^\r\n]+") do
						list[#list + 1] = line
					end
				end
				all_files = list
				if pending then
					local p = pending
					pending = nil
					vim.schedule(function()
						if not closed then
							p.done(filter_files(p.filter.query))
						end
					end)
				end
			end)
		end

		_G._my_picker.open({
			cwd = cwd,
			history = opts.history or "files",
			source = {
				name = ("Files (%s)"):format(tool),
				highlight_matches = true,
				allow_marked = true,
				show = ItemPresenters.file,
				highlight_query = function(query)
					return split_file_query(query) or query
				end,
				search = function(filter, done)
					if all_files ~= nil then
						done(filter_files(filter.query))
						return nil
					end
					pending = { filter = filter, done = done }
					return function()
						if pending and pending.done == done then
							pending = nil
						end
					end
				end,
				on_close = function()
					closed = true
					pending = nil
					if proc then
						local p = proc
						proc = nil
						pcall(function()
							p:close()
						end)
					end
				end,
				preview = function(buf, item, ctx)
					local _, line = split_file_query(ctx.query)
					EditorActions.preview_file(buf, item, tonumber(line), ctx)
				end,
				choose = function(item, ctx)
					local _, line = split_file_query(ctx.query)
					local lnum = tonumber(line)
					if lnum and lnum > 0 then
						EditorActions.open_location({ path = item, lnum = lnum }, ctx)
					else
						EditorActions.open_location(item, ctx)
					end
				end,
			},
		})
	end
end

-- Live grep (<leader>sg) using vim.system + close()
function Sources.grep(opts)
	opts = opts or {}
	local cwd = opts.cwd or vim.fn.getcwd()
	if vim.fn.executable("rg") ~= 1 then
		vim.notify("Live grep requires rg", vim.log.levels.ERROR)
		return
	end

	local mode = opts.mode or "regex"
	local function title_for(m)
		return ("Grep (rg %s)"):format(m)
	end

	_G._my_picker.open({
		cwd = cwd,
		history = opts.history or "grep_live",
		source = {
			name = title_for(mode),
			highlight_matches = false,
			allow_marked = true,
			show = ItemPresenters.grep,
			search = function(filter, done)
				if filter.query == "" then
					done({})
					return nil
				end
				local case_flag = vim.o.ignorecase and (vim.o.smartcase and "--smart-case" or "--ignore-case")
					or "--case-sensitive"
				local cmd = {
					"rg",
					"--column",
					"--line-number",
					"--no-heading",
					"--field-match-separator",
					"\\x00",
					"--color=never",
					mode == "regex" and "--no-fixed-strings" or "--fixed-strings",
					case_flag,
					"--",
					filter.query,
				}
				local aborted = false
				local proc
				local timer
				local function run()
					if aborted then
						return
					end
					proc = vim.system(cmd, { cwd = filter.cwd, text = true }, function(res)
						proc = nil
						if aborted then
							return
						end
						if res.code == 1 and (not res.stdout or res.stdout == "") then
							done({})
							return
						end
						if res.code ~= 0 and res.code ~= 2 then
							vim.schedule(function()
								if not aborted then
									vim.notify("rg failed: " .. sanitize_line(res.stderr or "unknown error"), vim.log.levels.WARN)
								end
							end)
							done({})
							return
						end
						if not res.stdout or res.stdout == "" then
							done({})
							return
						end
						local items = {}
						for raw in res.stdout:gmatch("[^\r\n]+") do
							local path, lnum_s, col_s, text = raw:match("^(.-)%z(%d+)%z(%d+)%z(.*)$")
							if path then
								items[#items + 1] = {
									path = path,
									lnum = tonumber(lnum_s),
									col = tonumber(col_s),
									line = text,
								}
							end
						end
						done(items)
					end)
				end

				-- Avoid spawning rg for every keypress. The previous request is still
				-- invalidated immediately by the session generation guard, but the
				-- process is started only after the user pauses briefly.
				timer = vim.defer_fn(function()
					timer = nil
					run()
				end, opts.debounce_ms or grep_debounce_ms)

				return function()
					aborted = true
					if timer then
						if type(timer.stop) == "function" then
							timer:stop()
						end
						if type(timer.close) == "function" and not timer:is_closing() then
							timer:close()
						end
						timer = nil
					end
					if proc and not proc:is_closing() then
						pcall(function()
							proc:close()
							proc:kill(9)
						end)
					end
				end
			end,
			mappings = {
				["<M-e>"] = function(session)
					mode = mode == "regex" and "plain" or "regex"
					session.set_title(title_for(mode))
					session.refresh()
				end,
			},
			preview = function(buf, item, ctx)
				EditorActions.preview_file(buf, item.path, item.lnum, ctx)
			end,
			choose = EditorActions.open_location,
		},
	})
end

-- Buffers (<leader>sb)
function Sources.buffers()
	local output = api.nvim_exec2("buffers", { output = true }).output
	local items = {}
	for _, line in ipairs(vim.split(output, "\n", { trimempty = true })) do
		local buf_str = line:match("^%s*(%d+)")
		local name = line:match('"(.*)"')
		local bufnr = tonumber(buf_str)
		if bufnr and api.nvim_buf_is_valid(bufnr) then
			items[#items + 1] = {
				text = name or "[No Name]",
				bufnr = bufnr,
			}
		end
	end

	_G._my_picker.open({
		history = "buffers",
		source = {
			name = "Buffers",
			allow_marked = true,
			items = items,
			show = ItemPresenters.buffer,
			preview = function(buf, item, ctx)
				EditorActions.preview_buffer(buf, item.bufnr, nil, ctx)
			end,
			choose = EditorActions.open_location,
		},
	})
end

-- Help tags (<leader>sh)
function Sources.help()
	local help_buf = api.nvim_create_buf(false, true)
	vim.bo[help_buf].buftype = "help"
	local tags = api.nvim_buf_call(help_buf, function()
		return vim.fn.taglist(".*")
	end)
	api.nvim_buf_delete(help_buf, { force = true })
	for i = 1, #tags do
		tags[i].text = tags[i].name
	end

	_G._my_picker.open({
		history = "help",
		source = {
			name = "Help",
			items = tags,
			preview = function(buf, item, ctx)
				if not item or not item.filename then
					return
				end
				local ok, lines = pcall(vim.fn.readfile, item.filename)
				if not ok then
					api.nvim_buf_set_lines(buf, 0, -1, false, { "Cannot read help file" })
					return
				end
				api.nvim_buf_set_lines(buf, 0, -1, false, lines)
				EditorActions.apply_syntax(buf, item.filename)
				local pattern = item.cmd and item.cmd:match("^/(.+)$")
				if pattern then
					local needle = "*" .. item.name .. "*"
					for idx, l in ipairs(lines) do
						if l:find(needle, 1, true) then
							ctx.highlight_line(idx)
							return
						end
					end
				end
				pcall(api.nvim_win_set_cursor, ctx.win, { 1, 0 })
			end,
			choose = function(item, ctx)
				if not item or not item.name then
					return
				end
				local modifier = ""
				if ctx and ctx.action == "vsplit" then
					modifier = "vertical "
				elseif ctx and ctx.action == "tab" then
					modifier = "tab "
				end
				vim.schedule(function()
					local command = (modifier == "vertical " and "vertical help " or modifier == "tab " and "tab help " or "help ")
					pcall(vim.cmd, command .. vim.fn.escape(item.name, " |\\"))
				end)
			end,
		},
	})
end

-- Oldfiles (<leader>so) — current_dir + preserve_order
function Sources.oldfiles()
	local cwd = vim.fn.getcwd()
	local norm_cwd = EditorActions.normalize_path(cwd) .. "/"
	local items = {}
	local seen = {}
	for _, raw in ipairs(vim.v.oldfiles or {}) do
		local norm = EditorActions.normalize_path(raw)
		if norm ~= "" and not seen[norm] and vim.fn.filereadable(norm) == 1 and vim.startswith(norm, norm_cwd) then
			seen[norm] = true
			items[#items + 1] = norm:sub(#norm_cwd + 1)
		end
	end

	_G._my_picker.open({
		cwd = cwd,
		history = "recent",
		source = {
			name = "Old files",
			allow_marked = true,
			items = items,
			preserve_order = true,
			show = ItemPresenters.file,
			preview = function(buf, item, ctx)
				EditorActions.preview_file(buf, item, nil, ctx)
			end,
			choose = EditorActions.open_location,
		},
	})
end

-- Marks (<leader>sm)
function Sources.marks()
	local origin_buf = api.nvim_get_current_buf()
	local items = {}

	local function populate(mark_list, fallback_bufnr)
		for _, info in ipairs(mark_list) do
			local path = type(info.file) == "string" and vim.fn.fnamemodify(info.file, ":.") or nil
			local bufnr = path == nil and (info.pos[1] > 0 and info.pos[1] or fallback_bufnr) or nil
			local lnum, col = info.pos[2], math.abs(info.pos[3])
			local mark_char = info.mark:sub(2)
			local text = ("%s │ %s%s│%s"):format(mark_char, path == nil and "" or (path .. "│"), lnum, col)
			items[#items + 1] = {
				text = text,
				mark = mark_char,
				bufnr = bufnr,
				path = path,
				lnum = lnum,
				col = col,
			}
		end
	end

	populate(vim.fn.getmarklist(origin_buf), origin_buf)
	populate(vim.fn.getmarklist(), nil)

	_G._my_picker.open({
		history = "marks",
		source = {
			name = "Marks (all)",
			allow_marked = true,
			items = items,
			show = ItemPresenters.mark,
			preview = function(buf, item, ctx)
				if item.bufnr then
					EditorActions.preview_buffer(buf, item.bufnr, item.lnum, ctx)
				elseif item.path then
					EditorActions.preview_file(buf, item.path, item.lnum, ctx)
				end
			end,
			choose = EditorActions.open_location,
		},
	})
end

-- Registers (<leader>sr)
function Sources.registers()
	local all_registers = vim.split('"*+:.%/#=-0123456789abcdefghijklmnopqrstuvwxyz', "")
	local items = {}
	for _, regname in ipairs(all_registers) do
		local ok, value = pcall(vim.fn.getreg, regname, 1)
		local regcontents = ok and value or ""
		items[#items + 1] = {
			regname = regname,
			regcontents = regcontents,
			text = ("%s │ %s"):format(regname, sanitize_line(regcontents)),
		}
	end

	_G._my_picker.open({
		history = "registers",
		source = {
			name = "Registers",
			items = items,
			show = ItemPresenters.register,
			choose = function(item)
				if not item then
					return
				end
				vim.schedule(function()
					local reg = item.regname
					if reg == "=" and item.regcontents ~= "" then
						pcall(vim.cmd, 'normal! "=P')
					else
						pcall(vim.cmd, 'normal! "' .. reg .. "P")
					end
				end)
			end,
		},
	})
end

-- Project picker mappings & vim.ui.select
local maps = {
	{ "h", Sources.help, "Help tags" },
	{ "f", Sources.files, "Files" },
	{ "b", Sources.buffers, "Buffers" },
	{ "g", Sources.grep, "Live grep" },
	{ "o", Sources.oldfiles, "Recent files in current directory" },
	{ "m", Sources.marks, "Marks" },
	{ "r", Sources.registers, "Paste register" },
}
for _, mapping in ipairs(maps) do
	vim.keymap.set("n", "<leader>s" .. mapping[1], mapping[2], { desc = mapping[3] })
end

vim.ui.select = _G._my_picker.select
