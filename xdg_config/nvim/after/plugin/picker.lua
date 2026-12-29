-- Native floating picker core and project sources.
--
-- Public API:
--   _G._my_picker.open(opts)
--   _G._my_picker.select(items, opts, on_choice)
--   _G._my_picker.close()
--   _G._my_picker.is_active()
--
-- Source contract:
--   source.items (table | fun(filter): table) or source.search(filter, done, stream) -> abort?
--     Static source.items functions are evaluated once per picker session and
--     then filtered from that snapshot; handle.refresh() does not reload them.
--     Async search either calls done(items) once for a snapshot result, or
--     uses stream.push(items) / stream.finish(meta?) / stream.fail(err?) for
--     incremental results (do not mix both modes in a single request).
--   source.show(item, width?) -> { { text, hl_group? }, ... } (optional rich row chunks)
--   source.format_item(item) -> string (optional plain text / match ordinal)
--   source.choose(item, ctx) / source.preview(buf, item, ctx) -> abort? (optional)
--     Preview callbacks may complete asynchronously through ctx helpers. A
--     returned function is called when that preview is replaced or closed.
--   source.allow_marked = true (opt-in to <M-CR> quickfix export)
--   source.path_filter = true (enable `{path}=GLOB` / `{path}!=GLOB` filters)
--
-- Path filters use Neovim's path glob matcher and are separated from the
-- source query by ` -- `:
--   {path}=*.lua -- TODO
--   {path}=src/**/*.go {path}!=vendor/** -- func
-- Positive filters are OR-ed; negative filters exclude matches. A glob without
-- `/` matches the basename; one with `/` matches the cwd-relative path. The
-- right-hand query keeps the source's normal semantics: static sources use the
-- fzf-like matcher, while Live Grep keeps rg regex/plain mode. In insert mode,
-- <C-g><C-f> completes `{path}=` / `{path}!=` on path-filter sources only.
--
-- Session owns the current query, selection, marks, and completion.
-- View owns the floats, scratch buffers, and where to show the current item.
-- Location keeps file/buffer identity and coordinates separate from row labels.
-- Preview owns content loading and syntax; Sources decide what each item represents.
-- EditorActions translates locations into Neovim jumps and quickfix entries.

if vim.g.loaded_picker ~= nil then
	return
end
vim.g.loaded_picker = true

local api = vim.api
local picker_display_limit = 2000
local stream_flush_ms = 24
local stream_flush_batch = 256

local function close_timer(timer)
	if not timer then
		return
	end
	if type(timer.stop) == "function" then
		pcall(timer.stop, timer)
	end
	if type(timer.close) == "function" and not timer:is_closing() then
		pcall(timer.close, timer)
	end
end

local function setup_highlights()
	api.nvim_set_hl(0, "PickerCurrent", { link = "PmenuSel", default = true })
	api.nvim_set_hl(0, "PickerMark", { link = "DiagnosticWarn", default = true })
	api.nvim_set_hl(0, "PickerMatch", { link = "PmenuMatch", default = true })
	api.nvim_set_hl(0, "PickerPreviewLine", { link = "Visual", default = true })
	api.nvim_set_hl(0, "PickerPrompt", { link = "Title", default = true })
	api.nvim_set_hl(0, "PickerIcon", { link = "Directory", default = true })
	api.nvim_set_hl(0, "PickerDir", { link = "Comment", default = true })
	api.nvim_set_hl(0, "PickerFile", { link = "Identifier", default = true })
	api.nvim_set_hl(0, "PickerLine", { link = "LineNr", default = true })
	api.nvim_set_hl(0, "PickerLabel", { link = "Special", default = true })

	-- line_hl_group is combined after extmarks, so a current-row group with fg
	-- would wipe icon, directory, and match colors. Keep only the selection bg.
	local current = api.nvim_get_hl(0, { name = "PickerCurrent", link = false })
	local bg = current.bg
	if current.reverse then
		local normal = api.nvim_get_hl(0, { name = "NormalFloat", link = false })
		bg = current.fg or normal.fg or bg
	end
	if bg then
		api.nvim_set_hl(0, "PickerCurrentBg", { bg = bg })
	else
		api.nvim_set_hl(0, "PickerCurrentBg", { link = "PickerCurrent" })
	end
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
local ns_current = api.nvim_create_namespace("picker/current")
local ns_preview = api.nvim_create_namespace("picker/preview")

local function sanitize_line(text)
	local line = tostring(text or ""):gsub("%z", "│"):gsub("[\r\n]+", " "):gsub("\t", " ")
	return line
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
-- Matcher (query parsing, filtering, native ranking, and match spans)
--
-- Supported query syntax (static sources and Files; custom search sources like Live Grep/grI are unchanged):
--   foo          fuzzy match (native matchfuzzy per-char case rules)
--   'foo         exact substring (Vim regex; query uppercase controls case)
--   'foo'        exact word-boundary match (fixed ASCII; '_' and '-' are boundaries)
--   ^foo         exact prefix
--   foo$         exact suffix
--   ^foo$        exact full match
--   !foo         inverse exact (also !^foo, !foo$, !^foo$, !'foo, !'foo'; !'foo = !foo)
--   foo bar      AND (all terms must match)
--   foo | bar    OR (standalone |, ||, ... (^|+$); foo|bar stays a single token)
--   \ / \\       escaped space / literal backslash inside a token (other \x keep literal \)
--
-- Static matching is intentionally independent of 'ignorecase', 'smartcase', and
-- 'iskeyword': fuzzy terms use native matchfuzzy() semantics; exact and inverse
-- terms are case-insensitive unless the term contains an ASCII uppercase letter;
-- word boundaries stay fixed ASCII fzf-style. Live Grep alone follows
-- 'ignorecase'/'smartcase' when selecting rg's case flags.
--
-- Ranking: plain fuzzy queries use matchfuzzy() directly. Exact/inverse terms
-- filter with Vim regex; positive terms are ranked via native
-- matchfuzzy()/matchfuzzypos(). OR takes max native score (unscored all-NOT or
-- >1024-char fallback hits rank after scored hits, tie-break by index).
-- preserve_order = true skips scoring. Empty/operator-only tokens are ignored.
-- ----------------------------------------------------------------------------

local Matcher = {}

-- Source-local path filtering. The DSL is opt-in and separate from the
-- existing fzf-like matcher and Live Grep's raw regex/plain query.
local PathFilter = {}

local Location = {}

function PathFilter.parse(query, enabled)
	if not enabled then
		return query, nil, nil
	end
	local raw = query or ""
	if not raw:match("^%s*%{path%}!?=") then
		return query, nil, nil
	end
	local filters = {}
	local body = ""
	local i, len = 1, #raw
	while i <= len do
		while i <= len and raw:sub(i, i):match("%s") do
			i = i + 1
		end
		if i > len then
			break
		end
		local tok_start = i
		local parts = {}
		while i <= len do
			local ch = raw:sub(i, i)
			if ch == "\\" and i < len then
				local nxt = raw:sub(i + 1, i + 1)
				if nxt == " " or nxt == "\t" or nxt == "\\" then
					parts[#parts + 1] = nxt
					i = i + 2
				else
					parts[#parts + 1] = ch
					i = i + 1
				end
			elseif ch:match("%s") then
				break
			else
				parts[#parts + 1] = ch
				i = i + 1
			end
		end
		local token = table.concat(parts)
		if token == "--" and raw:sub(tok_start, tok_start + 1) == "--" then
			if i <= len and raw:sub(i, i):match("%s") then
				body = raw:sub(i + 1)
			else
				body = ""
			end
			break
		end
		local op, glob = token:match("^%{path%}(!?=)(.+)$")
		if not op then
			return nil, nil, "invalid path filter: " .. token
		end
		filters[#filters + 1] = { exclude = op == "!=", glob = glob }
	end
	if #filters == 0 then
		return nil, nil, "path filter is empty"
	end
	local compiled = {}
	for _, filter in ipairs(filters) do
		local ok, matcher = pcall(vim.glob.to_lpeg, filter.glob)
		if not ok or not matcher then
			return nil, nil, "invalid path glob: " .. filter.glob
		end
		compiled[#compiled + 1] = { exclude = filter.exclude, glob = filter.glob, matcher = matcher }
	end
	return body, compiled, nil
end

function PathFilter.matches(path, filters)
	if not filters then
		return true
	end
	if type(path) ~= "string" or path == "" then
		return false
	end
	local base = path:match("([^/]+)$") or path
	local included = false
	local has_include = false
	for _, filter in ipairs(filters) do
		local subject = filter.glob:find("/", 1, true) and path or base
		local matched = vim.lpeg.match(filter.matcher, subject) ~= nil
		if filter.exclude and matched then
			return false
		elseif not filter.exclude then
			has_include = true
			included = included or matched
		end
	end
	return not has_include or included
end

function PathFilter.item_path(item, cwd)
	return Location.canonical_path(item, cwd)
end

local last_query, last_parsed

local tokenize_query, parse_term_raw
do
	local lpeg = vim.lpeg
	local P, S, C, Cc, Cs, Ct, Cg = lpeg.P, lpeg.S, lpeg.C, lpeg.Cc, lpeg.Cs, lpeg.Ct, lpeg.Cg
	local ws = S(" \t\r\n")
	local tok_char = (P("\\") * (S(" \t") + P("\\"))) / function(c)
		return c:sub(2)
	end + (1 - ws)
	local tok_pat = Ct((ws ^ 0 * Cs(tok_char ^ 1)) ^ 0 * ws ^ 0)
	local inv = Cg((P("!") * Cc(true)) + Cc(false), "inverse")
	local rest_or_suffix = (Cg(C((P(1) - (P("$") * -1)) ^ 0) * P("$") * -1, "value") * Cg(Cc(true), "suffix"))
		+ Cg(C(P(1) ^ 0), "value")
	local word_or_rest = (Cg(C((P(1) - (P("'") * -1)) ^ 0) * P("'") * -1, "value") * Cg(Cc(true), "word"))
		+ rest_or_suffix
	local term_pat = Ct(inv * (
		P("'") * Cg(Cc("exact"), "kind") * word_or_rest
		+ P("^") * Cg(Cc("exact"), "kind") * Cg(Cc(true), "prefix") * rest_or_suffix
		+ rest_or_suffix
	))
	tokenize_query = function(query)
		return tok_pat:match(query) or {}
	end
	parse_term_raw = function(token)
		return term_pat:match(token)
	end
end

local function merge_spans(spans)
	table.sort(spans, function(a, b)
		if a[1] ~= b[1] then
			return a[1] < b[1]
		end
		return a[2] < b[2]
	end)
	local out = { spans[1] }
	for i = 2, #spans do
		local cur, nxt = out[#out], spans[i]
		if nxt[1] <= cur[2] then
			cur[2] = math.max(cur[2], nxt[2])
		else
			out[#out + 1] = nxt
		end
	end
	return out
end

local function native_idxs(stritems, indices, query, want_scores)
	local indexed = vim.tbl_map(function(i)
		return { text = stritems[i], idx = i }
	end, indices)
	local opts = { key = "text", limit = #indices }
	local matched, raw_scores
	if want_scores then
		local res = vim.fn.matchfuzzypos(indexed, query, opts)
		matched, raw_scores = res[1] or {}, res[3] or {}
	else
		matched, raw_scores = vim.fn.matchfuzzy(indexed, query, opts), {}
	end
	local out, scores = {}, {}
	for i, m in ipairs(matched) do
		out[i] = m.idx
		if want_scores then
			scores[m.idx] = raw_scores[i]
		end
	end
	return out, scores
end

local function lua_terms_match(branch, raw)
	return vim.iter(branch.lua_terms):all(function(t)
		local ok = t.re:match_str(raw) ~= nil
		if t.inverse then
			return not ok
		end
		return ok
	end)
end

--- Parse a single whitespace-delimited token into a matcher term, or nil if no-op.
function Matcher.parse_term(token)
	local t = token and token ~= "" and parse_term_raw(token) or nil
	if not t or t.value == "" then
		return nil
	end
	-- Leading quote forces exact match (for inverse, !'foo is treated as inverse exact).
	t.kind = t.kind or ((t.inverse or t.suffix) and "exact" or "fuzzy")
	if t.kind == "exact" then
		local esc = [[\V]] .. vim.fn.escape(t.value, [[\]]) .. [[\m]]
		local body = t.word and ([[\m\%(^\|[^0-9A-Za-z]\)\zs]] .. esc .. [[\ze\%([^0-9A-Za-z]\|$\)]])
			or ((t.prefix and "^" or "") .. esc .. (t.suffix and "$" or ""))
		t.pattern = (t.value:find("[A-Z]") and [[\C]] or [[\c]]) .. body
		t.re = vim.regex(t.pattern)
	end
	return t
end

--- Parse an fzf-like query into OR branches of AND terms (cached for last query).
function Matcher.parse_query(query)
	query = query or ""
	if last_query == query and last_parsed then
		return last_parsed
	end
	local branches, cur = {}, {}
	local function flush()
		if #cur == 0 then
			return
		end
		local positives, pos_parts, fuzzy_parts, lua_terms = {}, {}, {}, {}
		local has_fuzzy, has_exact_or_inv = false, false
		for _, t in ipairs(cur) do
			if t.inverse or t.kind == "exact" then
				has_exact_or_inv = true
				lua_terms[#lua_terms + 1] = t
			end
			if not t.inverse then
				positives[#positives + 1] = t
				pos_parts[#pos_parts + 1] = t.value
				if t.kind == "fuzzy" then
					has_fuzzy = true
					fuzzy_parts[#fuzzy_parts + 1] = t.value
				end
			end
		end
		branches[#branches + 1] = {
			positives = positives,
			lua_terms = lua_terms,
			has_fuzzy = has_fuzzy,
			has_exact_or_inv = has_exact_or_inv,
			pos_query = table.concat(pos_parts, " "),
			fuzzy_query = table.concat(fuzzy_parts, " "),
		}
		cur = {}
	end
	for _, tok in ipairs(tokenize_query(query)) do
		if tok:match("^|+$") then
			flush()
		else
			local t = Matcher.parse_term(tok)
			if t then
				cur[#cur + 1] = t
			end
		end
	end
	flush()
	last_query = query
	last_parsed = {
		branches = branches,
		has_terms = #branches > 0,
		plain_fuzzy = #branches == 1 and not branches[1].has_exact_or_inv and branches[1].has_fuzzy,
	}
	return last_parsed
end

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

--- Return 1-based matched indices into `stritems` using fzf-like query syntax and native matchfuzzy ranking.
function Matcher.match_indices(stritems, query, opts)
	local count = #stritems
	if count == 0 then
		return {}
	end
	local preserve_order = opts and opts.preserve_order or false
	local parsed = (query and not query:match("^%s*$")) and Matcher.parse_query(query) or nil
	if not parsed or not parsed.has_terms then
		return vim.fn.range(1, count)
	end

	local all = vim.fn.range(1, count)
	if parsed.plain_fuzzy then
		local q = parsed.branches[1].pos_query
		local out = native_idxs(stritems, all, q, false)
		if preserve_order then
			table.sort(out)
		end
		return out
	end

	local function eval_branch(branch, want_scores)
		local filtered = #branch.lua_terms == 0 and all or vim.tbl_filter(function(idx)
			return lua_terms_match(branch, stritems[idx])
		end, all)
		if #filtered == 0 then
			return {}, {}
		end
		if preserve_order or #branch.positives == 0 then
			return branch.has_fuzzy and native_idxs(stritems, filtered, branch.fuzzy_query, false) or filtered, {}
		end

		local has_exact_pos = branch.pos_query ~= branch.fuzzy_query
		local candidates = filtered
		if has_exact_pos and branch.has_fuzzy then
			candidates = native_idxs(stritems, filtered, branch.fuzzy_query, false)
			if #candidates == 0 then
				return {}, {}
			end
			table.sort(candidates)
		end

		local out, scores = native_idxs(stritems, candidates, branch.pos_query, want_scores)
		-- Preserve candidates passing Lua predicates (and fuzzy_query) beyond matchfuzzy's 1024-char scan limit.
		if has_exact_pos then
			local seen = {}
			for _, idx in ipairs(out) do
				seen[idx] = true
			end
			for _, idx in ipairs(candidates) do
				if not seen[idx] then
					out[#out + 1] = idx
				end
			end
		end
		return out, scores
	end

	if #parsed.branches == 1 then
		local out = eval_branch(parsed.branches[1], false)
		if preserve_order then
			table.sort(out)
		end
		return out
	end

	local hit, best = {}, {}
	for _, branch in ipairs(parsed.branches) do
		local bout, bscores = eval_branch(branch, not preserve_order)
		for _, idx in ipairs(bout) do
			hit[idx] = true
			local s = bscores[idx]
			if s ~= nil and (best[idx] == nil or s > best[idx]) then
				best[idx] = s
			end
		end
	end

	local out = vim.tbl_keys(hit)
	if preserve_order then
		table.sort(out)
	else
		table.sort(out, function(a, b)
			local sa, sb = best[a], best[b]
			if sa ~= sb and sa ~= nil and sb ~= nil then
				return sa > sb
			end
			if (sa ~= nil) ~= (sb ~= nil) then
				return sa ~= nil
			end
			return a < b
		end)
	end
	return out
end

local function branch_matches(branch, raw)
	if not lua_terms_match(branch, raw) then
		return false
	end
	if branch.has_fuzzy then
		local ok, res = pcall(vim.fn.matchfuzzy, { raw }, branch.fuzzy_query)
		return ok and type(res) == "table" and #res > 0
	end
	return true
end

--- Compute UTF-8 byte ranges `{ start_col, end_col }` on visible `line` for match highlighting.
--- Optional `ordinal` is used to determine which OR branches matched before highlighting visible `line`.
function Matcher.highlight_spans(line, query, ordinal)
	if not query or query == "" or line == "" then
		return nil
	end
	local parsed = Matcher.parse_query(query)
	if not parsed.has_terms then
		return nil
	end
	local target = ordinal or line
	local spans = {}
	for _, branch in ipairs(parsed.branches) do
		if branch_matches(branch, target) then
			for _, t in ipairs(branch.positives) do
				if t.kind == "fuzzy" then
					local ok, res = pcall(vim.fn.matchfuzzypos, { line }, t.value)
					for _, c in ipairs(ok and vim.tbl_get(res, 2, 1) or {}) do
						local s = vim.fn.byteidx(line, c)
						if s >= 0 then
							local e = vim.fn.byteidx(line, c + 1)
							spans[#spans + 1] = { s, e >= 0 and e or #line }
						end
					end
				else
					for n = 1, math.huge do
						local m = vim.fn.matchstrpos(line, t.pattern, 0, n)
						if m[2] < 0 then
							break
						end
						spans[#spans + 1] = { m[2], m[3] }
					end
				end
			end
		end
	end
	return #spans > 0 and merge_spans(spans) or nil
end

--- Build a static search function that caches source items and ordinals per session.
function Matcher.make_static_search(source, override_items)
	local raw_items = override_items
	local ordinals = nil
	return function(filter, done)
		if raw_items == nil then
			local src_items = source.items
			raw_items = (type(src_items) == "function" and src_items(filter) or src_items) or {}
		end
		if ordinals == nil then
			ordinals = {}
			for i = 1, #raw_items do
				ordinals[i] = Matcher.ordinal(source, raw_items[i])
			end
		end
		local query, path_filters, path_err = PathFilter.parse(filter.query, source.path_filter)
		if path_err then
			done({})
			return nil
		end
		local candidates, candidate_ordinals
		if path_filters then
			candidates, candidate_ordinals = {}, {}
			for i, item in ipairs(raw_items) do
				if PathFilter.matches(Location.canonical_path(item, filter.cwd), path_filters) then
					candidates[#candidates + 1] = item
					candidate_ordinals[#candidate_ordinals + 1] = ordinals[i]
				end
			end
		else
			candidates, candidate_ordinals = raw_items, ordinals
		end
		query = source.match_query and source.match_query(query) or query
		local inds = Matcher.match_indices(candidate_ordinals, query, { preserve_order = source.preserve_order })
		local matched = {}
		for i = 1, #inds do
			matched[i] = candidates[inds[i]]
		end
		done(matched)
		return nil
	end
end

-- ----------------------------------------------------------------------------
-- History repository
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
-- Locations distinguish target identity from the path shown in picker rows.
-- ----------------------------------------------------------------------------

function Location.valid_buffer(bufnr)
	return type(bufnr) == "number" and bufnr > 0 and api.nvim_buf_is_valid(bufnr)
end

function Location.uri_scheme(value)
	if type(value) == "string" then
		return value:match("^(%w[%w+.-]*)://")
	end
end

function Location.buffer_path(bufnr)
	local path = api.nvim_buf_get_name(bufnr)
	if path ~= "" and vim.bo[bufnr].buftype == "" and not Location.uri_scheme(path) then
		return path
	end
end

function Location.resolve_scheme_real(uri)
	local scheme = type(uri) == "string" and uri:match("^(%a%a+)://")
	if not scheme then
		return nil
	end
	local fn_name = scheme:sub(1, 1):upper() .. scheme:sub(2):lower() .. "Real"
	if vim.fn.exists("*" .. fn_name) ~= 1 then
		return nil
	end
	local ok, real = pcall(vim.fn[fn_name], uri)
	if ok and type(real) == "string" and real ~= "" and not Location.uri_scheme(real) then
		return real
	end
end

function Location.resolve(path, cwd)
	if type(path) == "string" and path ~= "" then
		-- Paths from rg and other listings may contain a literal directory named ~.
		return vim.fs.abspath(path, { cwd = cwd or vim.fn.getcwd(), plain = true })
	end
end

function Location.relative_path(path, cwd)
	local prefix = vim.fs.normalize(cwd, { expand_env = false }):gsub("/+$", "") .. "/"
	local normalized = vim.fs.normalize(path, { expand_env = false })
	if vim.startswith(normalized, prefix) then
		return normalized:sub(#prefix + 1)
	end
end

function Location.display_path(path, cwd)
	return Location.relative_path(path, cwd) or vim.fn.fnamemodify(path, ":~")
end

--- Extract a cwd-relative (or normalized) path for path-glob filtering.
function Location.canonical_path(item, cwd)
	local path
	if type(item) == "string" then
		path = item
	elseif type(item) == "table" then
		path = item.path or item.real_path or item.filename
		if not path and Location.valid_buffer(item.bufnr) then
			path = Location.buffer_path(item.bufnr)
		end
		if not path and type(item.uri) == "string" then
			local real = Location.resolve_scheme_real(item.uri)
			if real and vim.fn.isdirectory(real) == 0 then
				path = real
			end
		end
	end
	if type(path) ~= "string" or path == "" then
		return nil
	end
	if Location.uri_scheme(path) then
		local real = Location.resolve_scheme_real(path)
		if real and vim.fn.isdirectory(real) == 0 then
			path = real
		else
			return nil
		end
	end
	if cwd and (path:sub(1, 1) == "/" or path:match("^%a:[/\\]")) then
		return Location.relative_path(path, cwd) or path
	end
	return path
end

-- Locations use 1-based byte columns and window cursors use 0-based columns.
function Location.cursor(buf, lnum, byte_col, is_vcol, win)
	local row = math.max(1, math.min(api.nvim_buf_line_count(buf), lnum))
	local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
	if is_vcol then
		local vcol = math.max(1, (byte_col or 0) + 1)
		local target_win = win and api.nvim_win_is_valid(win) and win or 0
		if api.nvim_win_get_buf(target_win) == buf then
			local col = vim.fn.virtcol2col(target_win, row, vcol)
			return { row, math.max(0, math.min(#line, col - 1)) }
		end
	end
	return { row, math.max(0, math.min(#line, byte_col)) }
end

-- ----------------------------------------------------------------------------
-- Preview loads location content and applies the shared syntax policy.
-- ----------------------------------------------------------------------------

local Preview = {}

local function apply_preview_syntax(buf, path, ft)
	if not ft or ft == "" then
		ft = vim.filetype.match({ filename = path, buf = buf })
	end
	if not ft or ft == "" then
		return
	end
	local lang = vim.treesitter.language.get_lang(ft) or ft
	local ok, highlighted = pcall(function()
		if vim.treesitter.query.get(lang, "highlights") == nil then
			return false
		end
		local parser = vim.treesitter.get_parser(buf, lang, {
			-- Preview buffers must not inherit broken language injections from
			-- the user's parser configuration. The root language still gets full
			-- highlighting; embedded scripts are not needed for a file preview.
			injections = { [lang] = "((comment) @__picker_no_injection (#eq? @__picker_no_injection \"\"))" },
		})
		vim.treesitter.highlighter.new(parser)
		return true
	end)
	if not ok or not highlighted then
		pcall(function()
			vim.bo[buf].syntax = ft
		end)
	end
end

local function preview_limit(lnum)
	return math.max(400, (lnum or 0) + 200)
end

local function read_preview_file(path, limit)
	local stat, _, code = vim.uv.fs_stat(path)
	if not stat and code ~= "ENOENT" and code ~= "ENOTDIR" then
		return nil, "Cannot read: "
	end
	if not stat or stat.type ~= "file" then
		return nil, "Not a file: "
	end
	if stat.size > 2 * 1024 * 1024 then
		return nil, "File too large to preview: "
	end
	local max_lines = math.min(limit or math.huge, stat.size + 1)
	local ok, lines = pcall(vim.fn.readfile, path, "", max_lines)
	if not ok then
		return nil, "Cannot read: "
	end
	for _, line in ipairs(lines) do
		-- readfile() represents a NUL byte inside a line as NL.
		if line:find("\n", 1, true) then
			return nil, "[Binary file] "
		end
	end
	return lines
end

local function replace_buffer_lines(buf, lines)
	vim.bo[buf].modifiable = true
	api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modifiable = false
end

local function find_pattern_line(lines, pattern)
	local ok, re = pcall(vim.regex, pattern)
	if not ok or not re then
		return nil
	end
	for i, line in ipairs(lines) do
		local s = re:match_str(line)
		if s then
			return i, s
		end
	end
end

local function render_preview(buf, ctx, lines, path, ft, lnum, col, pos_end, is_vcol)
	vim.bo[buf].modifiable = true
	api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	apply_preview_syntax(buf, path, ft)
	vim.bo[buf].modifiable = false
	if lnum and lnum > 0 then
		ctx.highlight_position(lnum, col, pos_end, is_vcol)
	end
end

function Preview.message(buf, message)
	replace_buffer_lines(buf, { sanitize_line(message) })
end

local function autocmd_pattern_matches(pattern, target)
	local base = target:match("([^/]+)$") or target
	local idx = 1
	local len = #pattern
	while idx <= len do
		local part_start = idx
		while idx <= len do
			local ch = pattern:sub(idx, idx)
			if ch == "\\" and idx < len then
				idx = idx + 2
			elseif ch == "," then
				break
			else
				idx = idx + 1
			end
		end
		local part = pattern:sub(part_start, idx - 1):gsub("\\,", ",")
		idx = idx + 1
		if part ~= "" then
			local reg = vim.fn.glob2regpat(part):gsub("%[%^/%]%*", ".*")
			local ok, re = pcall(vim.regex, reg)
			if ok and re then
				local subject = part:find("/", 1, true) and target or base
				if re:match_str(subject) ~= nil then
					return true
				end
			end
		end
	end
	return false
end

local function has_file_read_cmd(uri)
	local scheme = Location.uri_scheme(uri)
	if scheme and vim.fn.exists("#FileReadCmd#" .. scheme .. "://*") == 1 then
		return true
	end
	for _, ac in ipairs(api.nvim_get_autocmds({ event = "FileReadCmd" })) do
		if ac.pattern and ac.pattern ~= "" and autocmd_pattern_matches(ac.pattern, uri) then
			return true
		end
	end
	return false
end

local function read_preview_uri(uri, limit)
	if not has_file_read_cmd(uri) then
		return nil, "none"
	end
	local tmp = api.nvim_create_buf(false, true)
	local ok, lines, err_prefix = pcall(function()
		vim.bo[tmp].buftype = "nofile"
		vim.bo[tmp].bufhidden = "wipe"
		vim.bo[tmp].swapfile = false
		api.nvim_buf_call(tmp, function()
			vim.cmd("silent keepalt 1read " .. vim.fn.fnameescape(uri))
		end)
		local total = api.nvim_buf_line_count(tmp)
		local bytes = api.nvim_buf_get_offset(tmp, total)
		if bytes > 2 * 1024 * 1024 then
			return nil, "File too large to preview: "
		end
		local result = {}
		if total > 1 then
			local last = limit and math.min(total, 1 + limit) or total
			result = api.nvim_buf_get_lines(tmp, 1, last, false)
		end
		for _, line in ipairs(result) do
			if line:find("\0", 1, true) then
				return nil, "[Binary file] "
			end
		end
		return result
	end)
	if api.nvim_buf_is_valid(tmp) then
		pcall(api.nvim_buf_delete, tmp, { force = true })
	end
	if not ok then
		return nil, "error", "Cannot preview: "
	end
	if err_prefix then
		return nil, "error", err_prefix
	end
	return lines, "ok"
end

function Preview.location(buf, item, ctx, find_line)
	if type(item) == "string" then
		item = { path = item }
	end
	local bufnr = Location.valid_buffer(item.bufnr) and item.bufnr or nil
	local buffer_path = bufnr and Location.buffer_path(bufnr)
	local raw_name = bufnr and api.nvim_buf_get_name(bufnr) or ""
	local uri = (Location.uri_scheme(raw_name) and raw_name)
		or (Location.uri_scheme(item.uri) and item.uri)
		or (Location.uri_scheme(item.path) and item.path)
		or nil
	local real_path = item.real_path or (uri and Location.resolve_scheme_real(uri)) or nil
	local real_file = real_path and vim.fn.isdirectory(real_path) == 0 and real_path or nil
	if bufnr and api.nvim_buf_is_loaded(bufnr) then
		local title = buffer_path and Location.display_path(buffer_path, ctx.cwd)
			or item.title_path
			or (real_file and Location.display_path(real_file, ctx.cwd))
			or (raw_name ~= "" and raw_name or nil)
		if title and ctx.set_title then
			ctx.set_title(title)
		end
		local limit = item.pattern and not item.lnum and api.nvim_buf_line_count(bufnr)
			or math.min(preview_limit(item.lnum), api.nvim_buf_line_count(bufnr))
		local lines = api.nvim_buf_get_lines(bufnr, 0, limit, false)
		local lnum, col0 = item.lnum, (item.col or 1) - 1
		if not lnum and item.pattern then
			lnum, col0 = find_pattern_line(lines, item.pattern)
		end
		render_preview(
			buf,
			ctx,
			lines,
			buffer_path or real_file,
			vim.bo[bufnr].filetype,
			lnum,
			col0,
			item.pos_end,
			item.vcol
		)
		return
	end
	-- Help and pattern-based entries search the entire document within the file size limit.
	local limit = (not find_line and not (item.pattern and not item.lnum)) and preview_limit(item.lnum) or nil
	if uri then
		local display = item.title_path or (real_file and Location.display_path(real_file, ctx.cwd)) or uri
		if ctx.set_title then
			ctx.set_title(display)
		end
		local function load_uri()
			if ctx.is_valid and not ctx.is_valid() then
				return
			end
			local lines, status, err_prefix = read_preview_uri(uri, limit)
			if ctx.is_valid and not ctx.is_valid() then
				return
			end
			if status == "ok" then
				local lnum, col0 = find_line and find_line(lines) or item.lnum, (item.col or 1) - 1
				if not lnum and item.pattern then
					lnum, col0 = find_pattern_line(lines, item.pattern)
				end
				render_preview(buf, ctx, lines, real_file, item.filetype, lnum, col0, item.pos_end, item.vcol)
				return
			end
			if status == "error" then
				Preview.message(buf, (err_prefix or "Cannot preview: ") .. sanitize_line(display))
				return
			end
			-- No FileReadCmd registered for this URI: fall back to <Scheme>Real() when it resolves to a local file.
			if real_file then
				local file_lines, file_err = read_preview_file(real_file, limit)
				if not file_lines then
					Preview.message(buf, file_err .. sanitize_line(Location.display_path(real_file, ctx.cwd)))
					return
				end
				local lnum, col0 = find_line and find_line(file_lines) or item.lnum, (item.col or 1) - 1
				if not lnum and item.pattern then
					lnum, col0 = find_pattern_line(file_lines, item.pattern)
				end
				render_preview(buf, ctx, file_lines, real_file, item.filetype, lnum, col0, item.pos_end, item.vcol)
				return
			end
			Preview.message(buf, "Cannot preview: " .. sanitize_line(display))
		end
		-- Schedule URI reads outside non-nested TextChangedI/TextChanged autocmds so FileReadCmd fires reliably.
		if has_file_read_cmd(uri) then
			vim.schedule(load_uri)
		else
			load_uri()
		end
		return
	end
	local path = buffer_path or Location.resolve(item.path, ctx.cwd)
	if not path then
		return
	end
	if ctx.set_title then
		ctx.set_title(item.title_path or Location.display_path(path, ctx.cwd))
	end
	local lines, err = read_preview_file(path, limit)
	if not lines then
		Preview.message(buf, err .. sanitize_line(Location.display_path(path, ctx.cwd)))
		return
	end
	local lnum, col0 = find_line and find_line(lines) or item.lnum, (item.col or 1) - 1
	if not lnum and item.pattern then
		lnum, col0 = find_pattern_line(lines, item.pattern)
	end
	render_preview(buf, ctx, lines, path, item.filetype, lnum, col0, item.pos_end, item.vcol)
end

function Preview.selection(buf, data, ctx)
	if type(data) ~= "table" then
		return
	end
	if Location.valid_buffer(data.buf) and api.nvim_buf_is_loaded(data.buf) then
		local path = Location.buffer_path(data.buf)
		if path and ctx.set_title then
			ctx.set_title(Location.display_path(path, ctx.cwd))
		end
		local pos = data.pos
		render_preview(
			buf,
			ctx,
			api.nvim_buf_get_lines(data.buf, 0, -1, false),
			path,
			vim.bo[data.buf].filetype,
			pos and pos[1] or (data.pos_end and 1),
			pos and pos[2] or 0,
			data.pos_end
		)
	elseif vim.islist(data) then
		api.nvim_buf_set_lines(buf, 0, -1, false, data)
	end
end

-- ----------------------------------------------------------------------------
-- View (floating windows and scratch buffers)
-- ----------------------------------------------------------------------------

local View = {}

function View.compute_layout(has_preview)
	local columns = math.max(vim.o.columns, 24)
	local avail_lines = math.max(vim.o.lines - vim.o.cmdheight, 10)
	-- Keep the picker large on wide monitors without letting it become edge-to-edge.
	local total_w = math.max(20, math.min(math.floor(columns * 0.96), 300))
	local total_h = math.max(7, math.min(math.floor(avail_lines * 0.90), 60))
	local body_h = math.max(3, total_h - 5)
	local left_col = math.max(0, math.floor((columns - total_w) / 2))
	local top_row = math.max(0, math.floor((avail_lines - total_h) / 2))

	local input_w
	local body_row = top_row + 3

	local show_preview = has_preview and total_w >= 60
	local results_h = body_h
	local results_w, preview_cfg
	if show_preview then
		-- Keep the query aligned with the results pane; give code previews the wider pane.
		-- Results start below the input, so reclaim the two input-border rows to
		-- make their bottom edge align with the full-height preview.
		results_h = math.max(3, total_h - 3)
		results_w = math.max(10, math.floor((total_w - 4) * 0.50))
		input_w = results_w
		local preview_w = math.max(10, total_w - 4 - results_w)
		preview_cfg = {
			relative = "editor",
			-- The preview occupies the full right column, including the input row;
			-- only the results pane starts below the input.
			row = top_row,
			col = left_col + results_w + 2,
			width = preview_w,
			height = results_h + 3,
			border = "single",
			title = " Preview ",
			title_pos = "left",
			style = "minimal",
			focusable = false,
			zindex = 50,
		}
	else
		input_w = math.max(10, total_w - 2)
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
		height = results_h,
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

local function create_scratch(filetype, hidden, modifiable)
	local buf = api.nvim_create_buf(false, true)
	vim.bo[buf].buftype = "nofile"
	vim.bo[buf].bufhidden = hidden
	vim.bo[buf].swapfile = false
	vim.bo[buf].buflisted = false
	vim.bo[buf].filetype = filetype
	vim.bo[buf].modifiable = modifiable
	return buf
end

function View.create(title, has_preview, has_preview_fn)
	local input_buf = create_scratch("picker_input", "wipe", true)
	vim.b[input_buf].minipairs_disable = true
	vim.b[input_buf].minikeymap_disable = true
	vim.b[input_buf].completion = false

	local results_buf = create_scratch("picker_results", "wipe", false)
	local preview_buf = has_preview_fn and create_scratch("picker_preview", "hide", false) or nil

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
	if session.loading and count == 0 then
		footer = " ... "
	else
		local base = marked_n > 0 and ("%d/%d [%d]"):format(session.index, count, marked_n)
			or ("%d/%d"):format(count > 0 and session.index or 0, count)
		local tag = session.loading and "..." or session.status
		footer = tag and (" %s %s "):format(base, tag) or (" %s "):format(base)
	end
	pcall(api.nvim_win_set_config, input_win, {
		title = " " .. session.title .. " ",
		title_pos = "left",
		footer = footer,
		footer_pos = "right",
	})
end

--- Rich highlight chunks for display: { { text, hl_group? }, ... }.
local function present_item(source, item, width)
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

local function format_result_rows(source, items, from_idx, to_idx, result_width)
	local lines, chunks_by_row = {}, {}
	for i = from_idx, to_idx do
		local idx = i - from_idx + 1
		local chunks = present_item(source, items[i], result_width)
		chunks_by_row[idx] = chunks
		local parts = {}
		for _, chunk in ipairs(chunks) do
			parts[#parts + 1] = chunk[1]
		end
		lines[idx] = table.concat(parts)
	end
	return lines, chunks_by_row
end

local function decorate_result_rows(session, buf, render_start, from_idx, to_idx, lines, chunks_by_row, has_marks, hl_query, do_match_hl)
	local items = session.items
	for i = from_idx, to_idx do
		local row = i - render_start
		local local_idx = i - from_idx + 1
		if has_marks then
			local marked = session.marked[i] == true
			api.nvim_buf_set_extmark(buf, ns_results, row, 0, {
				virt_text = { { marked and "* " or "  ", marked and "PickerMark" or "NormalFloat" } },
				virt_text_pos = "inline",
				priority = 160,
			})
		end

		local byte_col = 0
		local label_start
		local path_start, path_end
		for _, chunk in ipairs(chunks_by_row[local_idx]) do
			local text, hl = chunk[1], chunk[2]
			local width = #text
			if hl == "PickerLabel" then
				label_start = label_start or byte_col
			elseif hl == "PickerDir" or hl == "PickerFile" then
				path_start = path_start or byte_col
				path_end = byte_col + width
			end
			-- The current row uses a dedicated background extmark so moving the
			-- selection does not require rebuilding every rendered row.
			local chunk_hl = hl
			if chunk_hl and width > 0 then
				api.nvim_buf_set_extmark(buf, ns_results, row, byte_col, {
					end_col = byte_col + width,
					hl_group = chunk_hl,
					priority = 140,
				})
			end
			byte_col = byte_col + width
		end

		if do_match_hl and row < 200 then
			local display_line = lines[local_idx]
			local ordinal = Matcher.ordinal(session.source, items[i])
			local shown_path = path_start and display_line:sub(path_start + 1, path_end)
			local offset = display_line:find(ordinal, 1, true)
			local text, base
			if shown_path == ordinal then
				text, base = shown_path, path_start
			elseif offset then
				text, base = ordinal, offset - 1
			elseif label_start and path_end and label_start < path_end then
				text, base = display_line:sub(label_start + 1), label_start
			elseif shown_path then
				text, base = shown_path, path_start
			end
			local spans = text and Matcher.highlight_spans(text, hl_query, ordinal)
			for _, range in ipairs(spans or {}) do
				api.nvim_buf_set_extmark(buf, ns_results, row, base + range[1], {
					end_col = base + range[2],
					hl_group = "PickerMatch",
					priority = 150,
				})
			end
		end
	end
end

local function effective_highlight_query(source, query)
	if source.highlight_query then
		return source.highlight_query(query) or ""
	end
	if source.path_filter then
		local body, _, err = PathFilter.parse(query, true)
		if err then
			return ""
		end
		query = body or ""
	end
	return source.match_query and source.match_query(query) or query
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
	local result_width = api.nvim_win_is_valid(session.view.results_win)
		and math.max(1, api.nvim_win_get_width(session.view.results_win) - 2)
		or 80
	local lines, chunks_by_row = format_result_rows(session.source, items, render_start, render_end, result_width)

	replace_buffer_lines(buf, lines)

	api.nvim_buf_clear_namespace(buf, ns_results, 0, -1)
	api.nvim_buf_clear_namespace(buf, ns_current, 0, -1)

	local has_marks = session:marked_count() > 0
	local hl_query = effective_highlight_query(session.source, session.query)
	local do_match_hl = session.highlight_matches and hl_query ~= ""

	decorate_result_rows(
		session,
		buf,
		render_start,
		render_start,
		render_end,
		lines,
		chunks_by_row,
		has_marks,
		hl_query,
		do_match_hl
	)

	session.view.render_start = render_start
	session.view.render_end = render_end
	session.view.render_width = result_width
	session.view.render_has_marks = has_marks

	if #items > 0 and session.index >= render_start and session.index <= render_end then
		api.nvim_buf_set_extmark(buf, ns_current, session.index - render_start, 0, {
			line_hl_group = "PickerCurrentBg",
			priority = 100,
		})
		if api.nvim_win_is_valid(session.view.results_win) then
			pcall(api.nvim_win_set_cursor, session.view.results_win, { session.index - render_start + 1, 0 })
		end
	end
end

function View.append_results(session, old_count)
	local view = session.view
	local buf = view.results_buf
	if session.finished or not api.nvim_buf_is_valid(buf) then
		return
	end
	if old_count == 0 then
		return View.render_results(session)
	end
	local limit = session.display_limit or picker_display_limit
	local result_width = api.nvim_win_is_valid(view.results_win)
		and math.max(1, api.nvim_win_get_width(view.results_win) - 2)
		or 80
	local has_marks = session:marked_count() > 0
	if view.render_start ~= 1 or view.render_width ~= result_width or view.render_has_marks ~= has_marks then
		return View.render_results(session)
	end
	local prev_end = view.render_end or 0
	local new_end = math.min(#session.items, limit)
	if new_end <= prev_end then
		return
	end
	local from_idx = prev_end + 1
	local lines, chunks_by_row = format_result_rows(session.source, session.items, from_idx, new_end, result_width)
	vim.bo[buf].modifiable = true
	api.nvim_buf_set_lines(buf, -1, -1, false, lines)
	vim.bo[buf].modifiable = false

	local hl_query = effective_highlight_query(session.source, session.query)
	local do_match_hl = session.highlight_matches and hl_query ~= ""
	decorate_result_rows(session, buf, 1, from_idx, new_end, lines, chunks_by_row, has_marks, hl_query, do_match_hl)
	view.render_end = new_end
end

local function set_preview_title(win, title)
	if not win or not api.nvim_win_is_valid(win) then
		return
	end
	if type(title) == "table" then
		local parts = {}
		for _, chunk in ipairs(title) do
			parts[#parts + 1] = type(chunk) == "table" and tostring(chunk[1] or "") or tostring(chunk)
		end
		title = vim.trim(table.concat(parts))
	elseif type(title) ~= "string" then
		title = ""
	end
	local text = sanitize_line(title)
	if text == "" then
		text = "Preview"
	end
	local max_w = math.max(1, api.nvim_win_get_width(win) - 2)
	if display_width(text) > max_w then
		local ellipsis = "…"
		local ell_w = display_width(ellipsis)
		text = max_w <= ell_w and suffix_to_width(text, max_w) or (ellipsis .. suffix_to_width(text, max_w - ell_w))
	end
	pcall(api.nvim_win_set_config, win, { title = " " .. text .. " ", title_pos = "left" })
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

	local preview_seq, preview_token = session:begin_preview()
	set_preview_title(win, "Preview")
	local item = session.items[session.index]
	vim.bo[buf].modifiable = true
	api.nvim_buf_clear_namespace(buf, ns_preview, 0, -1)
	pcall(vim.treesitter.stop, buf)
	vim.bo[buf].syntax = ""
	api.nvim_buf_set_lines(buf, 0, -1, false, {})
	api.nvim_win_set_cursor(win, { 1, 0 })

	if item == nil then
		vim.bo[buf].modifiable = false
		return
	end

	local function highlight_position(lnum, byte_col, pos_end, is_vcol)
		local cursor = Location.cursor(buf, lnum, byte_col or 0, is_vcol, win)
		local row, col = cursor[1] - 1, cursor[2]
		if pos_end then
			local line_count = api.nvim_buf_line_count(buf)
			local last = pos_end[1] > line_count and { line_count + 1, 0 }
				or Location.cursor(buf, pos_end[1], pos_end[2], is_vcol, win)
			if last[1] > cursor[1] or (last[1] == cursor[1] and last[2] > col) then
				api.nvim_buf_set_extmark(buf, ns_preview, row, col, {
					end_row = last[1] - 1,
					end_col = last[2],
					hl_group = "PickerPreviewLine",
					priority = 100,
				})
			end
		else
			api.nvim_buf_set_extmark(buf, ns_preview, row, 0, {
				line_hl_group = "PickerPreviewLine",
				priority = 100,
			})
		end
		api.nvim_win_set_cursor(win, cursor)
		api.nvim_win_call(win, function()
			vim.cmd("normal! zz")
		end)
	end

	local function valid_preview()
		return session:is_preview_current(preview_seq, preview_token, item)
			and api.nvim_buf_is_valid(buf)
			and api.nvim_win_is_valid(win)
	end
	local ctx
	ctx = {
		win = win,
		query = session.query,
		cwd = session.cwd,
		ns = ns_preview,
		is_valid = valid_preview,
		highlight_position = function(lnum, byte_col, pos_end, is_vcol)
			if valid_preview() then
				highlight_position(lnum, byte_col, pos_end, is_vcol)
			end
		end,
		set_title = function(title)
			if valid_preview() then
				set_preview_title(win, title)
			end
		end,
		preview_location = function(location)
			if valid_preview() then
				Preview.location(buf, location, ctx)
			end
		end,
		preview_message = function(message)
			if valid_preview() then
				Preview.message(buf, message)
			end
		end,
		highlight_line = function(lnum)
			if valid_preview() and lnum and lnum >= 1 and lnum <= api.nvim_buf_line_count(buf) then
				highlight_position(lnum)
			end
		end,
	}

	local ok, result = pcall(session.source.preview, buf, item, ctx)
	if not ok then
		Preview.message(buf, "Preview error: " .. tostring(result))
	elseif type(result) == "function" then
		if valid_preview() then
			session:set_preview_abort(preview_seq, preview_token, result)
		else
			pcall(result)
		end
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
	session:abort_preview()
	pcall(api.nvim_win_set_config, view.input_win, input_cfg)
	pcall(api.nvim_win_set_config, view.results_win, results_cfg)
	if preview_cfg then
		if view.preview_win and api.nvim_win_is_valid(view.preview_win) then
			pcall(api.nvim_win_set_config, view.preview_win, preview_cfg)
		elseif view.preview_buf and api.nvim_buf_is_valid(view.preview_buf) then
			local ok, preview_win = pcall(api.nvim_open_win, view.preview_buf, false, preview_cfg)
			if ok then
				view.preview_win = preview_win
				View.configure_win(view.preview_win, { number = true })
			end
		end
	elseif view.preview_win and api.nvim_win_is_valid(view.preview_win) then
		View.close_win(view.preview_win)
		view.preview_win = nil
	end
	View.render_results(session)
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
-- Session (query, selection, and completion)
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
		source = source,
		search_fn = is_static and Matcher.make_static_search(source) or source.search,
		highlight_matches = source.highlight_matches == nil and is_static or source.highlight_matches,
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
		preview_seq = 0,
		preview_abort = nil,
		loading = false,
		status = nil,
		items = {},
		index = 0,
		marked = {},
		preview_timer = nil,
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
	if not task then
		return
	end
	close_timer(task.timer)
	task.timer = nil
	task.pending = nil
	if task.abort then
		local abort_fn = task.abort
		task.abort = nil
		pcall(abort_fn)
	end
end

function Session:queue_preview()
	if self.finished then
		return
	end
	self:abort_preview()
	local seq = self.preview_seq
	self.preview_timer = vim.defer_fn(function()
		if self.finished or self.preview_seq ~= seq then
			return
		end
		self.preview_timer = nil
		View.update_preview(self)
	end, 12)
end

function Session:abort_preview()
	close_timer(self.preview_timer)
	self.preview_timer = nil
	local abort_fn = self.preview_abort
	self.preview_abort = nil
	self.preview_seq = self.preview_seq + 1
	if abort_fn then
		pcall(abort_fn)
	end
end

function Session:begin_preview()
	self:abort_preview()
	self.preview_seq = self.preview_seq + 1
	return self.preview_seq, self.generation
end

function Session:is_preview_current(seq, gen, item)
	return not self.finished
		and self.preview_seq == seq
		and self.generation == gen
		and self.items[self.index] == item
end

function Session:set_preview_abort(seq, gen, abort_fn)
	if not self.finished and self.preview_seq == seq and self.generation == gen then
		self.preview_abort = abort_fn
	else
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
	if self.finished or self.generation ~= gen then
		return
	end
	self.query = query
	self.loading = true
	self.status = nil
	self.items = {}
	self.index = 0
	self.marked = {}
	View.render_results(self)
	View.update_chrome(self)

	local filter = { query = query, cwd = self.cwd }
	local task = {
		mode = nil,
		completed = false,
		terminal = nil,
		abort = nil,
		pending = {},
		head = 1,
		tail = 0,
		offset = 1,
		scheduled = false,
		flush_seq = 0,
		timer = nil,
	}
	self.task = task

	local function is_current()
		return not self.finished and self.task == task and not task.completed and gen == self.generation
	end

	local function is_accepting()
		return is_current() and task.terminal == nil
	end

	local function notify_warn(msg)
		vim.schedule(function()
			if not self.finished and self.generation == gen then
				vim.notify(msg, vim.log.levels.WARN)
			end
		end)
	end

	local function apply_snapshot(items)
		if not is_current() then
			return
		end
		task.completed = true
		task.abort = nil
		close_timer(task.timer)
		task.timer = nil
		task.pending = nil
		self.task = nil
		self.loading = false
		self.status = nil
		self.marked = {}
		self.items = type(items) == "table" and items or {}
		self.index = #self.items > 0 and 1 or 0
		View.refresh_selection(self)
	end

	local function settle_stream()
		local term = task.terminal
		task.completed = true
		task.abort = nil
		close_timer(task.timer)
		task.timer = nil
		task.pending = nil
		self.task = nil
		self.loading = false
		if term and not term.ok then
			self.status = #self.items > 0 and "partial" or nil
			if term.err and term.err ~= "" then
				notify_warn(term.err)
			end
		elseif term and term.truncated then
			self.status = "capped"
		else
			self.status = nil
		end
		View.update_chrome(self)
	end

	local arm_flush
	local function flush_stream()
		task.scheduled = false
		task.timer = nil
		if not is_current() then
			return
		end
		local old_count = #self.items
		local added = 0
		local pending = task.pending
		while pending and task.head <= task.tail and added < stream_flush_batch do
			local batch = pending[task.head]
			local start_i = task.offset
			local rem = #batch - start_i + 1
			local take = math.min(rem, stream_flush_batch - added)
			for i = start_i, start_i + take - 1 do
				self.items[#self.items + 1] = batch[i]
			end
			added = added + take
			if start_i + take > #batch then
				pending[task.head] = nil
				task.head = task.head + 1
				task.offset = 1
			else
				task.offset = start_i + take
			end
		end
		if pending and task.head > task.tail then
			task.pending = {}
			task.head = 1
			task.tail = 0
			task.offset = 1
		end

		if added > 0 then
			if old_count == 0 then
				self.index = 1
				View.refresh_selection(self)
			else
				View.append_results(self, old_count)
				View.update_chrome(self)
			end
			if not is_current() then
				return
			end
		end

		if task.pending and task.head <= task.tail then
			arm_flush(false)
		elseif task.terminal then
			settle_stream()
		end
	end

	arm_flush = function(immediate)
		if task.scheduled then
			if immediate and task.timer then
				close_timer(task.timer)
				task.timer = nil
				task.flush_seq = task.flush_seq + 1
				local seq = task.flush_seq
				vim.schedule(function()
					if task.flush_seq == seq then
						flush_stream()
					end
				end)
			end
			return
		end
		task.scheduled = true
		task.flush_seq = task.flush_seq + 1
		local seq = task.flush_seq
		local function run_flush()
			if task.flush_seq == seq then
				flush_stream()
			end
		end
		if immediate or #self.items == 0 then
			vim.schedule(run_flush)
		else
			task.timer = vim.defer_fn(run_flush, stream_flush_ms)
		end
	end

	local function claim_mode(mode)
		if task.mode == nil then
			task.mode = mode
			return true
		end
		if task.mode ~= mode then
			notify_warn("Picker search mixed snapshot done() and stream callbacks")
			return false
		end
		return true
	end

	local function done(items)
		if not is_accepting() or not claim_mode("snapshot") then
			return
		end
		task.terminal = { ok = true }
		if vim.in_fast_event() then
			vim.schedule(function()
				apply_snapshot(items)
			end)
		else
			apply_snapshot(items)
		end
	end

	local stream = {
		push = function(batch)
			if not is_accepting() or not claim_mode("stream") then
				return
			end
			if type(batch) ~= "table" or #batch == 0 then
				return
			end
			task.tail = task.tail + 1
			task.pending[task.tail] = batch
			arm_flush(false)
		end,
		finish = function(meta)
			if not is_accepting() or not claim_mode("stream") then
				return
			end
			task.terminal = { ok = true, truncated = type(meta) == "table" and meta.truncated == true or false }
			task.abort = nil
			arm_flush(true)
		end,
		fail = function(err)
			if not is_accepting() or not claim_mode("stream") then
				return
			end
			task.terminal = { ok = false, err = err and tostring(err) or nil }
			task.abort = nil
			arm_flush(true)
		end,
	}

	local ok, abort_fn = pcall(self.search_fn, filter, done, stream)
	if not ok then
		apply_snapshot({})
		if not self.finished and self.generation == gen then
			vim.schedule(function()
				if not self.finished and self.generation == gen then
					vim.notify("Picker search error: " .. tostring(abort_fn), vim.log.levels.ERROR)
				end
			end)
		end
		return
	end

	if type(abort_fn) == "function" then
		if is_accepting() then
			task.abort = abort_fn
		elseif task.terminal == nil then
			pcall(abort_fn)
		end
	end

	if self.loading and #self.items == 0 then
		View.update_preview(self)
		View.update_chrome(self)
	end
end

function Session:write_input(query, cursor_col)
	if self.finished or not api.nvim_buf_is_valid(self.view.input_buf) then
		return false
	end
	self.suppress_change = true
	api.nvim_buf_set_lines(self.view.input_buf, 0, -1, false, { query })
	if api.nvim_win_is_valid(self.view.input_win) then
		pcall(api.nvim_win_set_cursor, self.view.input_win, { 1, cursor_col or #query })
	end
	self.suppress_change = false
	return true
end

function Session:set_query(query)
	query = tostring(query or ""):gsub("[\r\n]+", " ")
	if self:write_input(query) then
		self:request_search(false)
	end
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

function View.refresh_selection(session)
	View.render_results(session)
	View.update_preview(session)
	View.update_chrome(session)
end

function View.refresh_current_row(session)
	local view = session.view
	local results_buf = view.results_buf
	if api.nvim_buf_is_valid(results_buf) then
		if
			not view.render_start
			or not view.render_end
			or session.index < view.render_start
			or session.index > view.render_end
		then
			View.render_results(session)
		else
			api.nvim_buf_clear_namespace(results_buf, ns_current, 0, -1)
			local row = session.index - view.render_start
			api.nvim_buf_set_extmark(results_buf, ns_current, row, 0, {
				line_hl_group = "PickerCurrentBg",
				priority = 100,
			})
			if api.nvim_win_is_valid(view.results_win) then
				pcall(api.nvim_win_set_cursor, view.results_win, { row + 1, 0 })
			end
		end
	end
	View.update_chrome(session)
end

function Session:move_selection(delta)
	if self.finished then
		return
	end
	local count = #self.items
	if count == 0 then
		return
	end
	self.index = ((self.index - 1 + delta) % count) + 1
	View.refresh_current_row(self)
	self:queue_preview()
end

function Session:toggle_mark()
	if self.finished or self.source.allow_marked ~= true then
		return
	end
	if View.read_input(self.view, self.query) ~= self.query then
		self:request_search(true)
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
	View.refresh_selection(self)
end

function Session:toggle_mark_all()
	if self.finished or self.source.allow_marked ~= true then
		return
	end
	if View.read_input(self.view, self.query) ~= self.query then
		self:request_search(true)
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
	if self.finished or self.source.preview == nil then
		return
	end
	self:abort_preview()
	self.preview_enabled = not self.preview_enabled
	View.relayout(self)
end

function Session:ensure_ready_to_confirm()
	if self.finished then
		return false
	end
	if View.read_input(self.view, self.query) ~= self.query then
		self:request_search(true)
		return false
	end
	return not self.loading or self.items[self.index] ~= nil
end

function Session:confirm(action)
	if not self:ensure_ready_to_confirm() then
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
	if not self:ensure_ready_to_confirm() then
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
	self.generation = self.generation + 1
	self:abort_preview()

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

	local was_insert = vim.fn.mode():sub(1, 1) == "i"
	if was_insert then
		vim.cmd.stopinsert()
	end

	View.destroy(self.view)

	local replaced = active_session ~= nil and active_session ~= self
	if not replaced and self.origin_win and api.nvim_win_is_valid(self.origin_win) then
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

	local is_action = outcome and (outcome.kind == "confirm" or outcome.kind == "marked")
	if replaced then
		-- Still deliver cancellation to callers (e.g. vim.ui.select) when replaced.
		if self.on_cancel then
			self.on_cancel(ctx)
		end
		return
	end
	local finish_open_seq = open_seq
	local function dispatch()
		if is_action and (open_seq ~= finish_open_seq or active_session ~= nil) then
			if self.on_cancel then
				self.on_cancel(ctx)
			end
			return
		end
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
	-- stopinsert() is deferred until the current input callback returns. Opening a
	-- file while mode() is still insert makes Neovim skip fold cache updates, so
	-- run confirm/marked actions from normal mode; cancel runs synchronously so
	-- open() replacement and on_cancel re-entrancy stay deterministic.
	if was_insert and is_action then
		api.nvim_create_autocmd("InsertLeave", { once = true, nested = true, callback = dispatch })
	else
		dispatch()
	end
end

function Session:handle()
	return {
		refresh = function()
			self:request_search(true)
		end,
		targets = function()
			if self.finished then
				return {}
			end
			if View.read_input(self.view, self.query) ~= self.query then
				self:request_search(true)
				return {}
			end
			local marked = self:collect_marked()
			if #marked > 0 then
				return marked
			end
			local cur = self.items[self.index]
			return cur ~= nil and { cur } or {}
		end,
		set_items = function(new_items)
			if self.finished then
				return
			end
			local prev_index = self.index
			self.search_fn = Matcher.make_static_search(self.source, new_items)
			self:request_search(true)
			if #self.items > 0 then
				local target_idx = math.max(1, math.min(prev_index, #self.items))
				if target_idx ~= self.index then
					self.index = target_idx
					View.refresh_selection(self)
				end
			end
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
-- Application and public API
-- ----------------------------------------------------------------------------

local function bind_input(session, opts)
	local input_buf = session.view.input_buf
	local input_win = session.view.input_win
	local handle = session:handle()

	local function map(modes, lhs, rhs)
		vim.keymap.set(modes, lhs, rhs, { buf = input_buf, nowait = true, silent = true })
	end

	local function bind(lhs, method, arg)
		map({ "i", "n" }, lhs, function()
			method(session, arg)
		end)
	end

	-- Built-in picker controls work in Insert and Normal mode unless noted.
	-- Select the next result with <Down>/<C-n>, or the previous one with <Up>/<C-p>.
	bind("<Down>", Session.move_selection, 1)
	bind("<C-n>", Session.move_selection, 1)
	bind("<Up>", Session.move_selection, -1)
	bind("<C-p>", Session.move_selection, -1)

	-- Confirm: default action, horizontal split, vertical split, or new tab.
	bind("<CR>", Session.confirm)
	bind("<C-s>", Session.confirm, "split")
	bind("<C-v>", Session.confirm, "vsplit")
	bind("<C-t>", Session.confirm, "tab")
	-- Cancel without choosing a result.
	map({ "i", "n" }, "<Esc>", handle.close)
	map({ "i", "n" }, "<C-c>", handle.close)

	-- For sources that support marks: toggle and advance, toggle all, or confirm
	-- marked results (the current result if none are marked).
	bind("<Tab>", Session.toggle_mark)
	bind("<M-a>", Session.toggle_mark_all)
	bind("<M-CR>", Session.confirm_marked)

	-- Query history: <C-k> goes to the previous query, <C-j> to the next.
	bind("<C-k>", Session.step_history, -1)
	bind("<C-j>", Session.step_history, 1)

	-- Insert-only Readline controls: move to either end, move one character,
	-- or delete back to the start of the query.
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
		session.suppress_change = true
		api.nvim_buf_set_lines(input_buf, 0, 1, false, { line:sub(col + 1) })
		pcall(api.nvim_win_set_cursor, input_win, { 1, 0 })
		session.suppress_change = false
		session:request_search(false)
	end)

	-- Scroll the preview by half a window with Page Down/Up.
	bind("<PageDown>", View.scroll_preview, 1)
	bind("<PageUp>", View.scroll_preview, -1)

	-- <C-g> prefix for picker controls: <C-p> toggles preview. Path-filter
	-- sources also get insert-mode <C-f> to complete `{path}=` / `{path}!=`.
	bind("<C-g><C-p>", Session.toggle_preview)
	if session.source.path_filter then
		map("i", "<C-g><C-f>", function()
			local line = api.nvim_buf_get_lines(input_buf, 0, 1, false)[1] or ""
			local col = api.nvim_win_get_cursor(input_win)[2]
			local prefix = line:sub(1, col)
			if prefix:find("%s+%-%-") then
				return
			end
			local replacement
			local token_start
			local rest = line:sub(col + 1)
			if rest:match("^[^%s]") then
				return
			end
			if line == "" then
				replacement = "{path}="
				token_start = 1
			else
				local fragment
				for _, candidate in ipairs({ "{path}!=", "{path}=", "{path}!", "{path}", "{path", "{pat", "{pa", "{p", "{" }) do
					if prefix:sub(-#candidate) == candidate then
						fragment = candidate
						break
					end
				end
				if fragment == "{path}=" then
					replacement = "{path}!="
					token_start = #prefix - #fragment + 1
				elseif fragment == "{path}!=" or fragment == "{path}!" then
					replacement = fragment == "{path}!=" and "{path}=" or "{path}!="
					token_start = #prefix - #fragment + 1
				elseif fragment then
					replacement = "{path}="
					token_start = #prefix - #fragment + 1
				elseif prefix:match("%s$") then
					local prev = prefix:match("([^%s]+)%s+$")
					if prev and (prev:match("^%{path%}=.+") or prev:match("^%{path%}!=.+")) then
						replacement = "{path}="
						token_start = col + 1
					end
				end
			end
			if not replacement then
				return
			end
			local new_line = line:sub(1, token_start - 1) .. replacement .. line:sub(col + 1)
			session:write_input(new_line, token_start - 1 + #replacement)
			session:request_search(false)
		end)
	end

	-- Extra mappings from the source or this invocation. Use pairs so a missing
	-- source table does not skip the invocation's mappings.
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
	api.nvim_create_autocmd({ "TextChangedI", "TextChangedP", "TextChanged" }, {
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
		session:write_input(opts.initial_query)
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
			Preview.selection(buf, opts.preview_item(entry.value), ctx)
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
-- Editor actions (jumps and quickfix)
-- ----------------------------------------------------------------------------

local EditorActions = {}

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

function EditorActions.jump_to_pos(lnum, col, is_vcol, pattern)
	if lnum and lnum > 0 then
		pcall(api.nvim_win_set_cursor, 0, Location.cursor(0, lnum, (col or 1) - 1, is_vcol, 0))
		pcall(vim.cmd, "normal! zvzz")
	elseif type(pattern) == "string" and pattern ~= "" then
		local ok, line = pcall(vim.fn.search, pattern, "cw")
		if ok and line > 0 then
			pcall(vim.cmd, "normal! zvzz")
		end
	end
end

function EditorActions.open_location(item, ctx)
	local action = ctx and ctx.action
	if type(item) == "table" and Location.valid_buffer(item.bufnr) then
		if action == "split" then
			vim.cmd("split")
		elseif action == "vsplit" then
			vim.cmd("vsplit")
		elseif action == "tab" then
			vim.cmd("tabnew")
		end
		api.nvim_win_set_buf(0, item.bufnr)
		EditorActions.jump_to_pos(item.lnum, item.col, item.vcol, item.pattern)
		return
	end

	local path = type(item) == "string" and item or (type(item) == "table" and item.path)
	if not path or path == "" then
		return
	end
	local full = Location.resolve(path, ctx and ctx.cwd)
	if vim.bo.buftype ~= "" or vim.wo.winfixbuf then
		vim.cmd("botright split")
	end
	vim.cmd(EditorActions.open_cmd(action) .. " " .. vim.fn.fnameescape(full))
	if type(item) == "table" then
		EditorActions.jump_to_pos(item.lnum, item.col, item.vcol, item.pattern)
	end
end

function EditorActions.item_to_qf(item, source, cwd)
	if type(item) == "string" then
		return { filename = Location.resolve(item, cwd), lnum = 1, col = 1, text = item }
	end
	if type(item) ~= "table" then
		return nil
	end
	local bufnr = Location.valid_buffer(item.bufnr) and item.bufnr or nil
	local filename = Location.resolve(item.filename or item.path, cwd)
	if not bufnr and not filename then
		return nil
	end
	local entry = {
		bufnr = bufnr,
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

-- ----------------------------------------------------------------------------
-- Source-specific result rows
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

local function append_file_path(chunks, path, width, reserved)
	path = sanitize_line(path)
	local icon, icon_hl = file_icon(path)
	if icon then
		chunks[#chunks + 1] = { icon .. " ", icon_hl }
	end
	local used = chunks_width(chunks) + (reserved or 0)
	append_path_chunks(chunks, path, width and math.max(1, width - used) or nil)
end

function ItemPresenters.file(item, width)
	local path = type(item) == "table" and (item.path or item.filename) or item
	local chunks = {}
	append_file_path(chunks, path, width)
	return chunks
end

function ItemPresenters.buffer(item, width)
	local chunks = { { ("%3d "):format(item.bufnr or 0), "PickerLine" } }
	append_file_path(chunks, item.text or "[No Name]", width)
	return chunks
end

function ItemPresenters.grep(item, width)
	local loc = (":%s:%s │ "):format(item.lnum or "", item.col or "")
	local chunks = {}
	append_file_path(chunks, item.path or "", width, display_width(loc))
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
	if item.display_path then
		append_path_chunks(chunks, item.display_path, width and math.max(1, width - reserved) or nil)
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
-- Builtin sources and mappings
-- ----------------------------------------------------------------------------

local Sources = {}

local grep_debounce_ms = 80

-- Files (<leader>sf) with path:line support
do
	local function split_file_query(query)
		if not query then
			return nil, nil
		end
		local path_query, line = query:match("^(.+):([0-9]*)$")
		if not path_query then
			return nil, nil
		end
		local last_tok
		for _, tok in ipairs(tokenize_query(path_query)) do
			if tok:match("^|+$") then
				return nil, nil
			end
			last_tok = tok
		end
		if not last_tok or last_tok:sub(1, 1) == "!" then
			return nil, nil
		end
		if not Matcher.parse_term(last_tok) then
			return nil, nil
		end
		return path_query, line
	end

	local function files_command()
		if vim.fn.executable("rg") == 1 then
			return { "rg", "--files", "--color=never", "-0" }, "rg"
		elseif vim.fn.executable("fd") == 1 then
			return { "fd", "--type=f", "--color=never", "-0" }, "fd"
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
				"-z",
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
			local body, path_filters, path_err = PathFilter.parse(query, true)
			if path_err then
				return {}
			end
			local path_query, line = split_file_query(body)
			local filtered_files = vim.tbl_filter(function(path)
				return PathFilter.matches(path, path_filters)
			end, all_files)
			local inds = Matcher.match_indices(filtered_files, path_query or body)
			local lnum = tonumber(line)
			lnum = lnum and lnum > 0 and lnum or nil
			local out = {}
			for i = 1, #inds do
				local path = filtered_files[inds[i]]
				out[i] = lnum and { path = path, lnum = lnum } or path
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
			local ok, started = pcall(vim.system, cmd, { cwd = cwd, text = false }, function(res)
				proc = nil
				if closed then
					return
				end
				local list = {}
				if res.code == 0 and res.stdout and res.stdout ~= "" then
					list = vim.split(res.stdout, "\0", { plain = true, trimempty = true })
				elseif res.code ~= 0 then
					vim.schedule(function()
						if not closed then
							vim.notify(
								("%s failed: %s"):format(tool, sanitize_line(res.stderr or "unknown error")),
								vim.log.levels.WARN
							)
						end
					end)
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
			if ok then
				proc = started
			else
				all_files = {}
				vim.schedule(function()
					if not closed then
						vim.notify(("%s failed: %s"):format(tool, sanitize_line(started)), vim.log.levels.WARN)
					end
				end)
			end
		end

		_G._my_picker.open({
			cwd = cwd,
			history = opts.history or "files",
			source = {
				name = ("Files (%s)"):format(tool),
				path_filter = true,
				highlight_matches = true,
				allow_marked = true,
				show = ItemPresenters.file,
				highlight_query = function(query)
					local body, _, err = PathFilter.parse(query, true)
					if err then
						return ""
					end
					return split_file_query(body) or body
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
				preview = Preview.location,
				choose = EditorActions.open_location,
			},
		})
	end
end

-- Live grep (<leader>sg) using streaming vim.system
function Sources.grep(opts)
	opts = opts or {}
	local cwd = opts.cwd or vim.fn.getcwd()
	if vim.fn.executable("rg") ~= 1 then
		vim.notify("Live grep requires rg", vim.log.levels.ERROR)
		return
	end

	local mode = opts.mode or "regex"
	local function title_for(m)
		return ("Grep (live, rg %s)"):format(m)
	end

	_G._my_picker.open({
		cwd = cwd,
		history = opts.history or "grep_live",
		source = {
			name = title_for(mode),
			highlight_matches = false,
			allow_marked = true,
			show = ItemPresenters.grep,
			path_filter = true,
			search = function(filter, done, stream)
				local body, path_filters, path_err = PathFilter.parse(filter.query, true)
				if path_err then
					done({})
					return nil
				end
				if body == "" then
					done({})
					return nil
				end
				local case_flag = vim.o.ignorecase and (vim.o.smartcase and "--smart-case" or "--ignore-case")
					or "--case-sensitive"
				local cmd = {
					"rg",
					"--line-buffered",
					"--with-filename",
					"--column",
					"--line-number",
					"--no-heading",
					"--field-match-separator",
					"\\x00",
					"--color=never",
					mode == "regex" and "--no-fixed-strings" or "--fixed-strings",
					case_flag,
					"--",
					body,
				}
				local max_results = math.max(1, math.floor(tonumber(opts.max_results) or 10000))
				local max_record_bytes = opts.max_record_bytes or (256 * 1024)
				local max_stderr_bytes = 8192
				local aborted = false
				local capped = false
				local killed = false
				local accepted = 0
				local read_error = nil
				local stderr_buf = ""
				local pending_chunks = {}
				local pending_bytes = 0
				local proc
				local timer

				local function stop_proc()
					if proc and not killed then
						killed = true
						local p = proc
						pcall(function()
							if type(p.is_closing) ~= "function" or not p:is_closing() then
								p:kill(9)
							end
						end)
					end
				end

				local function parse_record(raw)
					local z1 = raw:find("\0", 1, true)
					local z2 = z1 and raw:find("\0", z1 + 1, true)
					local z3 = z2 and raw:find("\0", z2 + 1, true)
					if not z3 then
						return nil
					end
					local path = raw:sub(1, z1 - 1)
					local lnum = tonumber(raw:sub(z1 + 1, z2 - 1))
					local col = tonumber(raw:sub(z2 + 1, z3 - 1))
					if path == "" or not lnum or lnum < 1 or not col or col < 1 then
						return nil
					end
					local text = raw:sub(z3 + 1)
					if text:sub(-1) == "\r" then
						text = text:sub(1, -2)
					end
					return {
						path = path,
						lnum = lnum,
						col = col,
						line = text,
					}
				end

				local function on_stdout(err, data)
					if aborted or capped or read_error then
						return
					end
					if err then
						read_error = tostring(err)
						stop_proc()
						return
					end
					if data == nil then
						if pending_bytes > max_record_bytes then
							read_error = "rg output line exceeded size limit"
							pending_chunks, pending_bytes = {}, 0
							return
						end
						if pending_bytes > 0 then
							local tail = table.concat(pending_chunks)
							pending_chunks, pending_bytes = {}, 0
							local item = parse_record(tail)
							if item then
								if not PathFilter.matches(item.path, path_filters) then
									return
								end
								accepted = accepted + 1
								stream.push({ item })
								if accepted >= max_results then
									capped = true
								end
							else
								read_error = "malformed rg output"
							end
						end
						return
					end
					if data == "" then
						return
					end
					pending_chunks[#pending_chunks + 1] = data
					pending_bytes = pending_bytes + #data
					if not data:find("\n", 1, true) then
						if pending_bytes > max_record_bytes then
							read_error = "rg output line exceeded size limit"
							pending_chunks, pending_bytes = {}, 0
							stop_proc()
						end
						return
					end

					local buf = table.concat(pending_chunks)
					pending_chunks, pending_bytes = {}, 0
					local batch = {}
					local pos = 1
					local len = #buf
					while pos <= len do
						local z1 = buf:find("\0", pos, true)
						local z2 = z1 and buf:find("\0", z1 + 1, true)
						local z3 = z2 and buf:find("\0", z2 + 1, true)
						local nl = z3 and buf:find("\n", z3 + 1, true)
						if not nl then
							local rem = buf:sub(pos)
							if #rem > max_record_bytes then
								read_error = "rg output line exceeded size limit"
								stop_proc()
							else
								pending_chunks[1] = rem
								pending_bytes = #rem
							end
							break
						end
						if nl - pos > max_record_bytes then
							read_error = "rg output line exceeded size limit"
							stop_proc()
							break
						end
						local item = parse_record(buf:sub(pos, nl - 1))
						pos = nl + 1
						if not item then
							read_error = "malformed rg output"
							stop_proc()
							break
						end
						if PathFilter.matches(item.path, path_filters) then
							accepted = accepted + 1
							batch[#batch + 1] = item
						end
						if accepted >= max_results then
							capped = true
							break
						end
					end
					if #batch > 0 then
						stream.push(batch)
					end
					if capped then
						stop_proc()
					end
				end

				local function on_stderr(_, data)
					if aborted or not data or data == "" or #stderr_buf >= max_stderr_bytes then
						return
					end
					stderr_buf = stderr_buf .. data:sub(1, max_stderr_bytes - #stderr_buf)
				end

				local function run()
					if aborted then
						return
					end
					local ok, started = pcall(vim.system, cmd, {
						cwd = filter.cwd,
						text = false,
						timeout = 5000,
						stdout = on_stdout,
						stderr = on_stderr,
					}, function(res)
						proc = nil
						if aborted then
							return
						end
						if read_error then
							stream.fail("rg failed: " .. sanitize_line(read_error))
							return
						end
						if res.code == 124 then
							stream.fail("rg timed out")
							return
						end
						if capped and (res.code == 0 or res.signal == 9 or res.signal == 15) then
							stream.finish({ truncated = true })
							return
						end
						if res.code == 0 and (res.signal == nil or res.signal == 0) then
							stream.finish()
							return
						end
						if res.code == 1 and accepted == 0 and (res.signal == nil or res.signal == 0) then
							stream.finish()
							return
						end
						local msg = stderr_buf ~= "" and stderr_buf
							or (res.stderr and res.stderr ~= "" and res.stderr)
							or (res.signal and res.signal ~= 0 and ("signal " .. tostring(res.signal)))
							or ("exit code " .. tostring(res.code))
						stream.fail("rg failed: " .. sanitize_line(msg))
					end)
					if ok then
						proc = started
					else
						stream.fail("rg failed: " .. sanitize_line(started))
					end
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
					close_timer(timer)
					timer = nil
					stop_proc()
				end
			end,
			mappings = {
				["<M-e>"] = function(session)
					mode = mode == "regex" and "plain" or "regex"
					session.set_title(title_for(mode))
					session.refresh()
				end,
			},
			preview = Preview.location,
			choose = EditorActions.open_location,
		},
	})
end

-- Buffers (<leader>sb)
do
	local function collect_buffers(cwd)
		local output = api.nvim_exec2("buffers", { output = true }).output
		local items = {}
		for _, line in ipairs(vim.split(output, "\n", { trimempty = true })) do
			local buf_str = line:match("^%s*(%d+)")
			local name = line:match('"(.*)"')
			local bufnr = tonumber(buf_str)
			local bt = bufnr and api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].buftype or nil
			if bt == "" or bt == "acwrite" then
				local path = Location.buffer_path(bufnr)
				if path then
					name = Location.display_path(path, cwd)
				end
				items[#items + 1] = {
					text = name or "[No Name]",
					bufnr = bufnr,
				}
			end
		end
		return items
	end

	local function delete_buffer_safe(bufnr)
		if not Location.valid_buffer(bufnr) then
			return false
		end
		if vim.bo[bufnr].modified then
			return false, "modified"
		end
		local wins = vim.fn.win_findbuf(bufnr)
		for _, win in ipairs(wins) do
			if api.nvim_win_is_valid(win) and vim.wo[win].winfixbuf then
				return false, "winfixbuf"
			end
		end
		if #wins > 0 then
			local alt = vim.fn.bufnr("#")
			local replacement = (
					alt > 0
					and alt ~= bufnr
					and Location.valid_buffer(alt)
					and vim.bo[alt].buflisted
					and (vim.bo[alt].buftype == "" or vim.bo[alt].buftype == "acwrite")
				)
					and alt
				or nil
			if not replacement then
				for _, b in ipairs(api.nvim_list_bufs()) do
					if
						b ~= bufnr
						and api.nvim_buf_is_valid(b)
						and vim.bo[b].buflisted
						and (vim.bo[b].buftype == "" or vim.bo[b].buftype == "acwrite")
					then
						replacement = b
						break
					end
				end
			end
			for _, win in ipairs(wins) do
				if api.nvim_win_is_valid(win) then
					if replacement then
						pcall(api.nvim_win_set_buf, win, replacement)
					else
						local scratch = api.nvim_create_buf(true, false)
						pcall(api.nvim_win_set_buf, win, scratch)
						replacement = scratch
					end
				end
			end
		end
		pcall(vim.cmd, "silent bdelete " .. bufnr)
		return not api.nvim_buf_is_valid(bufnr) or not vim.bo[bufnr].buflisted
	end

	function Sources.buffers()
		local cwd = vim.fn.getcwd()
		local items = collect_buffers(cwd)

		_G._my_picker.open({
			cwd = cwd,
			history = "buffers",
			source = {
				name = "Buffers",
				path_filter = true,
				allow_marked = true,
				items = items,
				show = ItemPresenters.buffer,
				preview = Preview.location,
				choose = EditorActions.open_location,
				mappings = {
					["<M-d>"] = function(session)
						local targets = session.targets()
						if #targets == 0 then
							return
						end
						local deleted, skipped_mod, skipped_fix = 0, 0, 0
						for _, item in ipairs(targets) do
							local ok, reason = delete_buffer_safe(item.bufnr)
							if ok then
								deleted = deleted + 1
							elseif reason == "modified" then
								skipped_mod = skipped_mod + 1
							elseif reason == "winfixbuf" then
								skipped_fix = skipped_fix + 1
							end
						end
						if skipped_mod > 0 or skipped_fix > 0 then
							local parts = {}
							if skipped_mod > 0 then
								parts[#parts + 1] = skipped_mod .. " modified"
							end
							if skipped_fix > 0 then
								parts[#parts + 1] = skipped_fix .. " winfixbuf"
							end
							vim.notify("Skipped " .. table.concat(parts, ", ") .. " buffer(s)", vim.log.levels.WARN)
						end
						if deleted > 0 then
							session.set_items(collect_buffers(cwd))
						end
					end,
				},
			},
		})
	end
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
				Preview.location(buf, { path = item.filename, filetype = "help" }, ctx, function(lines)
					local needle = "*" .. item.name .. "*"
					for lnum, line in ipairs(lines) do
						if line:find(needle, 1, true) then
							return lnum
						end
					end
				end)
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
	local project = vim.uv.fs_realpath(cwd) or cwd
	local items = {}
	local seen = {}
	for _, raw in ipairs(vim.v.oldfiles or {}) do
		local path = raw ~= "" and vim.uv.fs_realpath(vim.fs.abspath(raw, { cwd = cwd }))
		local relative = path and Location.relative_path(path, project)
		if relative and not seen[path] and vim.fn.filereadable(path) == 1 then
			seen[path] = true
			items[#items + 1] = relative
		end
	end

	_G._my_picker.open({
		cwd = cwd,
		history = "recent",
		source = {
			name = "Old files",
			path_filter = true,
			allow_marked = true,
			items = items,
			preserve_order = true,
			show = ItemPresenters.file,
			preview = Preview.location,
			choose = EditorActions.open_location,
		},
	})
end

-- Marks (<leader>sm)
function Sources.marks()
	local cwd = vim.fn.getcwd()
	local origin_buf = api.nvim_get_current_buf()

	local function collect_marks()
		local items = {}
		local function populate(mark_list, fallback_bufnr)
			for _, info in ipairs(mark_list) do
				local bufnr = info.pos[1] > 0 and info.pos[1] or fallback_bufnr
				bufnr = Location.valid_buffer(bufnr) and bufnr or nil
				local path = bufnr and Location.buffer_path(bufnr)
				if not path and type(info.file) == "string" and info.file ~= "" then
					-- getmarklist() may shorten a global mark's file to ~/….
					path = vim.fs.abspath(info.file, { cwd = cwd })
				end
				local display_path = path and Location.display_path(path, cwd)
				local lnum, col = info.pos[2], math.abs(info.pos[3])
				local mark = info.mark:sub(2)
				items[#items + 1] = {
					text = ("%s │ %s%s│%s"):format(mark, display_path and (display_path .. "│") or "", lnum, col),
					mark = mark,
					bufnr = bufnr,
					path = path,
					display_path = display_path,
					lnum = lnum,
					col = col,
				}
			end
		end
		if Location.valid_buffer(origin_buf) then
			populate(vim.fn.getmarklist(origin_buf), origin_buf)
		end
		populate(vim.fn.getmarklist(), nil)
		return items
	end

	_G._my_picker.open({
		cwd = cwd,
		history = "marks",
		source = {
			name = "Marks (all)",
			path_filter = true,
			allow_marked = true,
			items = collect_marks(),
			show = ItemPresenters.mark,
			preview = Preview.location,
			choose = EditorActions.open_location,
			mappings = {
				["<M-d>"] = function(session)
					local targets = session.targets()
					if #targets == 0 then
						return
					end
					local deleted = 0
					for _, item in ipairs(targets) do
						local mark = item.mark
						if type(mark) == "string" and mark:match("^[a-z]$") then
							if Location.valid_buffer(origin_buf) and pcall(api.nvim_buf_del_mark, origin_buf, mark) then
								deleted = deleted + 1
							end
						elseif type(mark) == "string" and mark:match("^[A-Z]$") then
							if pcall(api.nvim_del_mark, mark) then
								deleted = deleted + 1
							end
						end
					end
					if deleted > 0 then
						session.set_items(collect_marks())
					else
						vim.notify("Only a-z / A-Z marks can be deleted", vim.log.levels.INFO)
					end
				end,
			},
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

-- Quickfix / Location list (buffer-local `cp` in qf windows)
do
	local function resolve_qf_target_win(qf_win, filewinid)
		if filewinid and filewinid > 0 and filewinid ~= qf_win and api.nvim_win_is_valid(filewinid) and vim.fn.win_gettype(filewinid) == "" then
			return filewinid
		end
		if not api.nvim_win_is_valid(qf_win) then
			return nil
		end
		local tab = api.nvim_win_get_tabpage(qf_win)
		local tabnr = api.nvim_tabpage_get_number(tab)
		local prevnr = vim.fn.tabpagewinnr(tabnr, "#")
		local prev = prevnr > 0 and vim.fn.win_getid(prevnr, tabnr) or 0
		if prev > 0 and prev ~= qf_win and api.nvim_win_is_valid(prev) and vim.fn.win_gettype(prev) == "" then
			return prev
		end
		for _, w in ipairs(api.nvim_tabpage_list_wins(tab)) do
			if w ~= qf_win and vim.fn.win_gettype(w) == "" then
				return w
			end
		end
	end

	local function format_qf_loc(lnum, col)
		if lnum and col then
			return (":%d:%d"):format(lnum, col)
		elseif lnum then
			return (":%d"):format(lnum)
		end
		return ""
	end

	local function qf_label(display_path, lnum, col, raw, line)
		if not display_path or lnum or col or (raw.pattern or "") ~= "" then
			return nil
		end
		local trimmed = vim.trim(line)
		if trimmed:match("^%u[%u%d]*$") and display_width(trimmed) <= 4 then
			return trimmed
		end
	end

	local function make_qf_presenter(label_width)
		return function(item, width)
			local text = sanitize_line(item.line or item.text or "")
			local shown = item.display_path
			if not shown or shown == "" then
				return { { width and fit_text(text, width) or text } }
			end
			if item.label then
				local chunks = {}
				local icon, icon_hl = file_icon(shown)
				if icon then
					chunks[#chunks + 1] = { icon .. " ", icon_hl }
				end
				local pad = math.max(0, label_width - display_width(item.label))
				if pad > 0 then
					chunks[#chunks + 1] = { string.rep(" ", pad), "PickerLine" }
				end
				chunks[#chunks + 1] = { item.label, "PickerLabel" }
				chunks[#chunks + 1] = { " │ ", "PickerLine" }
				local used = chunks_width(chunks)
				append_path_chunks(chunks, shown, width and math.max(1, width - used) or nil)
				return chunks
			end
			local loc = format_qf_loc(item.lnum, item.col)
			local suffix = text ~= "" and (loc .. " │ ") or loc
			local chunks = {}
			append_file_path(chunks, shown, width, display_width(suffix))
			if suffix ~= "" then
				chunks[#chunks + 1] = { suffix, "PickerLine" }
			end
			if text ~= "" then
				local used = chunks_width(chunks)
				chunks[#chunks + 1] = { width and fit_text(text, math.max(0, width - used)) or text }
			end
			return chunks
		end
	end

	local function qf_list_unchanged(is_loclist, qf_win, filewinid, expected_id, expected_tick)
		local check
		if is_loclist then
			local owner = (filewinid and filewinid > 0 and api.nvim_win_is_valid(filewinid) and filewinid)
				or (api.nvim_win_is_valid(qf_win) and qf_win)
			if not owner then
				return false
			end
			check = vim.fn.getloclist(owner, { id = 0, changedtick = 0 })
		else
			check = vim.fn.getqflist({ id = 0, changedtick = 0 })
		end
		return check.id == expected_id and check.changedtick == expected_tick
	end

	function Sources.quickfix()
		local qf_win = api.nvim_get_current_win()
		local info = vim.fn.getwininfo(qf_win)[1] or {}
		local is_loclist = info.loclist == 1
		local list = is_loclist
				and vim.fn.getloclist(qf_win, { id = 0, changedtick = 0, filewinid = 0, title = 1, items = 1, context = 1 })
			or vim.fn.getqflist({ id = 0, changedtick = 0, title = 1, items = 1, context = 1 })
		local raw_items = list.items or {}
		if #raw_items == 0 then
			vim.notify((is_loclist and "Location list" or "Quickfix list") .. " is empty", vim.log.levels.INFO)
			return
		end

		local cwd = vim.fn.getcwd()
		local label_width = 0

		local function build_items(src_raw)
			local out = {}
			local max_label = 0
			for idx, raw in ipairs(src_raw) do
				local bufnr = Location.valid_buffer(raw.bufnr) and raw.bufnr or nil
				local abs_path = bufnr and Location.buffer_path(bufnr) or nil
				local buf_name = bufnr and api.nvim_buf_get_name(bufnr) or ""
				local uri = Location.uri_scheme(buf_name) and buf_name or nil
				local real_path = uri and Location.resolve_scheme_real(uri) or nil
				local real_file = real_path and vim.fn.isdirectory(real_path) == 0 and real_path or nil
				local display_path
				if abs_path then
					display_path = Location.display_path(abs_path, cwd)
				elseif real_file then
					display_path = Location.display_path(real_file, cwd)
				elseif uri then
					display_path = uri
				elseif buf_name ~= "" then
					display_path = buf_name
				end
				local lnum = raw.lnum and raw.lnum > 0 and raw.lnum or nil
				local col = raw.col and raw.col > 0 and raw.col or nil
				local vcol = raw.vcol == 1 or nil
				local pattern = type(raw.pattern) == "string" and raw.pattern ~= "" and raw.pattern or nil
				local pos_end = raw.end_lnum
						and raw.end_lnum > 0
						and { raw.end_lnum, math.max(0, (raw.end_col or 1) - 1) }
					or nil
				local line = sanitize_line(raw.text or "")
				local label = qf_label(display_path, lnum, col, raw, line)
				if label then
					max_label = math.max(max_label, display_width(label))
				end
				local loc = format_qf_loc(lnum, col)
				local ordinal
				if label and display_path then
					ordinal = label .. " │ " .. display_path
				elseif display_path then
					ordinal = display_path .. loc .. (line ~= "" and (" │ " .. line) or "")
				else
					ordinal = line
				end
				out[idx] = {
					qf_idx = idx,
					raw = raw,
					bufnr = bufnr,
					uri = uri,
					path = abs_path,
					real_path = real_file,
					display_path = display_path,
					lnum = lnum,
					col = col,
					vcol = vcol,
					pattern = pattern,
					pos_end = pos_end,
					line = line,
					label = label,
					ordinal = ordinal,
				}
			end
			label_width = max_label
			return out
		end

		local items = build_items(raw_items)

		local kind = is_loclist and "Loclist" or "Quickfix"
		local list_title = sanitize_line(list.title or "")
		local title = list_title ~= "" and (kind .. ": " .. list_title) or kind

		local function build_payload(selected, new_title)
			local out = vim.tbl_map(function(entry)
				return entry.raw
			end, selected)
			local payload = { items = out, title = new_title, nr = "$" }
			if
				type(list.context) == "table"
				and vim.islist(list.context.items)
				and #list.context.items == #raw_items
			then
				local next_ctx = vim.tbl_extend("force", {}, list.context)
				next_ctx.items = vim.tbl_map(function(entry)
					return list.context.items[entry.qf_idx]
				end, selected)
				payload.context = next_ctx
			end
			return payload
		end

		_G._my_picker.open({
			cwd = cwd,
			history = is_loclist and "loclist" or "quickfix",
			source = {
				name = title,
				path_filter = true,
				allow_marked = true,
				items = items,
				show = function(item, width)
					return make_qf_presenter(label_width)(item, width)
				end,
				preview = Preview.location,
				mappings = {
					["<M-d>"] = function(session)
						local targets = session.targets()
						if #targets == 0 then
							return
						end
						if not qf_list_unchanged(is_loclist, qf_win, list.filewinid, list.id, list.changedtick) then
							vim.notify(kind .. " list changed; reopen picker", vim.log.levels.WARN)
							return
						end
						local drop = {}
						for _, entry in ipairs(targets) do
							drop[entry.qf_idx] = true
						end
						local kept = {}
						for _, entry in ipairs(items) do
							if not drop[entry.qf_idx] then
								kept[#kept + 1] = entry
							end
						end
						local payload = build_payload(kept, list.title or "")
						if is_loclist then
							local owner = (list.filewinid and list.filewinid > 0 and api.nvim_win_is_valid(list.filewinid) and list.filewinid)
								or (api.nvim_win_is_valid(qf_win) and qf_win)
							if not owner then
								vim.notify("Location list owner window is no longer valid", vim.log.levels.WARN)
								return
							end
							if vim.fn.setloclist(owner, {}, " ", payload) ~= 0 then
								vim.notify("Failed to update location list", vim.log.levels.ERROR)
								return
							end
							list = vim.fn.getloclist(owner, { id = 0, changedtick = 0, filewinid = 0, title = 1, items = 1, context = 1 })
						else
							if vim.fn.setqflist({}, " ", payload) ~= 0 then
								vim.notify("Failed to update quickfix list", vim.log.levels.ERROR)
								return
							end
							list = vim.fn.getqflist({ id = 0, changedtick = 0, title = 1, items = 1, context = 1 })
						end
						raw_items = list.items or {}
						items = build_items(raw_items)
						if #items == 0 then
							session.close()
						else
							session.set_items(items)
						end
					end,
				},
				choose = function(item, ctx)
					if not item then
						return
					end
					if not qf_list_unchanged(is_loclist, qf_win, list.filewinid, list.id, list.changedtick) then
						vim.notify(kind .. " list changed; reopen picker", vim.log.levels.WARN)
						return
					end
					local has_target = item.bufnr ~= nil or item.path ~= nil or item.uri ~= nil
					if not has_target then
						if api.nvim_win_is_valid(qf_win) then
							pcall(api.nvim_set_current_win, qf_win)
							pcall(api.nvim_win_set_cursor, qf_win, { item.qf_idx, 0 })
						end
						return
					end
					local target_win = resolve_qf_target_win(qf_win, list.filewinid)
					if target_win then
						pcall(api.nvim_set_current_win, target_win)
					elseif vim.bo.buftype ~= "" or vim.wo.winfixbuf then
						vim.cmd("botright split")
					end
					if not ctx.action then
						local cmd = ("silent %d%s"):format(item.qf_idx, is_loclist and "ll" or "cc")
						if pcall(vim.cmd, cmd) then
							pcall(vim.cmd, "normal! zvzz")
							return
						end
					end
					if is_loclist then
						local owner = (list.filewinid and list.filewinid > 0 and api.nvim_win_is_valid(list.filewinid) and list.filewinid)
							or (api.nvim_win_is_valid(qf_win) and qf_win)
						if owner then
							pcall(vim.fn.setloclist, owner, {}, "a", { id = list.id, idx = item.qf_idx })
						end
					else
						pcall(vim.fn.setqflist, {}, "a", { id = list.id, idx = item.qf_idx })
					end
					EditorActions.open_location(item, ctx)
				end,
				choose_marked = function(marked, ctx)
					if #marked == 0 then
						return
					end
					local new_title = ctx.title .. (ctx.query ~= "" and (" : " .. ctx.query) or "")
					local payload = build_payload(marked, new_title)
					if is_loclist then
						local owner = (list.filewinid and list.filewinid > 0 and api.nvim_win_is_valid(list.filewinid) and list.filewinid)
							or (api.nvim_win_is_valid(qf_win) and qf_win)
						if not owner then
							vim.notify("Location list owner window is no longer valid", vim.log.levels.WARN)
							return
						end
						if vim.fn.setloclist(owner, {}, " ", payload) ~= 0 then
							vim.notify("Failed to update location list", vim.log.levels.ERROR)
							return
						end
						pcall(api.nvim_win_call, owner, function()
							vim.cmd("lopen")
						end)
					else
						if vim.fn.setqflist({}, " ", payload) ~= 0 then
							vim.notify("Failed to update quickfix list", vim.log.levels.ERROR)
							return
						end
						vim.cmd("botright copen")
					end
				end,
			},
		})
	end
end

-- Jumplist (<leader>sj) — newest first, preserve_order
do
	local function present_jump(item, width)
		local loc = (":%d:%d"):format(item.lnum or 1, item.col or 1)
		local text = sanitize_line(item.line or "")
		local suffix = text ~= "" and (loc .. " │ ") or loc
		local chunks = {}
		append_file_path(chunks, item.display_path or item.path or "", width, display_width(suffix))
		chunks[#chunks + 1] = { suffix, "PickerLine" }
		if text ~= "" then
			local used = chunks_width(chunks)
			chunks[#chunks + 1] = { width and fit_text(text, math.max(0, width - used)) or text }
		end
		return chunks
	end

	function Sources.jumplist()
		local cwd = vim.fn.getcwd()
		local jumps = vim.fn.getjumplist()[1] or {}
		local items = {}
		for i = #jumps, 1, -1 do
			local j = jumps[i]
			local bufnr = Location.valid_buffer(j.bufnr) and j.bufnr or nil
			local abs_path = bufnr and Location.buffer_path(bufnr) or nil
			local buf_name = bufnr and api.nvim_buf_get_name(bufnr) or ""
			local uri = Location.uri_scheme(buf_name) and buf_name or nil
			if not abs_path and not uri and type(j.filename) == "string" and j.filename ~= "" then
				abs_path = vim.fs.abspath(j.filename, { cwd = cwd })
			end
			if abs_path or uri then
				local real_path = uri and Location.resolve_scheme_real(uri) or nil
				local real_file = real_path and vim.fn.isdirectory(real_path) == 0 and real_path or nil
				local display_path = abs_path and Location.display_path(abs_path, cwd)
					or (real_file and Location.display_path(real_file, cwd))
					or uri
				local lnum = math.max(1, tonumber(j.lnum) or 1)
				local col = math.max(1, (tonumber(j.col) or 0) + 1)
				local line = ""
				if bufnr and api.nvim_buf_is_loaded(bufnr) then
					line = sanitize_line(vim.trim(api.nvim_buf_get_lines(bufnr, lnum - 1, lnum, false)[1] or ""))
				end
				local ordinal = ("%s:%d:%d%s"):format(display_path, lnum, col, line ~= "" and (" │ " .. line) or "")
				items[#items + 1] = {
					bufnr = bufnr,
					uri = uri,
					path = abs_path,
					real_path = real_file,
					display_path = display_path,
					lnum = lnum,
					col = col,
					line = line,
					ordinal = ordinal,
				}
			end
		end
		if #items == 0 then
			vim.notify("Jumplist is empty", vim.log.levels.INFO)
			return
		end

		_G._my_picker.open({
			cwd = cwd,
			history = "jumplist",
			source = {
				name = "Jumplist",
				path_filter = true,
				allow_marked = true,
				preserve_order = true,
				items = items,
				show = present_jump,
				preview = Preview.location,
				choose = EditorActions.open_location,
			},
		})
	end
end

-- Project picker mappings & vim.ui.select
local maps = {
	{ "h", Sources.help, "Help tags" },
	{ "f", Sources.files, "Files" },
	{ "b", Sources.buffers, "Buffers" },
	{ "g", Sources.grep, "Live grep" },
	{ "o", Sources.oldfiles, "Recent files in current directory" },
	{ "m", Sources.marks, "Marks" },
	{ "j", Sources.jumplist, "Jumplist" },
	{ "r", Sources.registers, "Paste register" },
}
for _, mapping in ipairs(maps) do
	vim.keymap.set("n", "<leader>s" .. mapping[1], mapping[2], { desc = mapping[3] })
end

api.nvim_create_autocmd("FileType", {
	group = api.nvim_create_augroup("picker/qf", { clear = true }),
	pattern = "qf",
	callback = function(ev)
		vim.keymap.set("n", "cp", Sources.quickfix, { buf = ev.buf, silent = true, desc = "Open list in picker" })
	end,
})

vim.ui.select = _G._my_picker.select
