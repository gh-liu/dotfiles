-- Quickfix and location-list formatting, including Fugitive and LSP entries.
-- Syntax highlighting lives in after/syntax/qf.vim.
if vim.g.loaded_quickfixtextfunc ~= nil then
	return
end
vim.g.loaded_quickfixtextfunc = true

local api, fn = vim.api, vim.fn

local HOME = vim.env.HOME and vim.env.HOME:gsub("/+$", "") or nil
local SEP = "│"
local STAGE_LABELS = { ["0"] = "INDEX", ["1"] = "BASE", ["2"] = "TARGET", ["3"] = "MERGE" }

local function shorten_home(path)
	if HOME and HOME ~= "" and (path == HOME or vim.startswith(path, HOME .. "/")) then
		return "~" .. path:sub(#HOME + 1)
	end
	return path
end

local function tail_by_width(str, target_width)
	if target_width <= 0 then
		return ""
	end
	if str:match("^[ -~]*$") then
		return str:sub(-target_width)
	end
	local pos, width, start_byte = #str, 0, #str + 1
	while pos >= 1 do
		local char_start = pos + vim.str_utf_start(str, pos)
		local ch_w = api.nvim_strwidth(str:sub(char_start, pos))
		if width + ch_w > target_width then
			break
		end
		width, start_byte, pos = width + ch_w, char_start, char_start - 1
	end
	return string.rep(" ", target_width - width) .. str:sub(start_byte)
end

local function get_bufname(cache, bufnr)
	if bufnr <= 0 then
		return ""
	end
	local name = cache[bufnr]
	if name == nil then
		name = fn.bufname(bufnr)
		cache[bufnr] = name
	end
	return name
end

local function format_qualifier(prefix, include_ref)
	if include_ref and prefix.ref then
		return prefix.ref .. "(" .. prefix.qualifier .. ")"
	end
	return prefix.qualifier
end

local function format_prefix(prefix, limit)
	local full_w = api.nvim_strwidth(prefix.full)
	if not limit or full_w <= limit then
		local out = prefix.full
		if limit and full_w < limit then
			out = out .. string.rep(" ", limit - full_w)
		end
		return out
	end

	local qual_w = prefix.qualifier and api.nvim_strwidth(prefix.qualifier) or 0
	local full_qual_w = (prefix.ref and (api.nvim_strwidth(prefix.ref) + 2) or 0) + qual_w
	if prefix.qualifier and prefix.path and limit > full_qual_w + 4 then
		return format_qualifier(prefix, true) .. ":…" .. tail_by_width(prefix.path, limit - full_qual_w - 2)
	elseif prefix.qualifier and prefix.path and limit > qual_w + 4 then
		return format_qualifier(prefix, false) .. ":…" .. tail_by_width(prefix.path, limit - qual_w - 2)
	end
	return "…" .. tail_by_width(prefix.full, limit - 1)
end

-- Section: Fugitive helpers

local function parse_git_status(text)
	return vim.trim(text or ""):match("^([MADRCUTBX]%d*)%s*$")
end

local function extract_peer(item, ctx_item)
	local diff = type(ctx_item) == "table" and ctx_item.diff
	if type(diff) == "table" and #diff == 1 and type(diff[1]) == "table" and type(diff[1].filename) == "string" then
		return diff[1].filename
	end
	local peer = type(item.user_data) == "table" and item.user_data.fugitive_peer
	if type(peer) == "string" and peer ~= "" then
		return peer
	end
end

local function lookup_commit_ref(ref_cache, dir, sha)
	if not ref_cache or not dir or dir == "" then
		return nil
	end
	local refs = ref_cache[dir]
	if refs == nil then
		if fn.exists("*FudiffRepoRefs") == 1 then
			local ok, res = pcall(fn.FudiffRepoRefs, dir)
			refs = (ok and type(res) == "table") and res or false
		else
			refs = false
		end
		ref_cache[dir] = refs
	end
	if not refs then
		return nil
	end
	local entry = refs[sha]
	if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
		return entry.name
	elseif type(entry) == "string" and entry ~= "" then
		return entry
	end
end

local function parse_fugitive_prefix(module, bufname, ref_cache)
	if vim.startswith(bufname, "fugitive://") and fn.exists("*FugitiveParse") == 1 then
		local ok, parsed = pcall(fn.FugitiveParse, bufname)
		local rev, dir = ok and parsed[1] or "", ok and parsed[2] or ""
		local target, target_path = rev:match("^(%x+):(.+)$")
		if target and (#target == 40 or #target == 64) then
			local q = target:sub(1, 7)
			local ref = lookup_commit_ref(ref_cache, dir, target)
			local full = ref and (ref .. "(" .. q .. "):" .. target_path) or (q .. ":" .. target_path)
			return { ref = ref, qualifier = q, path = target_path, full = full }
		end
		local stage, stage_path = rev:match("^:([0-3]):(.+)$")
		if stage and STAGE_LABELS[stage] then
			local q = STAGE_LABELS[stage]
			return { qualifier = q, path = stage_path, full = q .. ":" .. stage_path }
		end
		if (#rev == 40 or #rev == 64) and rev:match("^%x+$") then
			local reflog = module:match("^([^%s:]+@{%d+})$")
			if reflog then
				return { qualifier = reflog, full = reflog }
			end
			local mod_hash = module:match("^(%x+)$")
			local q = (mod_hash and #mod_hash ~= 40 and #mod_hash ~= 64) and mod_hash or rev:sub(1, 7)
			return { qualifier = q, full = q }
		end
	end
	local hash, ancestry, path = module:match("^(%x+)([~^%d]*):(.*)$")
	if hash then
		local q = hash:sub(1, 7) .. ancestry
		return { qualifier = q, path = path, full = q .. ":" .. path }
	end
	local mod_stage, mod_path = module:match("^:([0-3]):(.+)$")
	if mod_stage and STAGE_LABELS[mod_stage] then
		local q = STAGE_LABELS[mod_stage]
		return { qualifier = q, path = mod_path, full = q .. ":" .. mod_path }
	end
end

local function resolve_fugitive_prefix(item, raw_fname, state)
	if #item.module > 0 or vim.startswith(raw_fname, "fugitive://") then
		return parse_fugitive_prefix(item.module, raw_fname, state and state.ref_cache or nil)
	end
end

local function is_difftool_title(title)
	return title:match("^:Git%s+.*difftool") ~= nil or title:match("^:Git%s+.*mergetool") ~= nil
end

local function split_status_badge(text)
	local status = parse_git_status(text) or vim.trim(text or "")
	local kind, pct = status:match("^([RC])(%d+)$")
	if kind then
		return kind, tostring(tonumber(pct)) .. "%"
	end
	return status, nil
end

-- Section: Select a renderer

local function match_fugitive_renderer(scan, items, bufnames)
	if not scan.has_valid then
		return nil, nil
	end

	local has_fugitive, has_log = false, false
	local all_status = not scan.has_pos
	local all_unmerged = all_status
	local worktree_path
	local ctx_items = scan.ctx_items

	for i, item in ipairs(items) do
		if item.valid == 1 then
			local text = vim.trim(item.text or "")
			local bufname = get_bufname(bufnames, item.bufnr)
			local is_fug_buf = vim.startswith(bufname, "fugitive://")
			if is_fug_buf or extract_peer(item, ctx_items and ctx_items[i]) then
				has_fugitive = true
			elseif not worktree_path and bufname ~= "" then
				worktree_path = bufname
			end
			if is_fug_buf and (text:match("^%d%d%d%d%-%d%d%-%d%d ") or bufname:match("^fugitive://.*//%x+$")) then
				has_log = true
			end
			if all_status then
				local status = parse_git_status(text)
				if not status then
					all_status, all_unmerged = false, false
				elseif status ~= "U" then
					all_unmerged = false
				end
			end
		end
	end

	-- 1. fugitive_status
	if all_status then
		local filtered_mergetool = scan.title:match("^:[CL]filter") ~= nil
			and all_unmerged
			and worktree_path ~= nil
			and fn.exists("*FugitiveExtractGitDir") == 1
			and (select(2, pcall(fn.FugitiveExtractGitDir, worktree_path)) or "") ~= ""
		if is_difftool_title(scan.title) or has_fugitive or filtered_mergetool then
			return {
				name = "fugitive_status",
				dedup_qualifier = true,
				status_left = true,
				resolve_prefix = resolve_fugitive_prefix,
				format_item = function(item, idx, prefix, text, layout, state)
					local status, pct = split_status_badge(text)
					local pad = (layout.status_max or 1) - api.nvim_strwidth(status)
					local line = status .. string.rep(" ", (pad > 0 and pad or 0) + 2) .. format_prefix(prefix)
					if status:sub(1, 1) == "R" or status:sub(1, 1) == "C" then
						local peer = extract_peer(item, state.ctx_items and state.ctx_items[idx])
						local old = peer
							and (peer:match("^fugitive://.*//[^/]+/(.+)$") or shorten_home(fn.fnamemodify(peer, ":.")))
						if old and old ~= "" and old ~= (prefix.path or prefix.full) then
							line = line .. "  ← " .. old .. (pct and (" (" .. pct .. ")") or "")
						elseif pct then
							line = line .. "  (" .. pct .. ")"
						end
					end
					return line
				end,
			}, { ctx_items = ctx_items, ref_cache = {} }
		end
	end

	-- 2. fugitive_log
	if scan.title:match("^:0?,?%d*G[cl]log%f[%A]") ~= nil or has_log then
		return { name = "fugitive_log", resolve_prefix = resolve_fugitive_prefix }, {}
	end

	-- 3. fugitive_difftool
	if is_difftool_title(scan.title) or has_fugitive then
		return { name = "fugitive_difftool", dedup_qualifier = true, resolve_prefix = resolve_fugitive_prefix },
			{ ref_cache = {} }
	end

	return nil, nil
end

local default_renderer = { name = "default" }

local function maybe_fugitive_list(title, items, bufnames, ctx_items)
	if
		title:match("^:Git%s+")
		or title:match("^:0?,?%d*G[cl]log%f[%A]")
		or title:match("^:[CL]filter")
		or title:match("^:G[cl]stash")
	then
		return true
	end
	for i, item in ipairs(items) do
		if item.valid == 1 then
			if vim.startswith(get_bufname(bufnames, item.bufnr), "fugitive://") then
				return true
			end
			if type(item.user_data) == "table" and item.user_data.fugitive_peer then
				return true
			end
			local ctx = ctx_items and ctx_items[i]
			if type(ctx) == "table" and type(ctx.diff) == "table" then
				return true
			end
		end
	end
	return false
end

local function analyze_list(qf, bufnames)
	local items = qf.items or {}
	local ctx_items = type(qf.context) == "table" and type(qf.context.items) == "table" and qf.context.items or nil
	if ctx_items and #ctx_items ~= #items then
		ctx_items = nil
	end
	local scan = {
		title = type(qf.title) == "string" and qf.title or "",
		ctx_items = ctx_items,
		has_valid = false,
		has_pos = false,
		has_text = false,
	}

	for _, item in ipairs(items) do
		if item.valid == 1 then
			scan.has_valid = true
			if (item.lnum or 0) > 0 or (item.col or 0) > 0 then
				scan.has_pos = true
			end
			if vim.trim(item.text or "") ~= "" then
				scan.has_text = true
			end
		end
	end

	if scan.has_valid and maybe_fugitive_list(scan.title, items, bufnames, ctx_items) then
		local fug_renderer, fug_state = match_fugitive_renderer(scan, items, bufnames)
		if fug_renderer then
			return { renderer = fug_renderer, state = fug_state, has_pos = scan.has_pos, has_text = scan.has_text }
		end
	end

	return { renderer = default_renderer, state = {}, has_pos = scan.has_pos, has_text = scan.has_text }
end

local function resolve_prefixes(item, meta, bufnames)
	if item.valid ~= 1 then
		return nil
	end
	local raw = get_bufname(bufnames, item.bufnr)
	local mod = meta.renderer.resolve_prefix and meta.renderer.resolve_prefix(item, raw, meta.state) or nil
	if mod then
		return mod
	end
	if #item.module > 0 then
		return { path = item.module, full = item.module }
	end
	if item.bufnr > 0 then
		local display = raw == "" and "[No Name]" or shorten_home(raw)
		return { path = display, full = display }
	end
end

local function deduplicate_uniform_qualifier(items, prefixes)
	local shared_ref, shared_qual, has_any
	for i, item in ipairs(items) do
		if item.valid == 1 then
			local p = prefixes[i]
			if not p or not p.qualifier or not p.path then
				return nil
			end
			if not has_any then
				shared_ref, shared_qual, has_any = p.ref, p.qualifier, true
			elseif p.ref ~= shared_ref or p.qualifier ~= shared_qual then
				return nil
			end
		end
	end
	if not has_any then
		return nil
	end
	for i, item in ipairs(items) do
		if item.valid == 1 then
			local p = prefixes[i]
			prefixes[i] = { path = p.path, full = p.path }
		end
	end
	return shared_ref and (shared_ref .. "(" .. shared_qual .. ")") or shared_qual
end

local function list_layout(items, meta, bufnames)
	local prefixes = {}
	local lnum_max, col_max, max_w = 1, 1, 0
	local status_max = meta.renderer.status_left and 1 or nil
	for i, item in ipairs(items) do
		if meta.has_pos then
			local lnum = item.lnum > 99999 and -1 or item.lnum
			local col = item.col > 999 and -1 or item.col
			lnum_max = math.max(lnum_max, #tostring(lnum))
			col_max = math.max(col_max, #tostring(col))
		end
		if status_max and item.valid == 1 then
			local status = split_status_badge(item.text)
			status_max = math.max(status_max, api.nvim_strwidth(status))
		end
		prefixes[i] = resolve_prefixes(item, meta, bufnames)
	end
	local shared_qualifier = meta.renderer.dedup_qualifier and deduplicate_uniform_qualifier(items, prefixes) or nil
	if not status_max and (meta.has_pos or meta.has_text) then
		for i = 1, #items do
			local prefix = prefixes[i]
			if prefix then
				max_w = math.max(max_w, api.nvim_strwidth(prefix.full))
			end
		end
	end
	local limit
	if max_w > 0 then
		limit = math.min(math.max(20, math.floor(vim.o.columns * 0.3)), max_w)
		if limit > 31 then
			limit = math.min(66, max_w)
		end
	end
	local layout = {
		has_prefix = next(prefixes) ~= nil,
		with_text = meta.has_text or meta.has_pos,
		pos_fmt = meta.has_pos and (" |%" .. lnum_max .. "d:%-" .. col_max .. "d|") or nil,
		limit = limit,
		status_max = status_max,
		shared_qualifier = shared_qualifier,
		renderer = meta.renderer.name,
	}
	return layout, prefixes
end

local function render_range(items, start_idx, end_idx, meta, layout, prefixes)
	local lines = {}
	for idx = start_idx, end_idx do
		local item = items[idx]
		if item.valid ~= 1 or not layout.has_prefix then
			lines[#lines + 1] = item.text or ""
		else
			local prefix = prefixes[idx] or { full = "" }
			local text = vim.trim(item.text or "")
			local qtype = item.type == "" and "" or item.type:sub(1, 1):upper()

			if meta.renderer.format_item then
				lines[#lines + 1] = meta.renderer.format_item(item, idx, prefix, text, layout, meta.state)
			elseif not layout.with_text then
				lines[#lines + 1] = format_prefix(prefix)
			else
				local parts = { format_prefix(prefix, layout.limit) }
				if not layout.pos_fmt then
					parts[#parts + 1] = " " .. SEP
				else
					parts[#parts + 1] =
						layout.pos_fmt:format(item.lnum > 99999 and -1 or item.lnum, item.col > 999 and -1 or item.col)
				end
				if qtype ~= "" then
					parts[#parts + 1] = " " .. qtype
				end
				parts[#parts + 1] = " " .. text
				lines[#lines + 1] = table.concat(parts)
			end
		end
	end
	return lines
end

-- Section: Realign existing rows when streaming appends widen the layout

local last_layouts, pending_redraw = {}, {}

local function get_list(is_loclist, win, what)
	return is_loclist and fn.getloclist(win, what) or fn.getqflist(what)
end

local function redraw_after_append(buf, id, is_loclist, win)
	if pending_redraw[buf] == id then
		return
	end
	pending_redraw[buf] = id
	vim.schedule(function()
		if pending_redraw[buf] ~= id then
			return
		end
		pending_redraw[buf] = nil
		local function redraw()
			local qf = get_list(is_loclist, 0, { id = 0, nr = 0, qfbufnr = 1, quickfixtextfunc = 1 })
			if qf.id ~= id or qf.qfbufnr ~= buf or qf.quickfixtextfunc ~= "" then
				return
			end
			local views = {}
			for _, w in ipairs(fn.win_findbuf(buf)) do
				views[w] = api.nvim_win_call(w, fn.winsaveview)
			end
			vim.cmd("silent " .. qf.nr .. (is_loclist and "lhistory" or "chistory"))
			for w, view in pairs(views) do
				if api.nvim_win_is_valid(w) and api.nvim_win_get_buf(w) == buf then
					api.nvim_win_call(w, function()
						fn.winrestview(view)
					end)
				end
			end
		end
		if is_loclist then
			local locwin = fn.win_findbuf(buf)[1] or win
			if api.nvim_win_is_valid(locwin) then
				api.nvim_win_call(locwin, redraw)
			end
		else
			redraw()
		end
	end)
end

---@param info table
---@return string[]
local function textfunc(info)
	local is_loclist = info.quickfix == 0
	local qf = get_list(is_loclist, info.winid, { id = info.id, title = 1, context = 1, items = 1, qfbufnr = 1 })
	local buf, items, bufnames = qf.qfbufnr, qf.items or {}, {}
	local meta = analyze_list(qf, bufnames)
	local layout, prefixes = list_layout(items, meta, bufnames)
	local lines = render_range(items, info.start_idx, info.end_idx, meta, layout, prefixes)
	if qf.id and qf.id > 0 and buf and buf > 0 then
		local prev = last_layouts[buf]
		if info.start_idx == 1 then
			pending_redraw[buf] = nil
		elseif not prev or prev.id ~= qf.id or not vim.deep_equal(prev.layout, layout) then
			redraw_after_append(buf, qf.id, is_loclist, info.winid)
		end
		last_layouts[buf] = { id = qf.id, layout = layout }
	end
	return lines
end

vim.o.quickfixtextfunc = textfunc
api.nvim_create_autocmd("BufWipeout", {
	group = api.nvim_create_augroup("liu/quickfixtextfunc", { clear = true }),
	callback = function(ev)
		last_layouts[ev.buf], pending_redraw[ev.buf] = nil, nil
	end,
})
