-- quickfixtextfunc.lua - Unified quickfix/loclist formatter and highlighter
-- 1. Single-source formatting and highlighting; cached layouts avoid rescanning on redraw.
-- 2. UTF-8 display-width alignment, directory dimming, consecutive same-file dimming,
--    position-less `│` separator, and severity badges (E/W/I/N/H).
-- 3. Pluggable renderers (first match wins): fugitive_status, fugitive_log,
--    fugitive_difftool, lsp, default.
if vim.g.loaded_quickfixtextfunc ~= nil then
	return
end
vim.g.loaded_quickfixtextfunc = true

local api, fn = vim.api, vim.fn
local HOME = vim.env.HOME and vim.env.HOME:gsub("/+$", "") or nil

local STAGE_LABELS = { ["0"] = "INDEX", ["1"] = "BASE", ["2"] = "TARGET", ["3"] = "MERGE" }
local REF_KIND_HL = {
	head = "Keyword",
	tag = "Type",
	branch = "Function",
	remote = "Function",
	stash = "Title",
}
local STATUS_HL = {
	A = "Added", D = "Removed", M = "Changed", T = "Changed",
	R = "DiagnosticInfo", C = "DiagnosticInfo", U = "DiagnosticError",
	B = "DiagnosticWarn", X = "DiagnosticWarn",
}
local QTYPE_HL = {
	E = "DiagnosticError", W = "DiagnosticWarn", I = "DiagnosticInfo",
	N = "DiagnosticHint", H = "DiagnosticHint",
}
local SYMBOL_KIND_HL = {
	Function = "Function", Method = "Function", Constructor = "Function",
	Class = "Type", Struct = "Type", Interface = "Type", Enum = "Type", TypeParameter = "Type",
	Field = "Constant", Property = "Constant", Variable = "Constant", Constant = "Constant", EnumMember = "Constant",
	Module = "Include", Namespace = "Include", Package = "Include",
	Keyword = "Keyword", Operator = "Operator", String = "String", Number = "Number", Boolean = "Boolean",
}

local SEP = "│"
local BASE_PRIO = vim.hl.priorities.syntax + 5
local DETAIL_PRIO = vim.hl.priorities.syntax + 10

-- Section: Read paths and Git metadata

local function shorten_home(path)
	if HOME and HOME ~= "" and (path == HOME or vim.startswith(path, HOME .. "/")) then
		return "~" .. path:sub(#HOME + 1)
	end
	return path
end

local function parse_git_status(text)
	local s = vim.trim(text or "")
	if s:match("^[ADMTUXB]$") or s:match("^[RC]%d*$") or (#s <= 4 and s:match("^[ADMTUXB][ADMTUXB]+$")) then
		return s
	end
end

local function extract_peer(item, ctx_item)
	local diff = type(ctx_item) == "table" and type(ctx_item.diff) == "table" and ctx_item.diff
	if diff and #diff == 1 and type(diff[1]) == "table" and type(diff[1].filename) == "string" and diff[1].filename ~= "" then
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
		return entry.name, REF_KIND_HL[entry.kind] or "Function"
	elseif type(entry) == "string" and entry ~= "" then
		return entry, "Function"
	end
end

local function parse_fugitive_prefix(module, bufname, ref_cache)
	if vim.startswith(bufname, "fugitive://") then
		local dir, target, target_path = bufname:match("^fugitive://(.+)//(%x+)/(.+)$")
		if target and (#target == 40 or #target == 64) then
			local q = target:sub(1, 7)
			local unescaped_dir = dir:find("%%", 1, true)
					and dir:gsub("%%(%x%x)", function(h)
						return string.char(tonumber(h, 16))
					end)
				or dir
			local ref, ref_hl = lookup_commit_ref(ref_cache, unescaped_dir, target)
			local full = ref and (ref .. "(" .. q .. "):" .. target_path) or (q .. ":" .. target_path)
			return {
				ref = ref,
				ref_hl = ref_hl,
				qualifier = q,
				qualifier_hl = "Number",
				path = target_path,
				full = full,
			}
		end
		local stage, stage_path = bufname:match("^fugitive://.*//([0-3])/(.+)$")
		if stage and STAGE_LABELS[stage] then
			local q = STAGE_LABELS[stage]
			return { qualifier = q, qualifier_hl = "Title", path = stage_path, full = q .. ":" .. stage_path }
		end
		local commit = bufname:match("^fugitive://.*//(%x+)$")
		if commit and (#commit == 40 or #commit == 64) then
			local reflog = module:match("^([^%s:]+@{%d+})$")
			if reflog then
				return { qualifier = reflog, qualifier_hl = "Title", full = reflog }
			end
			local mod_hash = module:match("^(%x+)$")
			local q = (mod_hash and #mod_hash ~= 40 and #mod_hash ~= 64) and mod_hash or commit:sub(1, 7)
			return { qualifier = q, qualifier_hl = "Number", full = q }
		end
	end
	local hash, ancestry, path = module:match("^(%x+)([~^%d]*):(.*)$")
	if hash then
		local q = hash:sub(1, 7) .. ancestry
		return { qualifier = q, qualifier_hl = "Number", path = path, full = q .. ":" .. path }
	end
	local mod_stage, mod_path = module:match("^:([0-3]):(.+)$")
	if mod_stage and STAGE_LABELS[mod_stage] then
		local q = STAGE_LABELS[mod_stage]
		return { qualifier = q, qualifier_hl = "Title", path = mod_path, full = q .. ":" .. mod_path }
	end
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

-- Section: Highlight entry details

local function highlight_col_range(span, item, text, base_col, trimmed_lead)
	if item.type ~= "" or item.vcol == 1 then
		return
	end
	local col, end_col = item.col or 0, item.end_col or 0
	if col <= 0 or end_col <= col or ((item.end_lnum or 0) > 0 and item.end_lnum ~= item.lnum) then
		return
	end
	local s, e = (col - 1) - trimmed_lead, (end_col - 1) - trimmed_lead
	if s >= 0 and e > s and e <= #text then
		span(base_col + s, base_col + e, "PmenuMatch")
	end
end

local function highlight_git_refs(span, msg, base_col, min_paren_pos)
	local paren_pos, inner = msg:match(" ()%(([^()]+)%)$")
	if not paren_pos or paren_pos <= min_paren_pos or inner == "" then
		return
	end

	local tokens, pos = {}, 1
	while pos <= #inner do
		local sep_s, sep_e = inner:find(", ", pos, true)
		local tok = inner:sub(pos, sep_s and (sep_s - 1) or #inner)
		if
			tok ~= "HEAD"
			and not tok:match("^HEAD %-> [^%s,()]+$")
			and not tok:match("^tag: [^%s,()]+$")
			and (tok:match("^#?%d+$") or not tok:match("^[^%s,:()]+$"))
		then
			return
		end
		tokens[#tokens + 1] = { pos = pos, tok = tok, sep_s = sep_s }
		if not sep_e then
			break
		end
		pos = sep_e + 1
	end

	span(base_col + paren_pos - 1, base_col + paren_pos, "Delimiter")
	span(base_col + #msg - 1, base_col + #msg, "Delimiter")
	for _, entry in ipairs(tokens) do
		local s = base_col + paren_pos + entry.pos - 1
		local e = s + #entry.tok
		if entry.tok == "HEAD" then
			span(s, e, "Keyword")
		elseif entry.tok:match("^HEAD %-> ") then
			span(s, s + 8, "Keyword")
			span(s + 8, e, "Function")
		elseif entry.tok:match("^tag: ") then
			span(s, e, "Type")
		else
			span(s, e, "Function")
		end
		if entry.sep_s then
			local sep_col = base_col + paren_pos + entry.sep_s - 1
			span(sep_col, sep_col + 2, "Delimiter")
		end
	end
end

local function highlight_log_text(span, body, base_col, author_width)
	if body == "" then
		return
	end
	local msg_end = #body
	local hunk_s = body:find(" @@+ ")
	if hunk_s then
		span(base_col + hunk_s, base_col + #body, "Comment")
		msg_end = hunk_s - 1
	end

	local msg, subject_start = body:sub(1, msg_end), 1
	if msg:match("^%d%d%d%d%-%d%d%-%d%d ") then
		span(base_col, base_col + 10, "Number")
		subject_start = 12
		if author_width and author_width > 0 then
			local pos, w = 12, 0
			while pos <= #msg and w < author_width do
				local clen = vim.str_utf_end(msg, pos) + 1
				w = w + api.nvim_strwidth(msg:sub(pos, pos + clen - 1))
				pos = pos + clen
			end
			if w == author_width and (pos > #msg or msg:sub(pos, pos) == " ") then
				local author = msg:sub(12, pos - 1):gsub("%s+$", "")
				if author ~= "" then
					span(base_col + 11, base_col + 11 + #author, "String")
				end
				subject_start = pos + 1
			end
		end
	end
	highlight_git_refs(span, msg, base_col, subject_start)
end

local function highlight_diffstat_text(span, body, base_col)
	local plus, gap, minus = body:match("^(%+%d+)(%s+)(%-%d+)$")
	if plus then
		span(base_col, base_col + #plus, "Added")
		local m = base_col + #plus + #gap
		return span(m, m + #minus, "Removed")
	end
	if body == "Binary file" or body:match("^Bin %d+ %-> ") then
		return span(base_col, base_col + #body, "Comment")
	end
	local num, ngap, graph = body:match("^(%d+)(%s+)([+-]+)$")
	if num then
		span(base_col, base_col + #num, "Number")
		local g = base_col + #num + #ngap
		local plus_run = graph:match("^(%+*)")
		if #plus_run > 0 then
			span(g, g + #plus_run, "Added")
		end
		local minus_run = graph:match("(%-*)$")
		if #minus_run > 0 then
			span(g + #graph - #minus_run, g + #graph, "Removed")
		end
	end
end

-- Section: Select an entry renderer (first match wins)

local function resolve_fugitive_prefix(item, raw_fname, state)
	if #item.module > 0 or vim.startswith(raw_fname, "fugitive://") then
		return parse_fugitive_prefix(item.module, raw_fname, state and state.ref_cache or nil)
	end
end

local function is_difftool_title(title)
	return title:match("^:Git%s+.*difftool") ~= nil or title:match("^:Git%s+.*mergetool") ~= nil
end

local emit_prefix

local function split_status_badge(text)
	local status = parse_git_status(text) or vim.trim(text or "")
	local kind, pct = status:match("^([RC])(%d+)$")
	if kind then
		return kind, tostring(tonumber(pct)) .. "%"
	end
	return status, nil
end

local renderers = {
	{
		name = "fugitive_status",
		dedup_qualifier = true,
		status_left = true,
		match = function(_, scan)
			if not (scan.has_valid and not scan.has_pos and scan.all_status) then
				return nil
			end
			local filtered_mergetool = scan.title:match("^:[CL]filter") ~= nil
				and scan.all_unmerged
				and scan.worktree_path ~= nil
				and fn.exists("*FugitiveExtractGitDir") == 1
				and (select(2, pcall(fn.FugitiveExtractGitDir, scan.worktree_path)) or "") ~= ""
			if is_difftool_title(scan.title) or scan.has_fugitive or filtered_mergetool then
				return { ctx_items = scan.ctx_items, ref_cache = {} }
			end
		end,
		resolve_prefix = resolve_fugitive_prefix,
		emit_item = function(emit, _, item, idx, prefix, text, dim_repeated, layout, state)
			local status, pct = split_status_badge(text)
			local hl = status:find("U", 1, true) and "DiagnosticError" or (STATUS_HL[status:sub(1, 1)] or "Normal")
			emit(status, hl)
			local pad = (layout.status_max or 1) - api.nvim_strwidth(status)
			emit(string.rep(" ", (pad > 0 and pad or 0) + 2))
			emit_prefix(emit, prefix, nil, dim_repeated)
			if status:sub(1, 1) == "R" or status:sub(1, 1) == "C" then
				local peer = extract_peer(item, state.ctx_items and state.ctx_items[idx])
				local old = peer and (peer:match("^fugitive://.*//[^/]+/(.+)$") or shorten_home(fn.fnamemodify(peer, ":.")))
				if old and old ~= "" and old ~= (prefix.path or prefix.full) then
					emit("  ")
					emit("← " .. old .. (pct and (" (" .. pct .. ")") or ""), "Comment")
				elseif pct then
					emit("  ")
					emit("(" .. pct .. ")", "Comment")
				end
			end
		end,
	},
	{
		name = "fugitive_log",
		match = function(_, scan)
			if scan.has_valid and (scan.title:match("^:0?,?%d*G[cl]log%f[%A]") ~= nil or scan.has_log) then
				local fmt = vim.g.fugitive_summary_format
				local w = type(fmt) == "string" and fmt:match("^%%as %%<%(?(%d+)[^%)]*%)%%an%s")
				return { author_width = w and tonumber(w) or nil }
			end
		end,
		resolve_prefix = resolve_fugitive_prefix,
		emit_text = function(emit, span, _, _, _, text, _, has_pos, state)
			local base_col = emit(text, not has_pos and "Normal" or nil, BASE_PRIO)
			highlight_log_text(span, text, base_col, state.author_width)
		end,
	},
	{
		name = "fugitive_difftool",
		dedup_qualifier = true,
		match = function(_, scan)
			if scan.has_valid and (is_difftool_title(scan.title) or scan.has_fugitive) then
				return { ref_cache = {} }
			end
		end,
		resolve_prefix = resolve_fugitive_prefix,
		emit_text = function(emit, span, item, _, _, text, trimmed_lead, has_pos)
			local base_col = emit(text, not has_pos and "Normal" or nil, BASE_PRIO)
			if not has_pos then
				highlight_diffstat_text(span, text, base_col)
			else
				highlight_col_range(span, item, text, base_col, trimmed_lead)
			end
		end,
	},
	{
		name = "lsp",
		match = function(qf, scan)
			local method = scan.has_valid and type(qf.context) == "table" and qf.context.method
			if type(method) == "string" and (vim.startswith(method, "textDocument/") or vim.startswith(method, "workspace/")) then
				return { is_symbol = method:find("Symbol", 1, true) ~= nil }
			end
		end,
		emit_text = function(emit, span, item, _, _, text, trimmed_lead, has_pos, state)
			local base_col = emit(text, not has_pos and "Normal" or nil, BASE_PRIO)
			if state.is_symbol then
				local kind = text:match("^%[(%a+)%]")
				if kind then
					span(base_col, base_col + 1, "Delimiter")
					span(base_col + 1, base_col + 1 + #kind, SYMBOL_KIND_HL[kind] or "Special")
					span(base_col + 1 + #kind, base_col + 2 + #kind, "Delimiter")
				end
			else
				highlight_col_range(span, item, text, base_col, trimmed_lead)
			end
		end,
	},
	{
		name = "default",
		match = function()
			return {}
		end,
		emit_text = function(emit, span, item, _, _, text, trimmed_lead, has_pos)
			local base_col = emit(text, not has_pos and "Normal" or nil, BASE_PRIO)
			highlight_col_range(span, item, text, base_col, trimmed_lead)
		end,
	},
}

-- Section: Analyze the list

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
		has_fugitive = false,
		has_log = false,
		all_status = true,
		all_unmerged = true,
		worktree_path = nil,
	}

	for i, item in ipairs(qf.items or {}) do
		if item.valid == 1 then
			scan.has_valid = true
			if (item.lnum or 0) > 0 or (item.col or 0) > 0 then
				scan.has_pos = true
			end
			local text = vim.trim(item.text or "")
			if text ~= "" then
				scan.has_text = true
			end
			local bufname = get_bufname(bufnames, item.bufnr)
			local is_fug_buf = vim.startswith(bufname, "fugitive://")
			if is_fug_buf or extract_peer(item, ctx_items and ctx_items[i]) then
				scan.has_fugitive = true
			elseif not scan.worktree_path and bufname ~= "" then
				scan.worktree_path = bufname
			end
			if is_fug_buf and (text:match("^%d%d%d%d%-%d%d%-%d%d ") or bufname:match("^fugitive://.*//%x+$")) then
				scan.has_log = true
			end
			if scan.all_status then
				local status = not scan.has_pos and parse_git_status(text) or nil
				if not status then
					scan.all_status, scan.all_unmerged = false, false
				elseif status ~= "U" then
					scan.all_unmerged = false
				end
			end
		end
	end

	for _, renderer in ipairs(renderers) do
		local state = renderer.match(qf, scan)
		if state ~= nil then
			return { renderer = renderer, state = state, has_pos = scan.has_pos, has_text = scan.has_text }
		end
	end
end

-- Section: Lay out and format entries

local function emit_path(emit, path, dim_all)
	if path == "" then
		return
	elseif dim_all then
		return emit(path, "NonText")
	end
	local dir, base = path:match("^(.*/)([^/]+)$")
	if dir and base then
		emit(dir, "NonText")
		emit(base, "Directory")
	elseif vim.startswith(path, "…") then
		emit("…", "NonText")
		emit(path:sub(#"…" + 1), "Directory")
	else
		emit(path, "Directory")
	end
end

local function emit_qualifier(emit, prefix, dim_repeated, include_ref)
	local qual_hl = dim_repeated and "NonText" or prefix.qualifier_hl
	local delim_hl = dim_repeated and "NonText" or "Delimiter"
	if include_ref and prefix.ref then
		emit(prefix.ref, dim_repeated and "NonText" or prefix.ref_hl)
		emit("(", delim_hl)
		emit(prefix.qualifier, qual_hl)
		emit(")", delim_hl)
	else
		emit(prefix.qualifier, qual_hl)
	end
end

emit_prefix = function(emit, prefix, limit, dim_repeated)
	local full_w = api.nvim_strwidth(prefix.full)
	local colon_hl = dim_repeated and "NonText" or "Delimiter"

	if not limit or full_w <= limit then
		if prefix.qualifier then
			emit_qualifier(emit, prefix, dim_repeated, true)
			if prefix.path then
				emit(":", colon_hl)
				emit_path(emit, prefix.path, dim_repeated)
			end
		else
			emit_path(emit, prefix.full, dim_repeated)
		end
		if limit and full_w < limit then
			emit(string.rep(" ", limit - full_w))
		end
		return
	end

	local qual_w = prefix.qualifier and api.nvim_strwidth(prefix.qualifier) or 0
	local full_qual_w = (prefix.ref and (api.nvim_strwidth(prefix.ref) + 2) or 0) + qual_w
	if prefix.qualifier and prefix.path and limit > full_qual_w + 4 then
		emit_qualifier(emit, prefix, dim_repeated, true)
		emit(":", colon_hl)
		emit_path(emit, "…" .. tail_by_width(prefix.path, limit - full_qual_w - 2), dim_repeated)
	elseif prefix.qualifier and prefix.path and limit > qual_w + 4 then
		emit_qualifier(emit, prefix, dim_repeated, false)
		emit(":", colon_hl)
		emit_path(emit, "…" .. tail_by_width(prefix.path, limit - qual_w - 2), dim_repeated)
	else
		emit_path(emit, "…" .. tail_by_width(prefix.full, limit - 1), dim_repeated)
	end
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
	local prev_bufnr, prev_full
	local previous = prefixes[start_idx - 1]
	if previous and previous.full ~= "" then
		prev_bufnr, prev_full = items[start_idx - 1].bufnr, previous.full
	end

	local lines, spans_by_idx = {}, {}
	for idx = start_idx, end_idx do
		local item = items[idx]
		local parts, col, spans = {}, 0, {}
		local function emit(str, hl, prio)
			local start_col = col
			if str ~= "" then
				parts[#parts + 1] = str
				col = start_col + #str
				if hl then
					spans[#spans + 1] = { start_col, col, hl, prio or DETAIL_PRIO }
				end
			end
			return start_col
		end
		local function span(s, e, hl, prio)
			if s < e then
				spans[#spans + 1] = { s, e, hl, prio or DETAIL_PRIO }
			end
		end

		if item.valid ~= 1 or not layout.has_prefix then
			emit(item.text or "")
			prev_bufnr, prev_full = nil, nil
		else
			local prefix = prefixes[idx] or { full = "" }
			local dim_repeated = prefix.path ~= nil
				and prefix.full ~= ""
				and prev_bufnr == item.bufnr
				and prev_full == prefix.full
			prev_bufnr, prev_full = item.bufnr, prefix.full

			local raw_text = item.text or ""
			local trimmed_lead = #(raw_text:match("^%s*") or "")
			local text = vim.trim(raw_text)
			local qtype = item.type == "" and "" or item.type:sub(1, 1):upper()

			if meta.renderer.emit_item then
				meta.renderer.emit_item(emit, span, item, idx, prefix, text, dim_repeated, layout, meta.state)
			elseif not layout.with_text then
				emit_prefix(emit, prefix, nil, dim_repeated)
			else
				emit_prefix(emit, prefix, layout.limit, dim_repeated)
				if not layout.pos_fmt then
					emit(" ")
					emit(SEP, "Delimiter")
				else
					emit(
						layout.pos_fmt:format(item.lnum > 99999 and -1 or item.lnum, item.col > 999 and -1 or item.col)
					)
				end
				if qtype ~= "" then
					emit(" ")
					emit(qtype, QTYPE_HL[qtype] or "Normal")
				end
				emit(" ")
				meta.renderer.emit_text(emit, span, item, idx, prefix, text, trimmed_lead, meta.has_pos, meta.state)
			end
		end

		lines[#lines + 1] = table.concat(parts)
		if #spans > 0 then
			spans_by_idx[idx] = spans
		end
	end
	return lines, spans_by_idx
end

local rendered, win_state, pending_redraw = {}, {}, {}
-- Section: Cache rendered entries and apply highlights

local hl_ns = api.nvim_create_namespace("liu/quickfixtextfunc")
local provider_registered = false

local function store_rendered(buf, id, changedtick, start_idx, lines, spans, layout)
	local entry = rendered[buf]
	if not entry or entry.id ~= id or start_idx == 1 then
		entry = { id = id, lines = {}, spans = {} }
		rendered[buf] = entry
	end
	entry.changedtick, entry.layout = changedtick, layout
	for offset, line in ipairs(lines) do
		local idx = start_idx + offset - 1
		entry.lines[idx] = line
		entry.spans[idx] = spans[idx]
	end
	return entry
end

local function get_list(is_loclist, win, what)
	return is_loclist and fn.getloclist(win, what) or fn.getqflist(what)
end

local function redraw_after_append(buf, id, is_loclist, win)
	if pending_redraw[buf] == id then
		return
	end
	pending_redraw[buf] = id
	-- Neovim only consumes the appended suffix here. Reselect the current
	-- history entry after the append finishes to refill the whole buffer.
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

local function ensure_provider()
	if provider_registered then
		return
	end
	provider_registered = true
	api.nvim_set_decoration_provider(hl_ns, {
		on_start = function()
			win_state = {}
		end,
		on_win = function(_, win, buf)
			if vim.bo[buf].buftype ~= "quickfix" then
				return false
			end
			local wininfo = fn.getwininfo(win)[1]
			local is_loclist = wininfo ~= nil and wininfo.loclist == 1
			local probe = get_list(is_loclist, win, { id = 0, changedtick = 1, quickfixtextfunc = 1 })
			if not probe or not probe.id or probe.id == 0 or (probe.quickfixtextfunc ~= nil and probe.quickfixtextfunc ~= "") then
				return false
			end

			local entry = rendered[buf]
			if not entry or entry.id ~= probe.id or entry.changedtick ~= probe.changedtick then
				local qf = get_list(is_loclist, win, { id = probe.id, changedtick = 1, title = 1, context = 1, items = 1 })
				local items, bufnames = qf.items or {}, {}
				local meta = analyze_list(qf, bufnames)
				local layout, prefixes = list_layout(items, meta, bufnames)
				local lines, spans = render_range(items, 1, #items, meta, layout, prefixes)
				entry = store_rendered(buf, qf.id, qf.changedtick or 0, 1, lines, spans, layout)
			end
			win_state[win] = entry
		end,
		on_line = function(_, win, buf, row)
			local entry = win_state[win]
			local idx = row + 1
			local spans = entry and entry.spans[idx]
			if not spans then
				return
			end
			local actual = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
			if not actual or entry.lines[idx] ~= actual then
				return
			end
			for _, s in ipairs(spans) do
				api.nvim_buf_set_extmark(buf, hl_ns, row, s[1], {
					end_col = s[2],
					hl_group = s[3],
					priority = s[4],
					ephemeral = true,
				})
			end
		end,
	})
end

-- Section: Register the formatter and highlight lifecycle

-- :h quickfix-window-function
local function quickfixTextFunc(info)
	ensure_provider()
	local is_loclist = info.quickfix == 0
	local qf = get_list(
		is_loclist,
		info.winid,
		{ id = info.id, changedtick = 1, title = 1, context = 1, items = 1, qfbufnr = 1 }
	)
	local buf, items, bufnames = qf.qfbufnr, qf.items or {}, {}
	local meta = analyze_list(qf, bufnames)
	local layout, prefixes = list_layout(items, meta, bufnames)
	local lines, spans = render_range(items, info.start_idx, info.end_idx, meta, layout, prefixes)
	if qf.id and qf.id > 0 and buf and buf > 0 then
		local entry = rendered[buf]
		if info.start_idx == 1 then
			pending_redraw[buf] = nil
		elseif not entry or entry.id ~= qf.id or not vim.deep_equal(entry.layout, layout) then
			redraw_after_append(buf, qf.id, is_loclist, info.winid)
		end
		store_rendered(buf, qf.id, qf.changedtick or 0, info.start_idx, lines, spans, layout)
	end
	return lines
end

-- Register provider lazily on first qf window (or immediately if reloading while qf is open).
local qf_group = api.nvim_create_augroup("liu/quickfixtextfunc", { clear = true })
api.nvim_create_autocmd("FileType", {
	group = qf_group,
	pattern = "qf",
	once = true,
	callback = ensure_provider,
})
api.nvim_create_autocmd("BufWipeout", {
	group = qf_group,
	callback = function(ev)
		rendered[ev.buf], pending_redraw[ev.buf] = nil, nil
	end,
})
for _, w in ipairs(api.nvim_list_wins()) do
	if vim.bo[api.nvim_win_get_buf(w)].buftype == "quickfix" then
		ensure_provider()
		break
	end
end

vim.o.quickfixtextfunc = quickfixTextFunc
