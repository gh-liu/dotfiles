-- Git/Fugitive renderers for lua/liu/qf (loaded lazily when a list involves Fugitive or Git commands).
local api, fn = vim.api, vim.fn
local M = {}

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
local BASE_PRIO = vim.hl.priorities.syntax + 5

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

local function resolve_fugitive_prefix(item, raw_fname, state)
	if #item.module > 0 or vim.startswith(raw_fname, "fugitive://") then
		return parse_fugitive_prefix(item.module, raw_fname, state and state.ref_cache or nil)
	end
end

local function is_difftool_title(title)
	return title:match("^:Git%s+.*difftool") ~= nil or title:match("^:Git%s+.*mergetool") ~= nil
end

function M.split_status_badge(text)
	local status = parse_git_status(text) or vim.trim(text or "")
	local kind, pct = status:match("^([RC])(%d+)$")
	if kind then
		return kind, tostring(tonumber(pct)) .. "%"
	end
	return status, nil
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

---@param qf table
---@param scan table
---@param items table[]
---@param bufnames table<integer, string>
---@param helpers { emit_prefix: fun(...), shorten_home: fun(string): string, highlight_col_range: fun(...), get_bufname: fun(table, integer): string }
---@return table?, table?
function M.match_renderer(qf, scan, items, bufnames, helpers)
	if not scan.has_valid then
		return nil, nil
	end

	local has_fugitive = false
	local has_log = false
	local all_status = not scan.has_pos
	local all_unmerged = all_status
	local worktree_path
	local ctx_items = scan.ctx_items

	for i, item in ipairs(items) do
		if item.valid == 1 then
			local text = vim.trim(item.text or "")
			local bufname = helpers.get_bufname(bufnames, item.bufnr)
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
				split_status_badge = M.split_status_badge,
				resolve_prefix = resolve_fugitive_prefix,
				emit_item = function(emit, _, item, idx, prefix, text, dim_repeated, layout, state)
					local status, pct = M.split_status_badge(text)
					local hl = status:find("U", 1, true) and "DiagnosticError" or (STATUS_HL[status:sub(1, 1)] or "Normal")
					emit(status, hl)
					local pad = (layout.status_max or 1) - api.nvim_strwidth(status)
					emit(string.rep(" ", (pad > 0 and pad or 0) + 2))
					helpers.emit_prefix(emit, prefix, nil, dim_repeated)
					if status:sub(1, 1) == "R" or status:sub(1, 1) == "C" then
						local peer = extract_peer(item, state.ctx_items and state.ctx_items[idx])
						local old = peer
							and (peer:match("^fugitive://.*//[^/]+/(.+)$") or helpers.shorten_home(fn.fnamemodify(peer, ":.")))
						if old and old ~= "" and old ~= (prefix.path or prefix.full) then
							emit("  ")
							emit("← " .. old .. (pct and (" (" .. pct .. ")") or ""), "Comment")
						elseif pct then
							emit("  ")
							emit("(" .. pct .. ")", "Comment")
						end
					end
				end,
			}, { ctx_items = ctx_items, ref_cache = {} }
		end
	end

	-- 2. fugitive_log
	if scan.title:match("^:0?,?%d*G[cl]log%f[%A]") ~= nil or has_log then
		local fmt = vim.g.fugitive_summary_format
		local w = type(fmt) == "string" and fmt:match("^%%as %%<%(?(%d+)[^%)]*%)%%an%s")
		return {
			name = "fugitive_log",
			resolve_prefix = resolve_fugitive_prefix,
			emit_text = function(emit, span, _, _, _, text, _, has_pos, state)
				local base_col = emit(text, not has_pos and "Normal" or nil, BASE_PRIO)
				highlight_log_text(span, text, base_col, state.author_width)
			end,
		}, { author_width = w and tonumber(w) or nil }
	end

	-- 3. fugitive_difftool
	if is_difftool_title(scan.title) or has_fugitive then
		return {
			name = "fugitive_difftool",
			dedup_qualifier = true,
			resolve_prefix = resolve_fugitive_prefix,
			emit_text = function(emit, span, item, _, _, text, trimmed_lead, has_pos)
				local base_col = emit(text, not has_pos and "Normal" or nil, BASE_PRIO)
				if not has_pos then
					highlight_diffstat_text(span, text, base_col)
				else
					helpers.highlight_col_range(span, item, text, base_col, trimmed_lead)
				end
			end,
		}, { ref_cache = {} }
	end

	return nil, nil
end

return M
