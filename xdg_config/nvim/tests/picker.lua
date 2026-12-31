-- From the repository root: nvim --headless -u NONE -i NONE -n '+luafile xdg_config/nvim/tests/picker.lua'
local function fail(message)
	io.stderr:write(tostring(message) .. "\n")
	io.stderr:flush()
	vim.cmd.cquit()
end

local api = vim.api
local config, root, project, source_file, target_file, outside_file, picker, test_mode

local setup_ok, setup_err = xpcall(function()
	config = vim.fn.fnamemodify("xdg_config/nvim", ":p")
	root = vim.fn.tempname()
	vim.fn.mkdir(root .. "/project", "p")
	root = assert(vim.uv.fs_realpath(root))
	test_mode = vim.env.PICKER_TEST_MODE
	local reload_state = vim.env.PICKER_TEST_RELOAD_STATE
	vim.env.XDG_STATE_HOME = reload_state or (root .. "/state")
	local plugin = vim.env.PICKER_MINI_PATH
		or vim.fn.globpath(vim.fn.stdpath("data") .. "/site/pack", "*/opt/mini.nvim", false, true)[1]
	vim.opt.runtimepath:prepend(config)
	if plugin then
		vim.opt.runtimepath:append(plugin)
	end
	vim.cmd.colorscheme("nord")
	vim.g.mapleader = " "
	vim.cmd.source(config .. "/lua/liu/config/keymaps.vim")
	require("liu.config.options")
	require("liu.config.autocmds")
	require("liu.diagnostics")
	dofile(config .. "/after/plugin/picker.lua")

	picker = assert(_G._my_picker, "_G._my_picker was not registered")
	local keys = vim.tbl_keys(picker)
	table.sort(keys)
	assert(
		vim.deep_equal(keys, { "close", "is_active", "open", "select" }),
		"Unexpected _G._my_picker public API: " .. vim.inspect(keys)
	)
	assert(_G._picker_history == nil, "_G._picker_history should be removed")
	assert(vim.ui.select == picker.select, "vim.ui.select must point to _G._my_picker.select")

	local cur_hl = api.nvim_get_hl(0, { name = "PickerCurrent", link = false }).bg
	local float_hl = api.nvim_get_hl(0, { name = "NormalFloat", link = false }).bg
	assert(cur_hl and float_hl and cur_hl ~= float_hl, "Selected picker row must contrast with NormalFloat")

	project = root .. "/project"
	source_file = project .. "/source.txt"
	target_file = project .. "/target.txt"
	outside_file = root .. "/outside.txt"
	vim.fn.writefile({ "needle", "a+b literal" }, source_file)
	vim.fn.writefile({ "needle_suffix", "needle", "other" }, target_file)
	vim.fn.writefile({ "needle" }, outside_file)
	vim.cmd.cd(project)
end, debug.traceback)
if not setup_ok then
	return fail(setup_err)
end

local function find_win_by_ft(ft)
	for _, win in ipairs(api.nvim_list_wins()) do
		local buf = api.nvim_win_get_buf(win)
		if vim.bo[buf].filetype == ft then
			return win, buf
		end
	end
	return nil, nil
end

local function current_input_text()
	local _, buf = find_win_by_ft("picker_input")
	if not buf then
		return nil
	end
	return api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
end

local function current_input_col()
	local win = find_win_by_ft("picker_input")
	if not win then
		return nil
	end
	return api.nvim_win_get_cursor(win)[2]
end

local function win_title(ft)
	local win = find_win_by_ft(ft)
	if not win then
		return ""
	end
	local title = api.nvim_win_get_config(win).title
	if type(title) == "string" then
		return title
	end
	if type(title) == "table" then
		local parts = {}
		for _, chunk in ipairs(title) do
			parts[#parts + 1] = type(chunk) == "table" and chunk[1] or tostring(chunk)
		end
		return table.concat(parts)
	end
	return ""
end

local function current_input_title()
	return win_title("picker_input")
end

local function results_lines()
	local _, buf = find_win_by_ft("picker_results")
	if not buf then
		return {}
	end
	local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
	if #lines == 1 and lines[1] == "" then
		return {}
	end
	return lines
end

local function current_result_line()
	local win, buf = find_win_by_ft("picker_results")
	if not win or not buf then
		return nil
	end
	local lines = results_lines()
	if #lines == 0 then
		return nil
	end
	local row = api.nvim_win_get_cursor(win)[1]
	return lines[row]
end

local function marked_count()
	local _, buf = find_win_by_ft("picker_results")
	if not buf then
		return 0
	end
	local ns = api.nvim_get_namespaces()["picker/results"]
	if not ns then
		return 0
	end
	local marks = api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
	local count = 0
	for _, m in ipairs(marks) do
		local vt = m[4] and m[4].virt_text
		if vt and vt[1] and vt[1][1] == "* " then
			count = count + 1
		end
	end
	return count
end

local function input_footer()
	local win = find_win_by_ft("picker_input")
	if not win then
		return ""
	end
	local footer = api.nvim_win_get_config(win).footer
	if type(footer) == "string" then
		return footer
	end
	if type(footer) == "table" then
		local parts = {}
		for _, chunk in ipairs(footer) do
			parts[#parts + 1] = type(chunk) == "table" and chunk[1] or tostring(chunk)
		end
		return table.concat(parts)
	end
	return ""
end

local function interact(open_fn, actions)
	local index = 1
	local runner = coroutine.running()
	local deadline = vim.uv.now() + 4000
	local function tick()
		local ok, err = pcall(function()
			local action = actions[index]
			if not action and not picker.is_active() then
				local resumed, resume_err = coroutine.resume(runner)
				assert(resumed, resume_err)
				return
			end
			if action and action[1]() then
				index = index + 1
				if type(action[2]) == "function" then
					action[2]()
				elseif type(action[2]) == "string" then
					api.nvim_input(action[2])
				end
			end
			assert(
				vim.uv.now() < deadline,
				("Timed out waiting for step %d (%s); active=%s input=%q cur=%q lines=%s"):format(
					index,
					action and tostring(action[2]) or "close",
					tostring(picker.is_active()),
					tostring(current_input_text()),
					tostring(current_result_line()),
					vim.inspect(results_lines())
				)
			)
			vim.defer_fn(tick, 15)
		end)
		if not ok then
			fail(err)
		end
	end
	vim.defer_fn(tick, 15)
	if type(open_fn) == "string" then
		api.nvim_input(open_fn)
	else
		open_fn()
	end
	coroutine.yield()
	assert(index == #actions + 1, "Picker closed before all steps completed")
end

local function ready()
	return picker.is_active() and find_win_by_ft("picker_input") ~= nil
end

local function has_results()
	return picker.is_active() and #results_lines() > 0
end

local function cur_has(substr)
	return function()
		local line = current_result_line()
		return line ~= nil and line:find(substr, 1, true) ~= nil
	end
end

local function query_is(expected)
	return function()
		return current_input_text() == expected
	end
end

local function col_is(col)
	return function()
		return current_input_col() == col
	end
end

local function assert_target(line)
	assert(
		vim.fn.expand("%:p") == target_file and (not line or vim.fn.line(".") == line),
		("Expected %s:%s, got %s:%d"):format(target_file, tostring(line), vim.fn.expand("%:p"), vim.fn.line("."))
	)
end

local function open_hist_picker(id, on_search)
	return function()
		picker.open({
			history = id,
			source = {
				name = "Hist " .. id,
				search = function(filter, done)
					if on_search then
						on_search(filter.query)
					end
					done({ "needle", "other", "from_b" })
				end,
			},
		})
	end
end

local function run_child(env)
	local outcome = vim.system({
		vim.v.progpath,
		"--headless",
		"-u",
		"NONE",
		"-i",
		"NONE",
		"-n",
		"+luafile xdg_config/nvim/tests/picker.lua",
	}, {
		cwd = vim.fs.dirname(vim.fs.dirname(config:gsub("/$", ""))),
		env = env,
		text = true,
		timeout = 5000,
	}):wait()
	assert(outcome.code == 0, outcome.stderr .. outcome.stdout)
end

local function run()
	if test_mode == "append" then
		interact(open_hist_picker("first"), {
			{ ready, "<C-k>" },
			{ query_is("other"), "<C-u>from_b" },
			{ query_is("from_b"), "<Esc>" },
		})
		return
	elseif test_mode == "verify_merge" then
		interact(open_hist_picker("first"), {
			{ ready, "<C-k>" },
			{ query_is("from_b"), "<C-k>" },
			{ query_is("other"), "<C-k>" },
			{ query_is("needle"), "<Esc>" },
		})
		return
	elseif test_mode == "corrupt_read" then
		local notifications = {}
		local orig_notify = vim.notify
		vim.notify = function(msg, level)
			notifications[#notifications + 1] = { msg = msg, level = level }
		end
		interact(open_hist_picker("corrupt"), {
			{ ready, "<C-k>" },
			{ query_is("needle"), "<Esc>" },
		})
		vim.wait(100, function()
			return #notifications > 0
		end)
		vim.notify = orig_notify
		assert(#notifications == 1 and notifications[1].level == vim.log.levels.WARN)
		assert(notifications[1].msg:find("ignored invalid records", 1, true))
		return
	elseif test_mode == "write_error" then
		local notifications = {}
		local orig_notify = vim.notify
		vim.notify = function(msg, level)
			notifications[#notifications + 1] = { msg = msg, level = level }
		end
		interact(open_hist_picker("unwritable"), {
			{ ready, "needle" },
			{ query_is("needle"), "<Esc>" },
		})
		assert(vim.wait(200, function()
			return #notifications > 0
		end), "Expected write failure warning")
		assert(notifications[1].level == vim.log.levels.WARN)
		interact(open_hist_picker("unwritable"), {
			{ ready, "<C-k>" },
			{ query_is("needle"), "<Esc>" },
		})
		vim.notify = orig_notify
		return
	end

	-- 0. Quickfix/diagnostic mappings remain covered independently of picker UI.
	do
		vim.cmd.edit(source_file)
		vim.api.nvim_feedkeys(vim.keycode("\\c-wF -- <C-r><C-w><CR>"), "mx", false)
		assert(vim.bo.buftype == "quickfix", "\\c should open quickfix")
		vim.cmd.cclose()
		vim.api.nvim_feedkeys(vim.keycode("\\C-wF -- <C-r><C-w><CR>"), "mx", false)
		assert(vim.bo.buftype == "quickfix", "\\C should open quickfix")
		vim.cmd.cclose()
	end

	-- 1. Core real input buffer, caret editing, static source, navigation, preview, idempotent finish
	do
		local orig_win = api.nvim_get_current_win()
		local items = {
			{ id = 1, text = "alpha item" },
			{ id = 2, text = "beta item" },
			{ id = 3, text = "gamma item" },
		}
		local confirmed, cancelled = nil, 0
		interact(function()
			picker.open({
				source = {
					name = "Static Test",
					items = items,
					preview = function(buf, item)
						api.nvim_buf_set_lines(buf, 0, -1, false, { "PREVIEW:" .. item.text })
					end,
				},
				on_confirm = function(item)
					confirmed = item
				end,
				on_cancel = function()
					cancelled = cancelled + 1
				end,
			})
		end, {
			{
				function()
					local input_win, input_buf = find_win_by_ft("picker_input")
					local _, prev_buf = find_win_by_ft("picker_preview")
					if not input_win or not prev_buf then
						return false
					end
					assert(api.nvim_get_current_win() == input_win, "Input window must be focused")
					assert(vim.bo[input_buf].buftype == "nofile", "Input buffer must be real nofile buffer")
					assert(vim.fn.mode():sub(1, 1) == "i", "Picker must enter insert mode")
					local plines = api.nvim_buf_get_lines(prev_buf, 0, 1, false)
					return plines[1] == "PREVIEW:alpha item"
				end,
				"<Down>",
			},
			{ cur_has("beta item"), "<C-n>" },
			{ cur_has("gamma item"), "<C-p>" },
			{ cur_has("beta item"), "bet" },
			{ query_is("bet"), "<C-a>" },
			{ col_is(0), "<C-f>" },
			{ col_is(1), "<C-b>" },
			{ col_is(0), "<C-e>" },
			{ col_is(3), "<Home>" },
			{ col_is(0), "<End>" },
			{
				function()
					return col_is(3)() and cur_has("beta item")()
				end,
				"<CR>",
			},
		})
		assert(confirmed == items[2], "Static source must return exact selected item")
		assert(cancelled == 0, "Confirm must not fire on_cancel")
		assert(api.nvim_get_current_win() == orig_win, "Focus must return to origin window")
		assert(not picker.is_active(), "Picker must be inactive after confirm")
		-- Idempotent close when already inactive must not fire on_cancel.
		picker.close()
		assert(cancelled == 0)
	end

	-- 2. Stale async generation protection + abort + close idempotence
	do
		local pending_done = {}
		local aborted = {}
		local cancel_calls = 0
		interact(function()
			picker.open({
				source = {
					name = "Async Test",
					preview = function(buf, item)
						api.nvim_buf_set_lines(buf, 0, -1, false, { item })
					end,
					search = function(filter, done)
						local q = filter.query
						pending_done[q] = done
						return function()
							aborted[q] = (aborted[q] or 0) + 1
						end
					end,
				},
				on_cancel = function()
					cancel_calls = cancel_calls + 1
				end,
			})
		end, {
			{
				function()
					return pending_done[""] ~= nil
				end,
				"old",
			},
			{
				function()
					return pending_done["old"] ~= nil and aborted[""] == 1
				end,
				"<C-u>new",
			},
			{
				function()
					return pending_done["new"] ~= nil and aborted["old"] == 1
				end,
				function()
					pending_done["new"]({ "fresh_result" })
				end,
			},
			{
				cur_has("fresh_result"),
				function()
					-- Stale callback arrives AFTER fresh result; must be ignored by generation guard.
					pending_done["old"]({ "stale_result" })
					assert(
						current_result_line() == "fresh_result",
						"Stale async result overwrote fresh result: " .. tostring(current_result_line())
					)
					local _, preview = find_win_by_ft("picker_preview")
					assert(api.nvim_buf_get_lines(preview, 0, -1, false)[1] == "fresh_result")
					api.nvim_input("<C-u>pending")
				end,
			},
			{
				function()
					return pending_done.pending ~= nil
				end,
				function()
					local _, preview = find_win_by_ft("picker_preview")
					assert(api.nvim_buf_get_lines(preview, 0, -1, false)[1] == "", "Pending search must clear preview")
					picker.close()
					picker.close()
				end,
			},
		})
		assert(cancel_calls == 1, "Idempotent finish must fire on_cancel once, got " .. cancel_calls)
		-- The newest task already completed; finish must not abort a completed search.
		assert((aborted["new"] or 0) == 0, "Completed search must not be aborted")
		-- Delivering stale async callbacks (both completed and pending) after close must be harmless no-ops.
		pending_done["new"]({ "after_close" })
		pending_done.pending({ "after_close_pending" })
		assert(not picker.is_active())
	end

	-- 3. vim.ui.select: false, nil item, empty list, nil opts, cancel, chained select
	do
		-- Selecting false must preserve false (not treat as nil/cancel).
		local got_choice, got_idx, got_argc, calls = "unset", -1, -1, 0
		interact(function()
			vim.ui.select({ true, false }, { prompt = "Boolean:" }, function(...)
				got_argc = select("#", ...)
				got_choice, got_idx = ...
				calls = calls + 1
			end)
		end, {
			{ cur_has("true"), "<Down>" },
			{ cur_has("false"), "<CR>" },
		})
		assert(calls == 1 and got_argc == 2 and got_choice == false and got_idx == 2, "select(false) failed")

		-- Selecting a nil item slot must pass (nil, 1) with 2 args.
		got_choice, got_idx, got_argc, calls = "unset", -1, -1, 0
		interact(function()
			vim.ui.select({ [1] = nil, [2] = "second" }, {
				format_item = function(x)
					return x == nil and "<none>" or x
				end,
			}, function(...)
				got_argc = select("#", ...)
				got_choice, got_idx = ...
				calls = calls + 1
			end)
		end, {
			{ cur_has("<none>"), "<CR>" },
		})
		assert(calls == 1 and got_argc == 2 and got_choice == nil and got_idx == 1, "select(nil item) failed")

		-- Cancel via <Esc> passes (nil, nil) with 2 args, once.
		local obj = {}
		got_choice, got_idx, got_argc, calls = "unset", -1, -1, 0
		interact(function()
			vim.ui.select({ obj }, {
				format_item = function()
					return "one item"
				end,
			}, function(...)
				got_argc = select("#", ...)
				got_choice, got_idx = ...
				calls = calls + 1
			end)
		end, {
			{ cur_has("one item"), "<Esc>" },
		})
		assert(calls == 1 and got_argc == 2 and got_choice == nil and got_idx == nil, "select(cancel) failed")

		-- Empty list invokes on_choice(nil, nil) immediately without activating picker.
		got_choice, got_idx, got_argc, calls = "unset", -1, -1, 0
		vim.ui.select({}, nil, function(...)
			got_argc = select("#", ...)
			got_choice, got_idx = ...
			calls = calls + 1
		end)
		assert(calls == 1 and got_argc == 2 and got_choice == nil and got_idx == nil and not picker.is_active())

		-- nil opts accepted per Neovim contract.
		local nil_opts_choice, nil_opts_idx
		interact(function()
			vim.ui.select({ "plain item" }, nil, function(choice, idx)
				nil_opts_choice, nil_opts_idx = choice, idx
			end)
		end, {
			{ cur_has("plain item"), "<CR>" },
		})
		assert(nil_opts_choice == "plain item" and nil_opts_idx == 1)

		-- Chained vim.ui.select inside on_choice (used by gopls interactive prompts).
		local first_choice, second_choice
		interact(function()
			vim.ui.select({ "step1" }, { prompt = "First" }, function(c1)
				first_choice = c1
				vim.ui.select({ "step2a", "step2b" }, { prompt = "Second" }, function(c2)
					second_choice = c2
				end)
			end)
		end, {
			{ cur_has("step1"), "<CR>" },
			{ cur_has("step2a"), "<Down>" },
			{ cur_has("step2b"), "<CR>" },
		})
		assert(first_choice == "step1" and second_choice == "step2b", "Chained vim.ui.select failed")
	end

	-- 4. Oldfiles (<leader>so): current_dir + preserve_order
	do
		vim.v.oldfiles = { outside_file, target_file, source_file }
		interact(" so", {
			{
				function()
					local lines = results_lines()
					return #lines == 2
						and lines[1]:find("target.txt", 1, true) ~= nil
						and lines[2]:find("source.txt", 1, true) ~= nil
				end,
				"<CR>",
			},
		})
		assert_target()
	end

	-- 4b. Picker confirm dispatches after leaving insert mode so fold cache is computed.
	do
		local fold_file = project .. "/fold-picker.lua"
		vim.fn.writefile({ "local function f()", "  return 1", "end", "return f" }, fold_file)
		local augroup = api.nvim_create_augroup("picker_fold_test", { clear = true })
		api.nvim_create_autocmd("BufReadPost", {
			group = augroup,
			callback = function(args)
				if api.nvim_buf_get_name(args.buf):match("fold%-picker%.lua$") then
					vim.api.nvim_buf_call(args.buf, function()
						vim.cmd("setfiletype lua")
					end)
				end
			end,
		})
		api.nvim_create_autocmd("FileType", {
			group = augroup,
			pattern = "lua",
			callback = function(args)
				if api.nvim_buf_get_name(args.buf):match("fold%-picker%.lua$") then
					vim.treesitter.start(args.buf, "lua")
					vim.wo.foldmethod = "expr"
					vim.wo.foldexpr = "v:lua.vim.treesitter.foldexpr()"
					vim.wo.foldlevel = 99
					vim.wo.foldenable = false
				end
			end,
		})
		vim.v.oldfiles = { fold_file }
		interact(" so", {
			{ has_results, "fold-picker" },
			{ cur_has("fold-picker"), "<CR>" },
		})
		assert(api.nvim_buf_get_name(0) == fold_file, "Oldfiles picker did not open fold fixture")
		assert(vim.wo.foldmethod == "expr", "FileType fold setup did not run")
		vim.cmd("normal! za")
		assert(vim.fn.foldclosed(1) > 0, "za failed after opening fold fixture through picker")
		api.nvim_del_augroup_by_id(augroup)
	end

	-- 5. Registers (<leader>sr): charwise and linewise paste
	do
		vim.cmd.enew()
		api.nvim_set_current_line("AB")
		vim.fn.setreg("a", "PASTE", "v")
		interact(" sr", {
			{
				function()
					return has_results() and find_win_by_ft("picker_preview") == nil
				end,
				"PASTE",
			},
			{ cur_has("a │ PASTE"), "<CR>" },
		})
		assert(vim.wait(200, function()
			return api.nvim_get_current_line() == "PASTEAB"
		end), "Expected charwise register paste, got: " .. api.nvim_get_current_line())

		api.nvim_buf_set_lines(0, 0, -1, false, { "hello world" })
		api.nvim_win_set_cursor(0, { 1, 6 })
		vim.fn.setreg("l", "LINEWISE_VALUE\n", "V")
		interact(" sr", {
			{
				function()
					return has_results() and find_win_by_ft("picker_preview") == nil
				end,
				"LINEWISE_VALUE",
			},
			{ cur_has("l │ LINEWISE_VALUE"), "<CR>" },
		})
		assert(vim.wait(200, function()
			return vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), { "LINEWISE_VALUE", "hello world" })
		end), "Expected linewise register paste")
		vim.bo.modified = false
	end

	-- 6. Files (<leader>sf): plain, path:line, <C-r>a paste, history recall
	do
		interact(" sf", {
			{ has_results, "target" },
			{ function()
				return query_is("target")() and cur_has("target.txt")()
			end, "<CR>" },
		})
		assert_target()

		interact(" sf", {
			{ has_results, "target.txt:" },
			{
				function()
					return query_is("target.txt:")() and cur_has("target.txt")()
				end,
				"2",
			},
			{
				function()
					return query_is("target.txt:2")() and cur_has("target.txt")()
				end,
				"<CR>",
			},
		})
		assert_target(2)

		vim.cmd.edit(source_file)
		vim.fn.setreg("a", "target.txt:3")
		interact(" sf", {
			{ has_results, "<C-r>a" },
			{
				function()
					return query_is("target.txt:3")() and cur_has("target.txt")()
				end,
				"<CR>",
			},
		})
		assert_target(3)

		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "<C-k>" },
			{
				function()
					return query_is("target.txt:3")() and cur_has("target.txt")()
				end,
				"<CR>",
			},
		})
		assert_target(3)
	end

	-- 7. Marks (<leader>sm) including preview & quickfix, Buffers (<leader>sb), Help (<leader>sh)
	do
		local target_buf = api.nvim_get_current_buf()
		api.nvim_buf_set_mark(0, "a", 3, 0, {})
		interact(" sm", {
			{ has_results, "a" },
			{ cur_has("a │") , "<CR>" },
		})
		assert_target(3)

		vim.fn.setqflist({}, "r")
		interact(" sm", {
			{ has_results, "a" },
			{ cur_has("a │"), "<Tab>" },
			{
				function()
					return marked_count() == 1
				end,
				"<M-CR>",
			},
		})
		assert(vim.wait(500, function()
			return vim.bo.buftype == "quickfix" and #vim.fn.getqflist() == 1
		end), "Marks <Tab><M-CR> must populate quickfix")
		local mark_qf = vim.fn.getqflist()[1]
		assert(mark_qf.bufnr == target_buf and mark_qf.lnum == 3, "Mark quickfix must point to target buffer line 3")
		vim.cmd.cclose()

		vim.cmd.edit(source_file)
		-- Only normal ("") and acwrite listed buffers appear in <leader>sb; special buftypes are excluded.
		local keep_acwrite = api.nvim_create_buf(true, false)
		api.nvim_buf_set_name(keep_acwrite, "acwrite-keep.virtual")
		vim.bo[keep_acwrite].buftype = "acwrite"
		local skip_bufs = {}
		for _, bt in ipairs({ "nofile", "nowrite", "prompt", "help", "quickfix" }) do
			local b = api.nvim_create_buf(true, false)
			api.nvim_buf_set_name(b, "skip-" .. bt .. ".virtual")
			vim.bo[b].buftype = bt
			skip_bufs[#skip_bufs + 1] = b
		end
		interact(" sb", {
			{
				function()
					local joined = table.concat(results_lines(), "\n")
					return has_results()
						and joined:find("acwrite-keep.virtual", 1, true) ~= nil
						and joined:find("skip-", 1, true) == nil
				end,
				"target",
			},
			{ cur_has("target.txt"), "<CR>" },
		})
		assert_target()
		api.nvim_buf_delete(keep_acwrite, { force = true })
		for _, b in ipairs(skip_bufs) do
			api.nvim_buf_delete(b, { force = true })
		end

		interact(" sh", {
			{ has_results, "nvim_open_win" },
			{
				function()
					local win, preview = find_win_by_ft("picker_preview")
					if not cur_has("nvim_open_win")() or not win then
						return false
					end
					local lnum = api.nvim_win_get_cursor(win)[1]
					return api.nvim_buf_get_lines(preview, lnum - 1, lnum, false)[1]:find("*nvim_open_win()*", 1, true)
				end,
				"<CR>",
			},
		})
		assert(vim.wait(500, function()
			return vim.bo.buftype == "help"
		end), "Expected help buffer to open")
		vim.cmd.helpclose()
	end

	-- 8. Grep (<leader>sg): live rg, <M-e> regex/plain toggle, <Tab> & <M-a> + <M-CR> quickfix
	do
		interact(" sg", {
			{ ready, "other" },
			{ cur_has("other"), "<CR>" },
		})
		assert_target(3)

		-- <M-e> switches regex -> plain so "a+b" matches literally.
		interact(" sg", {
			{ ready, "a+b" },
			{
				function()
					return query_is("a+b")() and current_input_title():find("regex", 1, true) ~= nil
				end,
				"<M-e>",
			},
			{
				function()
					return current_input_title():find("plain", 1, true) ~= nil and cur_has("a+b literal")()
				end,
				"<CR>",
			},
		})
		assert(vim.fn.expand("%:p") == source_file and vim.fn.line(".") == 2, "Plain grep should match literal a+b")

		-- Live grep path filters are removed from the rg body and applied before streaming cap.
		interact(" sg", {
			{ ready, "{path}=source.txt -- needle" },
			{
				function()
					return query_is("{path}=source.txt -- needle")()
						and #results_lines() == 1
						and cur_has("source.txt")()
				end,
				"<Esc>",
			},
		})
		interact(" sg", {
			{ ready, "{path}=*.txt {path}!=source.txt -- needle" },
			{
				function()
					return query_is("{path}=*.txt {path}!=source.txt -- needle")()
						and #results_lines() == 2
						and cur_has("target.txt")()
				end,
				"<Esc>",
			},
		})

		-- <M-a> + <M-CR> sends all grep matches to quickfix.
		vim.fn.setqflist({}, "r")
		interact(" sg", {
			{ ready, "needle" },
			{
				function()
					return #results_lines() >= 3
				end,
				"<M-a>",
			},
			{
				function()
					return marked_count() == #results_lines()
				end,
				"<M-CR>",
			},
		})
		assert(vim.wait(500, function()
			return vim.bo.buftype == "quickfix" and #vim.fn.getqflist() >= 3
		end), "<M-a><M-CR> should send all matches to quickfix")
		vim.cmd.cclose()

		-- <Tab> marks a single item and <M-CR> sends only that item to quickfix.
		vim.fn.setqflist({}, "r")
		interact(" sg", {
			{ ready, "needle" },
			{
				function()
					return #results_lines() >= 2
				end,
				"<Tab>",
			},
			{
				function()
					return marked_count() == 1
				end,
				"<M-CR>",
			},
		})
		assert(vim.wait(500, function()
			return vim.bo.buftype == "quickfix" and #vim.fn.getqflist() == 1
		end), "<Tab><M-CR> should send only the marked item to quickfix")
		vim.cmd.cclose()
	end

	-- 10. Persistent history: boundary no-op, draft preservation, multi-process merge, corrupt read, write error
	do
		interact(open_hist_picker("first"), {
			{ ready, "needle" },
			{ query_is("needle"), "<Esc>" },
		})
		interact(open_hist_picker("second"), {
			{ ready, "other" },
			{ query_is("other"), "<C-k>Z" },
			{ query_is("otherZ"), "<Esc>" },
		})

		local search_calls = 0
		local calls_before_noop = 0
		interact(
			open_hist_picker("first", function()
				search_calls = search_calls + 1
			end),
			{
				{ ready, "oth" },
				{ query_is("oth"), "<C-a>" },
				{
					function()
						if col_is(0)() then
							calls_before_noop = search_calls
							return true
						end
					end,
					"<C-j><Right>",
				},
				{
					function()
						return query_is("oth")() and col_is(1)() and search_calls == calls_before_noop
					end,
					"<C-k>",
				},
				{ query_is("needle"), "<C-a>" },
				{
					function()
						if col_is(0)() then
							calls_before_noop = search_calls
							return true
						end
					end,
					"<C-k><Right>",
				},
				{
					function()
						return query_is("needle")() and col_is(1)() and search_calls == calls_before_noop
					end,
					"<C-j>",
				},
				{ query_is("oth"), "er" },
				{ query_is("other"), "<C-k>" },
				{ query_is("needle"), "<C-j>" },
				{ query_is("other"), "<CR>" },
			}
		)

		local saved_state = vim.env.XDG_STATE_HOME
		run_child({ PICKER_TEST_RELOAD_STATE = saved_state, PICKER_TEST_MODE = "append" })
		run_child({ PICKER_TEST_RELOAD_STATE = saved_state, PICKER_TEST_MODE = "verify_merge" })

		-- Corrupt JSONL warns and still loads legacy char-array entries.
		local corrupt_state = root .. "/corrupt_state"
		local corrupt_dir = corrupt_state .. "/nvim/picker-history"
		vim.fn.mkdir(corrupt_dir, "p")
		vim.fn.writefile({ "not json", '["n","e","e","d","l","e"]', "{}" }, corrupt_dir .. "/corrupt.jsonl")
		run_child({ PICKER_TEST_RELOAD_STATE = corrupt_state, PICKER_TEST_MODE = "corrupt_read" })

		-- Write failure warns and preserves in-process recall.
		local blocked_state = root .. "/blocked_state"
		vim.fn.mkdir(blocked_state .. "/nvim", "p")
		vim.fn.writefile({ "blocker" }, blocked_state .. "/nvim/picker-history")
		run_child({ PICKER_TEST_RELOAD_STATE = blocked_state, PICKER_TEST_MODE = "write_error" })
	end

	-- 10. Custom show() highlight chunks, UTF-8 match spans, preview toggle, and no-preview cleanup
	do
		-- No-preview picker must destroy its input and results windows/buffers on close.
		local captured_wins, captured_bufs = {}, {}
		interact(function()
			picker.open({
				source = {
					name = "No Preview",
					items = { "中文abc" },
					show = function(item)
						return {
							{ "TAG ", "PickerLabel" },
							{ item, "PickerFile" },
						}
					end,
				},
			})
		end, {
			{
				function()
					local iw, ib = find_win_by_ft("picker_input")
					local rw, rb = find_win_by_ft("picker_results")
					if not iw or not rw then
						return false
					end
					captured_wins = { iw, rw }
					captured_bufs = { ib, rb }
					return cur_has("TAG 中文abc")()
				end,
				"a",
			},
			{
				function()
					if not query_is("a")() or not cur_has("TAG 中文abc")() then
						return false
					end
					local _, rbuf = find_win_by_ft("picker_results")
					local ns = api.nvim_get_namespaces()["picker/results"]
					local marks = api.nvim_buf_get_extmarks(rbuf, ns, 0, -1, { details = true })
					local saw_label, saw_file, saw_utf8_match = false, false, false
					for _, m in ipairs(marks) do
						local d = m[4]
						if d.hl_group == "PickerLabel" and m[3] == 0 and d.end_col == 4 then
							saw_label = true
						elseif d.hl_group == "PickerFile" and m[3] == 4 then
							saw_file = true
						elseif d.hl_group == "PickerMatch" then
							-- "TAG " (4 bytes) + "中文" (6 bytes) = byte col 10 for 'a'
							saw_utf8_match = (m[3] == 10 and d.end_col == 11)
						end
					end
					return saw_label and saw_file and saw_utf8_match
				end,
				"<Esc>",
			},
		})
		for _, w in ipairs(captured_wins) do
			assert(not api.nvim_win_is_valid(w), "No-preview picker leaked window " .. tostring(w))
		end
		for _, b in ipairs(captured_bufs) do
			assert(not api.nvim_buf_is_valid(b), "No-preview picker leaked buffer " .. tostring(b))
		end

		-- <C-g><C-p> reopens the preview with its range. An item without a preview clears it.
		local ext_preview_buf = api.nvim_create_buf(false, true)
		api.nvim_buf_set_lines(ext_preview_buf, 0, -1, false, { "line1", "line2 target", "line3" })
		local preview_ns = api.nvim_get_namespaces()["picker/preview"]
		interact(function()
			vim.ui.select({ "one", "two" }, {
				prompt = "PreviewSelect",
				preview_item = function(item)
					if item == "one" then
						return { buf = ext_preview_buf, pos = { 2, 6 }, pos_end = { 3, 3 } }
					end
				end,
			}, function() end)
		end, {
			{
				function()
					local _, pbuf = find_win_by_ft("picker_preview")
					return pbuf ~= nil and api.nvim_buf_get_lines(pbuf, 1, 2, false)[1] == "line2 target"
				end,
				"<C-g><C-p>",
			},
			{
				function()
					return find_win_by_ft("picker_preview") == nil
				end,
				"<C-g><C-p>",
			},
			{
				function()
					local win, pbuf = find_win_by_ft("picker_preview")
					if not win then
						return false
					end
					local marks = api.nvim_buf_get_extmarks(pbuf, preview_ns, 0, -1, { details = true })
					local mark = assert(marks[1], "Expected select preview range")
					assert(vim.deep_equal(api.nvim_win_get_cursor(win), { 2, 6 }), "Select preview ignores byte column")
					assert(mark[2] == 1 and mark[3] == 6 and mark[4].end_row == 2 and mark[4].end_col == 3,
						"Select preview range ignores exclusive end position")
					return true
				end,
				"<Down>",
			},
			{
				function()
					local _, pbuf = find_win_by_ft("picker_preview")
					if not cur_has("two")() then
						return false
					end
					assert(api.nvim_buf_get_lines(pbuf, 0, -1, false)[1] == "", "Empty select preview kept previous content")
					return #api.nvim_buf_get_extmarks(pbuf, preview_ns, 0, -1, {}) == 0
				end,
				"<Esc>",
			},
		})
		assert(api.nvim_buf_is_valid(ext_preview_buf), "Picker must not delete caller-owned preview_item buffer")
		api.nvim_buf_delete(ext_preview_buf, { force = true })
	end

	-- 11. Large result windows, colorscheme reload, and preview position contract.
	do
		vim.cmd.colorscheme("nord")
		local current_hl = api.nvim_get_hl(0, { name = "PickerCurrent", link = false })
		assert(current_hl and current_hl.bg, "PickerCurrent must survive colorscheme setup")
		local current_bg = api.nvim_get_hl(0, { name = "PickerCurrentBg", link = false })
		assert(current_bg and current_bg.bg == current_hl.bg, "Current row line highlight must keep the selection background")
		assert(current_bg.fg == nil, "Current row line highlight must not override icon foregrounds")
		local items = {}
		for i = 1, 300 do
			items[i] = { text = ("item-%03d"):format(i), id = i }
		end
		local selected
		interact(function()
			picker.open({
				source = { name = "Windowed", items = items },
				on_confirm = function(item)
					selected = item
				end,
			})
		end, {
			{ has_results, "<Up>" },
			{
				function()
					local lines = results_lines()
					return #lines < 300
						and lines[1]:find("item%-001") == nil
						and current_result_line():find("item%-300") ~= nil
				end,
				"<CR>",
			},
		})
		assert(selected and selected.id == 300, "Windowed list must confirm the visible wrapped item")

		vim.cmd.colorscheme("nord")
		local restored = api.nvim_get_hl(0, { name = "PickerMatch", link = false })
		assert(restored ~= nil, "Picker highlights must be restored after colorscheme reload")
	end

	-- 12. Long paths refit on preview toggle and highlight the visible basename.
	do
		local rel = "very/long/pi/directory/prefix/src/should/not/hide/channel.go"
		local basename = "channel.go"
		vim.fn.mkdir(vim.fs.dirname(project .. "/" .. rel), "p")
		vim.fn.writefile({ "basename-visible" }, project .. "/" .. rel)
		local function fits_and_highlights()
			local line = current_result_line()
			local win, buf = find_win_by_ft("picker_results")
			if not (query_is(basename)() and line and win) then
				return false
			end
			local start = assert(line:find(basename, 1, true), "Long path lost its basename")
			assert(line:find("hi…/" .. basename, 1, true) ~= nil, "Shortened dir component must end with ellipsis: " .. line)
			assert(line:find("pi…/", 1, true) == nil, "2-char dir component must not gain ellipsis: " .. line)
			assert(line:find("sr…/", 1, true) == nil, "3-char dir component must not gain ellipsis: " .. line)
			assert(line:find("no…/", 1, true) == nil, "3-char dir component must not gain ellipsis: " .. line)
			assert(vim.fn.strdisplaywidth(line) <= api.nvim_win_get_width(win), "Path did not refit on layout change")
			local ns = api.nvim_get_namespaces()["picker/results"]
			local matched = {}
			for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
				if mark[4].hl_group == "PickerMatch" then
					assert(mark[3] >= start - 1, "Match highlight left the basename")
					matched[#matched + 1] = line:sub(mark[3] + 1, mark[4].end_col)
				end
			end
			assert(table.concat(matched) == basename, "Visible basename lost matching highlights")
			local pwin = assert(find_win_by_ft("picker_preview"), "Preview window missing")
			local ptitle = win_title("picker_preview")
			assert(vim.fn.strdisplaywidth(ptitle) <= api.nvim_win_get_width(pwin), "Preview title overflowed window: " .. ptitle)
			assert(ptitle:find("hide/" .. basename, 1, true) ~= nil, "Preview title did not preserve unshortened path suffix: " .. ptitle)
			return true
		end
		interact(" sf", {
			{ has_results, basename },
			{ fits_and_highlights, "<C-g><C-p>" },
			{ function() return find_win_by_ft("picker_preview") == nil and cur_has(rel)() end, "<C-g><C-p>" },
			{ function() return find_win_by_ft("picker_preview") ~= nil and fits_and_highlights() end, "<C-u>no_such_picker_match" },
			{
				function()
					return query_is("no_such_picker_match")()
						and #results_lines() == 0
						and vim.trim(win_title("picker_preview")) == "Preview"
				end,
				"<Esc>",
			},
		})
	end

	-- 13. File sources share path and syntax but preview the appropriate content.
	do
		local relative = "nested/picker-preview.lua"
		local absolute = project .. "/" .. relative
		vim.fn.mkdir(vim.fs.dirname(absolute), "p")
		vim.fn.writefile({ "local value = 42" }, absolute)
		vim.cmd.edit(absolute)
		api.nvim_buf_set_lines(0, 0, 1, false, { "local value = 43" })
		vim.v.oldfiles = { absolute }

		for _, entry in ipairs({
			{ " sf", "picker-preview.lua", "local value = 42" },
			{ " sb", "picker-preview.lua", "local value = 43" },
			{ " so", "picker-preview.lua", "local value = 42" },
			{ " sg", "value = 42", "local value = 42" },
		}) do
			local mapping, query, content = unpack(entry)
			interact(mapping, {
				{ ready, query },
				{
					function()
						local line = current_result_line()
						local _, preview = find_win_by_ft("picker_preview")
						if not query_is(query)() or not line or not preview then
							return false
						end
						local shown_relative = line:find(relative, 1, true) or line:find("ne…/picker-preview.lua", 1, true)
						assert(shown_relative and not line:find(project, 1, true), "Expected project-relative path, got " .. line)
						assert(vim.trim(win_title("picker_preview")) == relative, mapping .. " preview title mismatch: " .. win_title("picker_preview"))
						assert(api.nvim_buf_get_lines(preview, 0, 1, false)[1] == content, mapping .. " previewed the wrong content")
						local highlights = vim.inspect_pos(preview, 0, 0, { syntax = false, extmarks = false })
						return vim.iter(highlights.treesitter):any(function(capture)
							return capture.lang == "lua" and capture.capture == "keyword"
						end)
					end,
					"<Esc>",
				},
			})
		end

		-- A parser without a highlight query should fall back to Vim syntax.
		vim.cmd.syntax("enable")
		local get_query = vim.treesitter.query.get
		vim.treesitter.query.get = function(lang, query)
			if lang == "lua" and query == "highlights" then
				return nil
			end
			return get_query(lang, query)
		end
		interact(" sf", {
			{ has_results, "picker-preview.lua" },
			{
				function()
					local win, preview = find_win_by_ft("picker_preview")
					if not query_is("picker-preview.lua")() or not win then
						return false
					end
					assert(vim.bo[preview].syntax == "lua", "Expected Lua syntax fallback without a highlight query")
					return api.nvim_win_call(win, function()
						return vim.fn.synIDattr(vim.fn.synID(1, 1, 1), "name") == "luaStatement"
					end)
				end,
				"<Esc>",
			},
		})
		vim.treesitter.query.get = get_query
		vim.bo.modified = false
	end

	-- 14. Global marks keep the loaded buffer, including changes at deep positions.
	do
		vim.cmd.edit(outside_file)
		local bufnr = api.nvim_get_current_buf()
		local lines = vim.tbl_map(function() return "padding" end, vim.fn.range(799))
		lines[800] = "local target = 42"
		api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
		vim.bo.filetype = "lua"
		api.nvim_buf_set_mark(bufnr, "Z", 800, 6, {})

		interact(" sm", {
			{ has_results, "Z" },
			{
				function()
					local win, preview = find_win_by_ft("picker_preview")
					if not cur_has("Z │")() or not win then
						return false
					end
					assert(vim.deep_equal(api.nvim_win_get_cursor(win), { 800, 6 }), "Global mark preview missed the target")
					assert(api.nvim_buf_get_lines(preview, 799, 800, false)[1] == lines[800], "Mark preview lost unsaved content")
					return #vim.inspect_pos(preview, 799, 0, { syntax = false, extmarks = false }).treesitter > 0
				end,
				"<Tab>",
			},
			{ function() return marked_count() == 1 end, "<M-CR>" },
		})
		local entry = assert(vim.fn.getqflist()[1], "Missing global mark in quickfix")
		assert(entry.bufnr == bufnr and entry.lnum == 800 and entry.col == 7, "Global mark quickfix lost its buffer or location")
		vim.cmd.cclose()
	end

	-- 15. A NUL beyond the first screen still makes a disk preview binary.
	do
		local fixture = vim.tbl_map(function() return "padding" end, vim.fn.range(30))
		fixture[31] = "binary\nline"
		vim.fn.writefile(fixture, project .. "/binary-preview.bin", "b")
		interact(" sf", {
			{ has_results, "binary-preview.bin" },
			{
				function()
					local _, preview = find_win_by_ft("picker_preview")
					return cur_has("binary-preview.bin")() and preview
						and api.nvim_buf_get_lines(preview, 0, 1, false)[1] == "[Binary file] binary-preview.bin"
				end,
				"<Esc>",
			},
		})
	end

	-- 16. Unified fzf-like static query syntax, native scoring, highlighting, and safe file :line jumps.
	do
		local long_tail = string.rep("x", 1100) .. "tailneedle"
		local items = {
			"alpha item",
			"item alpha",
			"beta item",
			"Beta-X",
			"gamma",
			"foobar",
			"barfoo",
			"foo-bar",
			"bar_foo_baz",
			"foobar foo_bar",
			"src/main.go",
			"src/main_test.go",
			"test/main.go",
			"README.md",
			"foo|bar",
			"foo\\ bar",
			"中文_Foo_Bar",
			long_tail,
		}
		local function match_spans_for(row_idx)
			local _, buf = find_win_by_ft("picker_results")
			local ns = api.nvim_get_namespaces()["picker/results"]
			local line = api.nvim_buf_get_lines(buf, row_idx, row_idx + 1, false)[1] or ""
			local spans = {}
			for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, { row_idx, 0 }, { row_idx, -1 }, { details = true })) do
				if mark[4].hl_group == "PickerMatch" then
					spans[#spans + 1] = { mark[3], mark[4].end_col, line:sub(mark[3] + 1, mark[4].end_col) }
				end
			end
			table.sort(spans, function(a, b) return a[1] < b[1] end)
			for i = 2, #spans do
				assert(spans[i - 1][2] < spans[i][1], "Overlapping or adjacent PickerMatch extmarks: " .. vim.inspect(spans))
			end
			return spans, line
		end

		local function has_exact_lines(expected)
			local got = results_lines()
			if #got ~= #expected then
				return false, ("expected %d lines (%s), got %d (%s)"):format(
					#expected, table.concat(expected, ", "), #got, table.concat(got, ", ")
				)
			end
			for i = 1, #expected do
				if got[i] ~= expected[i] then
					return false, ("line %d: expected %q, got %q"):format(i, expected[i], got[i])
				end
			end
			return true
		end

		local function check_query(q, fn)
			return {
				function()
					if not query_is(q)() then
						return false
					end
					fn()
					return true
				end,
				"<C-u>",
			}
		end

		-- Plain fuzzy ordering must match native vim.fn.matchfuzzy() exactly.
		local native_item_order = vim.fn.matchfuzzy(items, "item")
		local steps = {
			{ ready, "item" },
			check_query("item", function()
				local ok, msg = has_exact_lines(native_item_order)
				assert(ok, "plain fuzzy order mismatch: " .. tostring(msg))
			end),
		}
		local function add_case(q, fn)
			steps[#steps + 1] = { query_is(""), q }
			steps[#steps + 1] = check_query(q, fn)
		end

		-- Whitespace-only & standalone/compound empty operators keep all items.
		for _, op_q in ipairs({ "   ", "!", "^", "$", "'", "|", "||", "!^", "!'", "''", "!''", "^$", "!$", "!^$" }) do
			add_case(op_q, function()
				assert(#results_lines() == #items, ("query %q unexpectedly dropped items"):format(op_q))
			end)
		end

		-- Exact, prefix, suffix, full match (ASCII smart-case: uppercase => case-sensitive).
		add_case("'Beta", function()
			local ok, msg = has_exact_lines({ "Beta-X" })
			assert(ok, "'Beta failed: " .. tostring(msg))
		end)
		add_case("^Beta", function()
			local ok, msg = has_exact_lines({ "Beta-X" })
			assert(ok, "^Beta failed: " .. tostring(msg))
		end)
		add_case("item$", function()
			local lines = results_lines()
			assert(#lines == 2, "item$ count mismatch: " .. vim.inspect(lines))
			assert(vim.tbl_contains(lines, "alpha item") and vim.tbl_contains(lines, "beta item"))
		end)
		add_case("^alpha item$", function()
			local ok, msg = has_exact_lines({ "alpha item" })
			assert(ok, "^alpha item$ failed: " .. tostring(msg))
		end)
		add_case("'alpha\\ item", function()
			local ok, msg = has_exact_lines({ "alpha item" })
			assert(ok, "'alpha\\ item failed: " .. tostring(msg))
		end)
		add_case("'foo\\\\ bar", function()
			local ok, msg = has_exact_lines({ "foo\\ bar" })
			assert(ok, "'foo\\\\ bar failed: " .. tostring(msg))
		end)

		-- Word boundary exact ('foo') including underscore boundary and multiple occurrences.
		add_case("'foo'", function()
			local lines = results_lines()
			assert(not vim.tbl_contains(lines, "foobar"), "'foo' must not match foobar")
			assert(not vim.tbl_contains(lines, "barfoo"), "'foo' must not match barfoo")
			assert(vim.tbl_contains(lines, "foo-bar"), "'foo' must match foo-bar")
			assert(vim.tbl_contains(lines, "bar_foo_baz"), "'foo' must match bar_foo_baz")
			assert(vim.tbl_contains(lines, "foobar foo_bar"), "'foo' must match foobar foo_bar")
			assert(vim.tbl_contains(lines, "中文_Foo_Bar"), "'foo' must match UTF-8 中文_Foo_Bar")
			-- Verify highlight hits ONLY the second "foo" in "foobar foo_bar" and exact bytes for "Foo" in "中文_Foo_Bar".
			local checked_multi, checked_utf8 = false, false
			for i, l in ipairs(lines) do
				if l == "foobar foo_bar" then
					local spans = match_spans_for(i - 1)
					assert(#spans == 1 and spans[1][1] == 7 and spans[1][2] == 10 and spans[1][3] == "foo",
						"Unexpected word-boundary spans on 'foobar foo_bar': " .. vim.inspect(spans))
					checked_multi = true
				elseif l == "中文_Foo_Bar" then
					local spans = match_spans_for(i - 1)
					local start_b = assert(l:find("Foo", 1, true)) - 1
					assert(#spans == 1 and spans[1][1] == start_b and spans[1][2] == start_b + 3 and spans[1][3] == "Foo",
						"Unexpected UTF-8 smart-case spans: " .. vim.inspect(spans))
					checked_utf8 = true
				end
			end
			assert(checked_multi and checked_utf8, "Missing expected rows for highlight checks")
		end)

		-- Inverse exact, smart-case inverse, prefix, suffix, full, word-boundary, !'foo.
		add_case("!Beta", function()
			local lines = results_lines()
			assert(not vim.tbl_contains(lines, "Beta-X"), "!Beta must exclude Beta-X")
			assert(vim.tbl_contains(lines, "beta item"), "!Beta must keep beta item (smart-case)")
		end)
		add_case("!beta", function()
			local lines = results_lines()
			assert(not vim.tbl_contains(lines, "beta item") and not vim.tbl_contains(lines, "Beta-X"),
				"!beta must exclude both beta item and Beta-X")
			assert(lines[1] == "alpha item", "all-NOT query must preserve original order")
		end)
		add_case("!^Beta", function()
			local lines = results_lines()
			assert(not vim.tbl_contains(lines, "Beta-X"), "!^Beta must exclude Beta-X")
			assert(vim.tbl_contains(lines, "beta item"), "!^Beta must keep beta item (smart-case)")
		end)
		add_case("!'foo'", function()
			local lines = results_lines()
			assert(vim.tbl_contains(lines, "foobar"), "!'foo' must keep foobar")
			assert(not vim.tbl_contains(lines, "foo-bar"), "!'foo' must exclude foo-bar")
			assert(not vim.tbl_contains(lines, "bar_foo_baz"), "!'foo' must exclude bar_foo_baz")
		end)
		add_case("!'foobar", function()
			local lines = results_lines()
			assert(not vim.tbl_contains(lines, "foobar") and not vim.tbl_contains(lines, "foobar foo_bar"))
		end)

		-- AND & OR (including || as OR and foo|bar as single token).
		add_case("^src go$ | README", function()
			local lines = results_lines()
			assert(#lines == 3, "OR count mismatch: " .. vim.inspect(lines))
			assert(vim.tbl_contains(lines, "src/main.go"))
			assert(vim.tbl_contains(lines, "src/main_test.go"))
			assert(vim.tbl_contains(lines, "README.md"))
		end)
		add_case("alpha || gamma", function()
			local lines = results_lines()
			assert(#lines == 3 and vim.tbl_contains(lines, "alpha item") and vim.tbl_contains(lines, "item alpha") and vim.tbl_contains(lines, "gamma"),
				"alpha || gamma failed: " .. vim.inspect(lines))
		end)
		add_case("foo|bar", function()
			local lines = results_lines()
			assert(lines[1] == "foo|bar", "foo|bar must remain a single token, got: " .. vim.inspect(lines))
		end)

		-- OR dead branch must NOT highlight.
		add_case("foo nope | bar", function()
			local lines = results_lines()
			local checked = false
			for i, l in ipairs(lines) do
				if l == "foo-bar" then
					local spans = match_spans_for(i - 1)
					assert(#spans == 1 and spans[1][3] == "bar",
						"Dead OR branch leaked highlight on foo-bar: " .. vim.inspect(spans))
					checked = true
				end
			end
			assert(checked, "foo-bar missing from OR query")
		end)

		-- >1024-char candidate matched by exact/suffix must NOT be dropped (display line is fit_text truncated).
		add_case("tailneedle$", function()
			local lines = results_lines()
			assert(#lines == 1 and lines[1]:match("^x+"), ">1024-char suffix match was dropped: " .. vim.inspect(lines))
		end)

		-- Mixed fuzzy + >1024-char exact term must NOT drop candidates that match fuzzy_query + Lua predicate.
		add_case("xxx tailneedle$", function()
			local lines = results_lines()
			assert(#lines == 1 and lines[1]:match("^x+"), "mixed fuzzy + >1024-char suffix match was dropped: " .. vim.inspect(lines))
		end)

		-- OR combining a scored branch with an all-NOT branch ranks scored hits first.
		add_case("!beta | gamma", function()
			local lines = results_lines()
			assert(lines[1] == "gamma", "scored OR branch must rank before unscored all-NOT branch, got: " .. tostring(lines[1]))
			assert(vim.tbl_contains(lines, "alpha item"), "all-NOT branch must still keep non-beta items")
		end)

		-- Replace last <C-u> with <Esc> to close session.
		steps[#steps][2] = "<Esc>"
		interact(function()
			picker.open({
				source = { name = "Syntax", items = items },
			})
		end, steps)

		-- preserve_order = true ignores OR score sorting.
		interact(function()
			picker.open({
				source = {
					name = "PreserveOrder",
					preserve_order = true,
					items = { "zzz beta", "alpha", "gamma alpha" },
				},
			})
		end, {
			{ ready, "alpha | beta" },
			{
				function()
					if not query_is("alpha | beta")() then
						return false
					end
					local ok, msg = has_exact_lines({ "zzz beta", "alpha", "gamma alpha" })
					assert(ok, "preserve_order violated on OR query: " .. tostring(msg))
					return true
				end,
				"<Esc>",
			},
		})

		-- Truncated long path + prefix/AND keeps visible basename highlighted.
		local long_rel = "very/long/directory/prefix/that/should/not/hide/channel.go"
		interact(" sf", {
			{ has_results, "^very channel.go" },
			{
				function()
					local line = current_result_line()
					local win, buf = find_win_by_ft("picker_results")
					if not (query_is("^very channel.go")() and line and win) then
						return false
					end
					local start = assert(line:find("channel.go", 1, true), "Truncated path lost basename")
					local ns = api.nvim_get_namespaces()["picker/results"]
					local matched = {}
					for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
						if mark[4].hl_group == "PickerMatch" then
							assert(mark[3] >= start - 1, "Highlight left visible basename")
							matched[#matched + 1] = line:sub(mark[3] + 1, mark[4].end_col)
						end
					end
					assert(table.concat(matched) == "channel.go",
						"Truncated ^very channel.go lost visible highlight, got: " .. table.concat(matched))
					assert(vim.fn.strdisplaywidth(line) <= api.nvim_win_get_width(win) or line:find(long_rel, 1, true))
					return true
				end,
				"<Esc>",
			},
		})

		-- Files :line safety: target.txt$:2 jumps to line 2; OR / ! with :2 does NOT jump to line 2.
		vim.cmd.edit(source_file)
		api.nvim_win_set_cursor(0, { 1, 0 })
		interact(" sf", {
			{ has_results, "target.txt$:2" },
			{ function() return query_is("target.txt$:2")() and cur_has("target.txt")() end, "<CR>" },
		})
		assert(vim.wait(200, function()
			return api.nvim_buf_get_name(0) == target_file and api.nvim_win_get_cursor(0)[1] == 2
		end), "target.txt$:2 must jump to line 2")

		-- source.txt | target.txt:2 must NOT split :2 off and jump source.txt to line 2.
		vim.cmd.edit(outside_file)
		interact(" sf", {
			{ has_results, "source.txt | target.txt:2" },
			{
				function()
					return query_is("source.txt | target.txt:2")() and cur_has("source.txt")()
				end,
				"<CR>",
			},
		})
		assert(vim.wait(200, function()
			return api.nvim_buf_get_name(0) == source_file and api.nvim_win_get_cursor(0)[1] == 1
		end), "source.txt | target.txt:2 must not jump source.txt to line 2")

		-- !target.txt:2 source.txt must NOT split :2 off and jump source.txt to line 2.
		vim.cmd.edit(outside_file)
		interact(" sf", {
			{ has_results, "source.txt !target.txt:2" },
			{
				function()
					return query_is("source.txt !target.txt:2")() and cur_has("source.txt")()
				end,
				"<CR>",
			},
		})
		assert(vim.wait(200, function()
			return api.nvim_buf_get_name(0) == source_file and api.nvim_win_get_cursor(0)[1] == 1
		end), "source.txt !target.txt:2 must not jump source.txt to line 2")

		-- Path filter DSL: filters paths before the existing static matcher.
		vim.cmd.edit(outside_file)
		interact(" sf", {
			{ has_results, "{path}=*.txt -- source" },
			{
				function()
					return query_is("{path}=*.txt -- source")() and #results_lines() == 1 and cur_has("source.txt")()
				end,
				"<Esc>",
			},
		})
		vim.cmd.edit(outside_file)
		interact(" sf", {
			{ has_results, "{path}=*.txt {path}!=source.txt -- target" },
			{
				function()
					return query_is("{path}=*.txt {path}!=source.txt -- target")()
						and #results_lines() == 1
						and cur_has("target.txt")()
				end,
				"<Esc>",
			},
		})

		-- Path-filter operator completion: every input state, cursor, isolation, and key compatibility.
		do
			local function input_buf()
				local _, buf = find_win_by_ft("picker_input")
				return buf
			end
			local function has_complete_map()
				local buf = input_buf()
				if not buf then
					return false
				end
				for _, mode in ipairs({ "i", "n" }) do
					for _, map in ipairs(api.nvim_buf_get_keymap(buf, mode)) do
						if map.lhs == "<C-G><C-F>" then
							return true
						end
					end
				end
				return false
			end
			local function completed(expected)
				return function()
					return query_is(expected)() and current_input_col() == #expected
				end
			end

			interact(function()
				picker.open({
					source = {
						name = "Path Completion",
						path_filter = true,
						items = {
							{ path = "src/main.lua", text = "src/main.lua" },
							{ path = "src/util.lua", text = "src/util.lua" },
						},
					},
				})
			end, {
				{
					function()
						local buf = input_buf()
						return ready()
							and has_complete_map()
							and buf ~= nil
							and vim.b[buf].completion == false
					end,
					"<C-g><C-f>",
				},
				{ completed("{path}="), "<C-g><C-f>" },
				{ completed("{path}!="), "<C-g><C-f>" },
				{ completed("{path}="), "<C-u>{<C-g><C-f>" },
				{ completed("{path}="), "<C-u>{p<C-g><C-f>" },
				{ completed("{path}="), "<C-u>{path<C-g><C-f>" },
				{ completed("{path}="), "<C-u>{path}<C-g><C-f>" },
				{ completed("{path}="), "<C-u>{path}!<C-g><C-f>" },
				{ completed("{path}!="), "<C-u>{path}=src/** <C-g><C-f>" },
				{ completed("{path}=src/** {path}="), "<C-u>{path}!=vendor/** <C-g><C-f>" },
				{ completed("{path}!=vendor/** {path}="), "<C-u>{path}=src/** -- TODO" },
				{
					function()
						return query_is("{path}=src/** -- TODO")()
					end,
					"<C-g><C-f>",
				},
				{
					function()
						return query_is("{path}=src/** -- TODO")()
					end,
					"<C-u>plain",
				},
				{
					function()
						return query_is("plain")()
					end,
					"<C-g><C-f>",
				},
				{
					function()
						return query_is("plain")()
					end,
					"<C-u>{path}=src",
				},
				{
					function()
						return query_is("{path}=src")()
					end,
					"<C-g><C-f>",
				},
				{
					function()
						return query_is("{path}=src")()
					end,
					"<C-u>{path}= -- body",
				},
				{
					function()
						return query_is("{path}= -- body")() and current_input_col() == #"{path}= -- body"
					end,
					"<C-a><C-g><C-f>",
				},
				{
					function()
						return query_is("{path}= -- body")() and current_input_col() == 0
					end,
					"<C-e><C-u>xx{path}",
				},
				{
					function()
						return query_is("xx{path}")()
					end,
					"<Left><Left><C-g><C-f>",
				},
				{
					function()
						return query_is("xx{path}")()
					end,
					"<End><C-g><C-f>",
				},
				{
					function()
						return query_is("xx{path}=")() and current_input_col() == #"xx{path}="
					end,
					"<C-e><C-u>{path}=",
				},
				{
					function()
						return query_is("{path}=")() and vim.fn.pumvisible() == 0
					end,
					"<C-n>",
				},
				{
					function()
						return query_is("{path}=")()
					end,
					"<Esc>",
				},
			})

			-- Sources without path_filter must not install the completion mapping.
			for _, open_spec in ipairs({
				" sh",
				" sr",
				function()
					picker.select({ "alpha", "beta" }, { prompt = "Pick" }, function() end)
				end,
			}) do
				interact(open_spec, {
					{
						function()
							return ready() and not has_complete_map()
						end,
						"<Esc>",
					},
				})
			end

			-- Built-in path-filter sources install the mapping.
			for _, keys in ipairs({ " sf", " sg", " sb" }) do
				interact(keys, {
					{
						function()
							return ready() and has_complete_map()
						end,
						"<C-g><C-f>",
					},
					{
						function()
							return query_is("{path}=")()
						end,
						"<Esc>",
					},
				})
			end
		end

		-- Static matching is independent of editor case/word options.
		local old_ignorecase, old_smartcase, old_iskeyword = vim.o.ignorecase, vim.o.smartcase, vim.bo.iskeyword
		vim.o.ignorecase, vim.o.smartcase = false, false
		vim.bo.iskeyword = "@,48-57,_,192-255"
		interact(function()
			picker.open({ source = { name = "Option Contract", items = { "foo", "FOO", "foo-bar", "bar_foo_baz", "foobar" } } })
		end, {
			{ ready, "'foo" },
			{ function()
				local lines = results_lines()
				assert(#lines == 5 and vim.tbl_contains(lines, "foo") and vim.tbl_contains(lines, "FOO"),
					"Static exact case must not follow ignorecase=false: " .. vim.inspect(lines))
				return true
			end, "<C-u>'foo'" },
			{ function()
				local lines = results_lines()
				assert(vim.tbl_contains(lines, "foo-bar") and vim.tbl_contains(lines, "bar_foo_baz") and not vim.tbl_contains(lines, "foobar"),
					"Static word boundary must not follow iskeyword: " .. vim.inspect(lines))
				return true
			end, "<Esc>" },
		})
		vim.o.ignorecase, vim.o.smartcase = old_ignorecase, old_smartcase
		vim.bo.iskeyword = old_iskeyword
	end

	-- 17. Session replacement/re-entrancy, out-of-order async preview guards, and deferred grep spawn failure.
	do
		-- 17a. Replacing an insert-mode session fires old on_cancel synchronously and keeps the new session active.
		local a_cancelled = 0
		interact(function()
			picker.open({
				source = { name = "Session A", items = { "item_a" } },
				on_cancel = function()
					a_cancelled = a_cancelled + 1
				end,
			})
		end, {
			{
				function()
					return ready() and cur_has("item_a")()
				end,
				function()
					picker.open({ source = { name = "Session B", items = { "item_b" } } })
					assert(a_cancelled == 1, "Replacing session A must fire on_cancel synchronously once, got " .. a_cancelled)
					assert(picker.is_active(), "Session B must remain active")
				end,
			},
			{
				function()
					return cur_has("item_b")() and current_input_title():find("Session B", 1, true) ~= nil
				end,
				"<Esc>",
			},
		})
		assert(a_cancelled == 1, "Replaced session A must not fire on_cancel a second time")

		-- on_cancel synchronously opening session C must win over the outer open(B) call.
		interact(function()
			picker.open({
				source = { name = "Outer A", items = { "outer_a" } },
				on_cancel = function()
					picker.open({ source = { name = "Winner C", items = { "winner_c" } } })
				end,
			})
		end, {
			{
				function()
					return ready() and cur_has("outer_a")()
				end,
				function()
					picker.open({ source = { name = "Loser B", items = { "loser_b" } } })
				end,
			},
			{
				function()
					return cur_has("winner_c")() and current_input_title():find("Winner C", 1, true) ~= nil
				end,
				"<Esc>",
			},
		})

		-- 17b. Out-of-order async preview callbacks (including ctx.highlight_position) cannot corrupt current preview.
		local saved_ctx = {}
		local preview_aborts = {}
		interact(function()
			picker.open({
				source = {
					name = "Async Preview Guard",
					items = { "first", "second" },
					preview = function(_buf, item, ctx)
						saved_ctx[item] = ctx
						return function()
							preview_aborts[item] = (preview_aborts[item] or 0) + 1
						end
					end,
				},
			})
		end, {
			{
				function()
					return ready() and saved_ctx.first ~= nil
				end,
				"<Down>",
			},
			{
				function()
					return cur_has("second")() and saved_ctx.second ~= nil
				end,
				function()
					assert(preview_aborts.first == 1, "Moving selection must abort first preview once")
					local pwin, pbuf = find_win_by_ft("picker_preview")
					assert(pwin and pbuf, "Preview window/buffer missing")
					saved_ctx.second.set_title("second-title")
					vim.bo[pbuf].modifiable = true
					api.nvim_buf_set_lines(pbuf, 0, -1, false, { "line 1", "line 2", "line 3" })
					vim.bo[pbuf].modifiable = false
					saved_ctx.second.highlight_position(2, 0)

					-- Now deliver stale callbacks from first's ctx; all must be ignored.
					saved_ctx.first.preview_message("stale message")
					saved_ctx.first.set_title("stale-title")
					saved_ctx.first.highlight_position(1, 0)
					saved_ctx.first.highlight_line(1)

					assert(
						api.nvim_buf_get_lines(pbuf, 0, -1, false)[2] == "line 2",
						"Stale preview_message overwrote current preview"
					)
					assert(vim.trim(win_title("picker_preview")) == "second-title", "Stale set_title overwrote preview title")
					assert(api.nvim_win_get_cursor(pwin)[1] == 2, "Stale highlight_position moved preview cursor")
					api.nvim_input("<Esc>")
				end,
			},
		})
		assert(preview_aborts.second == 1, "Closing picker must abort active preview once")

		-- 17c. Deferred rg spawn error in Live Grep must settle loading state instead of hanging.
		local orig_system, orig_notify = vim.system, vim.notify
		local warnings = {}
		vim.system = function(cmd, ...)
			if type(cmd) == "table" and cmd[1] == "rg" then
				error("simulated spawn failure")
			end
			return orig_system(cmd, ...)
		end
		vim.notify = function(msg, level)
			if level == vim.log.levels.WARN then
				warnings[#warnings + 1] = msg
			end
		end
		local grep_ok, grep_err = pcall(function()
			interact(" sg", {
				{ ready, "needle" },
				{
					function()
						local win = find_win_by_ft("picker_input")
						if not (query_is("needle")() and win) then
							return false
						end
						local footer = api.nvim_win_get_config(win).footer
						if type(footer) == "table" then
							local parts = {}
							for _, chunk in ipairs(footer) do
								parts[#parts + 1] = type(chunk) == "table" and chunk[1] or tostring(chunk)
							end
							footer = table.concat(parts)
						end
						return type(footer) == "string" and footer:find("0/0", 1, true) ~= nil and #warnings > 0
					end,
					"<Esc>",
				},
			})
		end)
		vim.system, vim.notify = orig_system, orig_notify
		assert(grep_ok, grep_err)
	end

	-- 18. End-to-end streaming search: incremental append, mid-stream actions, preview stability, and rg byte-chunk parsing.
	do
		-- 18a. Fake streaming source: incremental show/preview stability, mid-stream mark & confirm, abort on confirm.
		local streams = {}
		local aborts = {}
		local show_calls = {}
		local preview_calls = {}
		local confirmed_item = nil
		interact(function()
			picker.open({
				source = {
					name = "Stream Test",
					allow_marked = true,
					show = function(item)
						show_calls[item] = (show_calls[item] or 0) + 1
						return { { item } }
					end,
					preview = function(buf, item)
						preview_calls[item] = (preview_calls[item] or 0) + 1
						api.nvim_buf_set_lines(buf, 0, -1, false, { "P:" .. item })
					end,
					search = function(filter, _done, stream)
						local q = filter.query
						streams[q] = stream
						return function()
							aborts[q] = (aborts[q] or 0) + 1
						end
					end,
				},
				on_confirm = function(item)
					confirmed_item = item
				end,
			})
		end, {
			{
				function()
					return ready() and streams[""] ~= nil
				end,
				function()
					streams[""].push({ "first", "second" })
				end,
			},
			{
				function()
					return #results_lines() == 2
						and cur_has("first")()
						and input_footer():find("1/2 ...", 1, true) ~= nil
				end,
				function()
					assert(preview_calls.first == 1, "First batch should trigger preview once")
					assert(show_calls.first == 1 and show_calls.second == 1, "First batch should format once")
					-- Append second batch while still streaming: must NOT re-format earlier rows or re-preview first.
					streams[""].push({ "third", "fourth" })
				end,
			},
			{
				function()
					return #results_lines() == 4 and input_footer():find("1/4 ...", 1, true) ~= nil
				end,
				function()
					assert(preview_calls.first == 1, "Appending must not re-trigger preview for unchanged selection")
					assert(show_calls.first == 1 and show_calls.second == 1, "Incremental append must not re-format earlier rows")
					assert(show_calls.third == 1 and show_calls.fourth == 1, "New rows must be formatted once")
					-- Snapshot <M-a> marks current 4 items; a later push remains unmarked.
					api.nvim_input("<M-a>")
				end,
			},
			{
				function()
					return marked_count() == 4
				end,
				function()
					streams[""].push({ "fifth" })
				end,
			},
			{
				function()
					return #results_lines() == 5 and marked_count() == 4
				end,
				"<Down>",
			},
			{
				function()
					return cur_has("second")()
				end,
				"<CR>",
			},
		})
		assert(confirmed_item == "second", "Mid-stream confirm must return selected item, got " .. tostring(confirmed_item))
		assert(aborts[""] == 1, "Mid-stream confirm must abort active stream once, got " .. tostring(aborts[""]))

		-- Mid-stream <Tab> mark + later push keeps mark identity, and <M-CR> exports marked snapshot and aborts stream.
		local mark_stream
		local mark_aborts = 0
		local exported_items = nil
		interact(function()
			picker.open({
				source = {
					name = "Stream Mark Export",
					allow_marked = true,
					search = function(_filter, _done, stream)
						mark_stream = stream
						return function()
							mark_aborts = mark_aborts + 1
						end
					end,
				},
				on_choose_marked = function(marked)
					exported_items = marked
				end,
			})
		end, {
			{
				function()
					return ready() and mark_stream ~= nil
				end,
				function()
					mark_stream.push({ "m1", "m2" })
				end,
			},
			{
				function()
					return #results_lines() == 2 and cur_has("m1")()
				end,
				"<Tab>",
			},
			{
				function()
					return marked_count() == 1 and cur_has("m2")()
				end,
				function()
					mark_stream.push({ "m3", "m4" })
				end,
			},
			{
				function()
					return #results_lines() == 4 and marked_count() == 1
				end,
				"<M-CR>",
			},
		})
		assert(vim.deep_equal(exported_items, { "m1" }), "Mid-stream <Tab><M-CR> exported wrong items: " .. vim.inspect(exported_items))
		assert(mark_aborts == 1, "Mid-stream <M-CR> must abort active stream once, got " .. tostring(mark_aborts))

		-- 18b. Stream capped & partial failure footer states + stale push ignored after query change.
		local streams2 = {}
		local stream_warns = {}
		local orig_notify = vim.notify
		vim.notify = function(msg, level)
			if level == vim.log.levels.WARN then
				stream_warns[#stream_warns + 1] = msg
			end
		end
		local s2_ok, s2_err = pcall(function()
			interact(function()
				picker.open({
					source = {
						name = "Stream Status",
						search = function(filter, _done, stream)
							streams2[filter.query] = stream
						end,
					},
				})
			end, {
				{
					function()
						return ready() and streams2[""] ~= nil
					end,
					function()
						streams2[""].push({ "cap1", "cap2" })
						streams2[""].finish({ truncated = true })
					end,
				},
				{
					function()
						return #results_lines() == 2 and input_footer():find("capped", 1, true) ~= nil
					end,
					"next",
				},
				{
					function()
						return query_is("next")() and streams2.next ~= nil
					end,
					function()
						-- Stale push on old stream must be ignored.
						streams2[""].push({ "stale_item" })
						streams2.next.push({ "ok_prefix" })
						streams2.next.fail("boom")
					end,
				},
				{
					function()
						return #results_lines() == 1
							and cur_has("ok_prefix")()
							and input_footer():find("partial", 1, true) ~= nil
							and #stream_warns == 1
					end,
					"<Esc>",
				},
			})
		end)
		vim.notify = orig_notify
		assert(s2_ok, s2_err)

		-- 18c. Live Grep byte-chunk parsing (split UTF-8/NUL/CRLF + tail without LF), cap kill, and partial error.
		local orig_system = vim.system
		local rg_warns = {}
		vim.notify = function(msg, level)
			if level == vim.log.levels.WARN then
				rg_warns[#rg_warns + 1] = msg
			end
		end
		local active_rg
		vim.system = function(cmd, sys_opts, on_exit)
			if type(cmd) == "table" and cmd[1] == "rg" then
				assert(vim.tbl_contains(cmd, "--line-buffered"), "Live grep must pass --line-buffered")
				assert(vim.tbl_contains(cmd, "--with-filename"), "Live grep must pass --with-filename")
				assert(vim.tbl_contains(cmd, "--max-columns=4096"), "Live grep must pass --max-columns=4096")
				assert(
					vim.tbl_contains(cmd, "--no-max-columns-preview"),
					"Live grep must pass --no-max-columns-preview"
				)
				assert(sys_opts.text == false and type(sys_opts.stdout) == "function", "Live grep must use raw byte stdout stream")
				local kills = 0
				local handle = {
					cmd = cmd,
					stdout = sys_opts.stdout,
					stderr = sys_opts.stderr,
					on_exit = on_exit,
					kills = function()
						return kills
					end,
					is_closing = function()
						return false
					end,
					kill = function(_, sig)
						assert(sig == 9, "Expected SIGKILL on cap/abort")
						kills = kills + 1
					end,
				}
				active_rg = handle
				return handle
			end
			return orig_system(cmd, sys_opts, on_exit)
		end

		local rg_ok, rg_err = pcall(function()
			interact(" sg", {
				{ ready, "chunk" },
				{
					function()
						return query_is("chunk")() and active_rg ~= nil
					end,
					function()
						-- Feed a UTF-8 + CRLF record split byte-by-byte, plus a final record without trailing LF.
						local payload = "a.lua\0" .. "1\0" .. "2\0中文内容\r\n" .. "b.lua\0" .. "3\0" .. "4\0tail"
						for i = 1, #payload do
							active_rg.stdout(nil, payload:sub(i, i))
						end
						active_rg.stdout(nil, nil)
						active_rg.on_exit({ code = 0, signal = 0 })
					end,
				},
				{
					function()
						local lines = results_lines()
						return #lines == 2
							and lines[1]:find("中文内容", 1, true) ~= nil
							and lines[2]:find("tail", 1, true) ~= nil
							and input_footer():find("1/2", 1, true) ~= nil
							and input_footer():find("...", 1, true) == nil
					end,
					function()
						active_rg = nil
						api.nvim_input("<C-u>cap")
					end,
				},
				{
					function()
						return query_is("cap")() and active_rg ~= nil
					end,
					function()
						-- Large stream (>10000 matches) is no longer capped; relies on timeout instead.
						local buf = {}
						for i = 1, 10005 do
							buf[#buf + 1] = ("f.lua\0%d\0" .. "1\0line%d\n"):format(i, i)
						end
						active_rg.stdout(nil, table.concat(buf))
						assert(active_rg.kills() == 0, "Uncapped grep must not kill rg early, got " .. active_rg.kills())
						active_rg.stdout(nil, nil)
						active_rg.on_exit({ code = 0, signal = 0 })
					end,
				},
				{
					function()
						return input_footer():find("1/10005", 1, true) ~= nil
							and input_footer():find("capped", 1, true) == nil
					end,
					function()
						active_rg = nil
						api.nvim_input("<C-u>err")
					end,
				},
				{
					function()
						return query_is("err")() and active_rg ~= nil
					end,
					function()
						active_rg.stdout(nil, "ok.lua\0" .. "1\0" .. "1\0partial hit\n")
						active_rg.stderr(nil, "permission denied\n")
						active_rg.stdout(nil, nil)
						active_rg.on_exit({ code = 2, signal = 0 })
					end,
				},
				{
					function()
						return #results_lines() == 1
							and cur_has("partial hit")()
							and input_footer():find("1/1 partial", 1, true) ~= nil
							and #rg_warns == 1
					end,
					function()
						active_rg = nil
						api.nvim_input("<C-u>sig")
					end,
				},
				{
					function()
						return query_is("sig")() and active_rg ~= nil
					end,
					function()
						-- Uncapped external signal termination (code=0, signal=9) must fail as partial, not succeed.
						active_rg.stdout(nil, "sig.lua\0" .. "1\0" .. "1\0before kill\n")
						active_rg.stdout(nil, nil)
						active_rg.on_exit({ code = 0, signal = 9 })
					end,
				},
				{
					function()
						return #results_lines() == 1
							and cur_has("before kill")()
							and input_footer():find("1/1 partial", 1, true) ~= nil
							and #rg_warns == 2
							and rg_warns[2]:find("signal 9", 1, true) ~= nil
					end,
					function()
						active_rg = nil
						api.nvim_input("<C-u>tmo")
					end,
				},
				{
					function()
						return query_is("tmo")() and active_rg ~= nil
					end,
					function()
						-- Timeout (code=124) with no matches must settle loading and warn.
						active_rg.stdout(nil, nil)
						active_rg.on_exit({ code = 124, signal = 0 })
					end,
				},
				{
					function()
						return #results_lines() == 0
							and input_footer():find("0/0", 1, true) ~= nil
							and input_footer():find("...", 1, true) == nil
							and #rg_warns == 3
							and rg_warns[3]:find("timed out", 1, true) ~= nil
					end,
					"<Esc>",
				},
			})
		end)
		vim.system, vim.notify = orig_system, orig_notify
		assert(rg_ok, rg_err)

		-- 18d. Real rg with >256 KiB matching line: must omit long line cleanly without aborting or warning.
		if vim.fn.executable("rg") == 1 then
			local long_dir = root .. "/longline"
			vim.fn.mkdir(long_dir, "p")
			local long_file = long_dir .. "/minified.txt"
			local pad_len = 300000
			vim.fn.writefile({
				string.rep("x", pad_len) .. "LONG_LINE_NEEDLE",
				"after LONG_LINE_NEEDLE",
			}, long_file)
			local prev_cwd = vim.fn.getcwd()
			local long_warns = {}
			vim.notify = function(msg, level)
				if level == vim.log.levels.WARN then
					long_warns[#long_warns + 1] = msg
				end
			end
			local long_ok, long_err = pcall(function()
				vim.cmd.cd(long_dir)
				interact(" sg", {
					{ ready, "LONG_LINE_NEEDLE" },
					{
						function()
							local footer = input_footer()
							return #results_lines() == 2
								and footer:find("1/2", 1, true) ~= nil
								and footer:find("...", 1, true) == nil
								and footer:find("partial", 1, true) == nil
						end,
						function()
							local lines = results_lines()
							assert(
								lines[1]:find("[Omitt", 1, true) ~= nil
									and lines[1]:find((":1:%d"):format(pad_len + 1), 1, true) ~= nil,
								"Expected omitted long line with exact 1-based column: " .. vim.inspect(lines)
							)
							assert(
								lines[2]:find(":2:7", 1, true) ~= nil and lines[2]:find("after LONG", 1, true) ~= nil,
								"Expected subsequent normal line after long line: " .. vim.inspect(lines)
							)
							assert(#long_warns == 0, "Expected no warnings for long line: " .. vim.inspect(long_warns))
							api.nvim_input("<CR>")
						end,
					},
				})
				local pos = api.nvim_win_get_cursor(0)
				assert(
					api.nvim_buf_get_name(0) == long_file and pos[1] == 1 and pos[2] == pad_len,
					("Expected jump to long line column %d, got %s:%d:%d"):format(
						pad_len,
						api.nvim_buf_get_name(0),
						pos[1],
						pos[2]
					)
				)
			end)
			vim.notify = orig_notify
			pcall(vim.cmd.cd, prev_cwd)
			vim.fn.delete(long_dir, "rf")
			assert(long_ok, long_err)
		end
	end

	-- 19. Quickfix / Location list -> picker (`cp` buffer-local in qf windows).
	do
		local orig_notify = vim.notify
		local infos = {}
		vim.notify = function(msg, level)
			if level == vim.log.levels.INFO then
				infos[#infos + 1] = msg
			end
		end

		local qf_ok, qf_err = pcall(function()
			vim.cmd.edit(source_file)
			local edit_win = api.nvim_get_current_win()
			vim.fn.setqflist({}, " ", {
				title = "QfTest",
				items = {
					{ filename = source_file, lnum = 2, col = 1, text = "a+b literal" },
					{ filename = target_file, lnum = 3, col = 1, text = "other" },
					{ text = "note without file" },
				},
			})
			vim.cmd("botright copen")
			local qf_win = api.nvim_get_current_win()
			-- Under -u NONE, ensure FileType qf fires just like in normal startup.
			if vim.bo.filetype ~= "qf" then
				vim.bo.filetype = "qf"
			end

			-- cp opens Quickfix in picker, filters, and jumps to target in the editing window.
			interact("cp", {
				{
					function()
						return ready()
							and current_input_title():find("Quickfix: QfTest", 1, true) ~= nil
							and #results_lines() == 3
					end,
					"other",
				},
				{
					function()
						return query_is("other")() and cur_has("other")()
					end,
					"<CR>",
				},
			})
			assert(vim.wait(200, function()
				return api.nvim_get_current_win() == edit_win
					and api.nvim_buf_get_name(0) == target_file
					and api.nvim_win_get_cursor(0)[1] == 3
			end), "Quickfix cp confirm must jump to target_file:3 in the editing window")
			assert(vim.fn.getqflist({ idx = 0 }).idx == 2, "Quickfix cp confirm must sync qf idx")

			-- <M-a><M-CR> from Quickfix picker pushes a filtered quickfix list onto the stack.
			local nr_before = vim.fn.getqflist({ nr = "$" }).nr
			api.nvim_set_current_win(qf_win)
			interact("cp", {
				{ ready, "target" },
				{
					function()
						return query_is("target")() and #results_lines() == 1 and cur_has("target.txt")()
					end,
					"<M-a>",
				},
				{
					function()
						return marked_count() == 1
					end,
					"<M-CR>",
				},
			})
			assert(vim.wait(200, function()
				return vim.fn.getqflist({ nr = "$" }).nr == nr_before + 1
			end), "Quickfix cp <M-CR> must push a new quickfix list")
			local new_qf = vim.fn.getqflist({ title = 1, items = 1 })
			assert(#new_qf.items == 1 and new_qf.items[1].lnum == 3, "Filtered quickfix list has wrong items")
			assert(new_qf.title:find("Quickfix: QfTest : target", 1, true) ~= nil, "Unexpected filtered qf title: " .. new_qf.title)
			vim.cmd.cclose()

			-- Location list cp opens Loclist, jumps to editing window, and <M-CR> writes back to loclist (not qf).
			api.nvim_set_current_win(edit_win)
			vim.cmd.edit(source_file)
			vim.fn.setloclist(edit_win, {}, " ", {
				title = "LocTest",
				items = {
					{ filename = source_file, lnum = 1, col = 1, text = "needle" },
					{ filename = target_file, lnum = 2, col = 1, text = "loc needle" },
				},
			})
			vim.cmd("lopen")
			local loc_win = api.nvim_get_current_win()
			if vim.bo.filetype ~= "qf" then
				vim.bo.filetype = "qf"
			end
			interact("cp", {
				{
					function()
						return ready()
							and current_input_title():find("Loclist: LocTest", 1, true) ~= nil
							and #results_lines() == 2
					end,
					"loc needle",
				},
				{
					function()
						return query_is("loc needle")() and cur_has("loc needle")()
					end,
					"<CR>",
				},
			})
			assert(vim.wait(200, function()
				return api.nvim_get_current_win() == edit_win
					and api.nvim_buf_get_name(0) == target_file
					and api.nvim_win_get_cursor(0)[1] == 2
			end), "Loclist cp confirm must jump to target_file:2 in the editing window")

			local qf_nr_before_loc = vim.fn.getqflist({ nr = "$" }).nr
			local loc_nr_before = vim.fn.getloclist(edit_win, { nr = "$" }).nr
			api.nvim_set_current_win(loc_win)
			interact("cp", {
				{ ready, "loc needle" },
				{
					function()
						return query_is("loc needle")() and #results_lines() == 1
					end,
					"<M-a>",
				},
				{
					function()
						return marked_count() == 1
					end,
					"<M-CR>",
				},
			})
			assert(vim.wait(200, function()
				return vim.fn.getloclist(edit_win, { nr = "$" }).nr == loc_nr_before + 1
			end), "Loclist cp <M-CR> must push a new location list")
			assert(vim.fn.getqflist({ nr = "$" }).nr == qf_nr_before_loc, "Loclist cp <M-CR> must not overwrite quickfix list")
			vim.cmd.lclose()

			-- Scheme URI entries: label-left layout, FileReadCmd after filtering (nested-event safe),
			-- error isolation (no silent fallback to Real file), stale list guard, and context.items alignment.
			do
				local function preview_text()
					local pwin = find_win_by_ft("picker_preview")
					if not pwin then
						return ""
					end
					return table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(pwin), 0, -1, false), "\n")
				end
				local scheme_group = api.nvim_create_augroup("picker_test_scheme", { clear = true })
				api.nvim_create_autocmd("FileReadCmd", {
					group = scheme_group,
					pattern = "virt://*",
					callback = function(ev)
						local match = ev.match or ""
						if match:find("broken", 1, true) then
							error("simulated reader failure")
						elseif match:find("empty", 1, true) then
							return
						end
						api.nvim_buf_set_lines(ev.buf, 1, 1, false, { "package virt", "// from FileReadCmd " .. match })
					end,
				})
				vim.cmd(([[
					function! VirtReal(url) abort
						if a:url =~# 'broken'
							return %s
						endif
						return %s
					endfunction
				]]):format(vim.fn.string(target_file), vim.fn.string(vim.fs.joinpath(project, "api/demo.go"))))
				local virt_buf = vim.fn.bufadd("virt:///repo/.git//deadbeef/api/demo.go")
				local broken_buf = vim.fn.bufadd("virt:///repo/.git//deadbeef/broken.txt")
				local empty_buf = vim.fn.bufadd("virt:///repo/.git//deadbeef/empty.go")
				local warns = {}
				local orig_notify_inner = vim.notify
				vim.notify = function(msg, level)
					if level == vim.log.levels.WARN then
						warns[#warns + 1] = msg
					else
						orig_notify_inner(msg, level)
					end
				end
				local virt_ok, virt_err = pcall(function()
					vim.fn.setqflist({}, " ", {
						title = "VirtList",
						items = {
							{ bufnr = virt_buf, text = "M" },
							{ filename = target_file, text = "R100" },
							{ bufnr = broken_buf, text = "D" },
							{ bufnr = empty_buf, text = "A" },
							{ text = "plain summary note" },
						},
						context = {
							items = {
								{ diff = { { filename = "old/demo.go" } } },
								{ diff = { { filename = "old/target.txt" } } },
								{ diff = {} },
								{ diff = {} },
								{ diff = {} },
							},
						},
					})
					vim.cmd("botright copen")
					if vim.bo.filetype ~= "qf" then
						vim.bo.filetype = "qf"
					end
					interact("cp", {
						{
							function()
								local lines = results_lines()
								return ready()
									and #lines == 5
									and lines[1]:find("   M │ api/demo.go", 1, true) ~= nil
									and lines[2]:find("R100 │ target.txt", 1, true) ~= nil
									and lines[1]:find("::", 1, true) == nil
									and lines[1]:find("virt://", 1, true) == nil
									and win_title("picker_preview"):find("api/demo.go", 1, true) ~= nil
									and preview_text():find("from FileReadCmd", 1, true) ~= nil
							end,
							-- Typing a query fires TextChangedI; FileReadCmd must still run via vim.schedule.
							"^M demo",
						},
						{
							function()
								return query_is("^M demo")()
									and #results_lines() == 1
									and preview_text():find("from FileReadCmd", 1, true) ~= nil
							end,
							"<C-u>^D",
						},
						{
							-- Broken FileReadCmd must show error, NOT fall back to VirtReal's target_file ("needle").
							function()
								local pt = preview_text()
								return query_is("^D")()
									and #results_lines() == 1
									and pt:find("Cannot preview:", 1, true) ~= nil
									and pt:find("needle", 1, true) == nil
							end,
							"<C-u>^A",
						},
						{
							-- Empty FileReadCmd renders empty content without error.
							function()
								return query_is("^A")()
									and #results_lines() == 1
									and preview_text() == ""
							end,
							"<C-u>^R100",
						},
						{
							function()
								return query_is("^R100")() and #results_lines() == 1
							end,
							"<M-a>",
						},
						{
							function()
								return marked_count() == 1
							end,
							"<M-CR>",
						},
					})
					local filtered = vim.fn.getqflist({ items = 1, context = 1 })
					assert(#filtered.items == 1 and type(filtered.context) == "table" and #filtered.context.items == 1
						and filtered.context.items[1].diff[1].filename == "old/target.txt",
						"Filtered URI qf must preserve aligned context.items")

					-- Plain text entry confirm keeps focus in qf window instead of opening a file.
					vim.fn.setqflist({}, " ", {
						title = "PlainOnly",
						items = {
							{ filename = source_file, lnum = 1, col = 1, text = "first" },
							{ text = "plain summary note" },
						},
					})
					vim.cmd("botright copen")
					local plain_qf_win = api.nvim_get_current_win()
					if vim.bo.filetype ~= "qf" then
						vim.bo.filetype = "qf"
					end
					interact("cp", {
						{ ready, "plain summary" },
						{
							function()
								return query_is("plain summary")() and #results_lines() == 1
							end,
							"<CR>",
						},
					})
					assert(vim.wait(200, function()
						return api.nvim_get_current_win() == plain_qf_win
							and api.nvim_win_get_cursor(plain_qf_win)[1] == 2
					end), "Plain text qf entry confirm must stay on qf line without jumping edit window")

					-- Stale list guard: mutating the qf list while picker is open blocks confirm with a warning.
					local warns_before = #warns
					interact("cp", {
						{
							ready,
							function()
								vim.fn.setqflist({}, "r", { items = { { filename = target_file, lnum = 1, text = "replaced" } } })
								api.nvim_input("<CR>")
							end,
						},
					})
					assert(vim.wait(200, function()
						return #warns > warns_before and warns[#warns]:find("changed", 1, true) ~= nil
					end), "Confirming after qf list changed must warn instead of jumping to stale idx")
					vim.cmd.cclose()
				end)
				vim.notify = orig_notify_inner
				pcall(api.nvim_del_augroup_by_id, scheme_group)
				pcall(vim.cmd, "delfunction VirtReal")
				assert(virt_ok, virt_err)

				-- Custom <Scheme>Real() URI without FileReadCmd falls back to reading the resolved file.
				vim.cmd(([[
					function! DemoReal(url) abort
						return %s
					endfunction
				]]):format(vim.fn.string(target_file)))
				local demo_buf = vim.fn.bufadd("demo:///virtual/target")
				local demo_ok, demo_err = pcall(function()
					vim.fn.setqflist({}, " ", {
						title = "SchemeRealTest",
						items = { { bufnr = demo_buf, lnum = 2, col = 1, text = "via scheme" } },
					})
					vim.cmd("botright copen")
					if vim.bo.filetype ~= "qf" then
						vim.bo.filetype = "qf"
					end
					interact("cp", {
						{
							function()
								local lines = results_lines()
								return ready()
									and #lines == 1
									and lines[1]:find("target.txt", 1, true) ~= nil
									and lines[1]:find("demo://", 1, true) == nil
									and preview_text():find("needle", 1, true) ~= nil
							end,
							"<Esc>",
						},
					})
					vim.cmd.cclose()
				end)
				pcall(vim.cmd, "delfunction DemoReal")
				assert(demo_ok, demo_err)
			end

			-- Empty quickfix list notifies and does not open picker.
			vim.fn.setqflist({}, "r")
			vim.cmd("botright copen")
			if vim.bo.filetype ~= "qf" then
				vim.bo.filetype = "qf"
			end
			vim.api.nvim_feedkeys("cp", "mx", false)
			assert(not picker.is_active(), "Empty quickfix cp must not open picker")
			assert(#infos > 0 and infos[#infos]:find("empty", 1, true) ~= nil, "Empty quickfix cp must notify")
			vim.cmd.cclose()
		end)
		vim.notify = orig_notify
		assert(qf_ok, qf_err)
	end

	-- 20. Jumplist (<leader>sj): newest first, loaded line text, jump to position, and <M-CR> to quickfix.
	do
		vim.cmd("clearjumps")
		vim.cmd.edit(target_file)
		api.nvim_win_set_cursor(0, { 3, 2 })
		vim.cmd("normal! m'")
		vim.cmd.edit(source_file)
		api.nvim_win_set_cursor(0, { 2, 0 })
		vim.cmd("normal! m'")
		api.nvim_win_set_cursor(0, { 1, 0 })

		interact(" sj", {
			{
				function()
					local lines = results_lines()
					return ready()
						and #lines >= 2
						and lines[1]:find("source.txt:2:1", 1, true) ~= nil
						and lines[1]:find("a+b literal", 1, true) ~= nil
						and lines[2]:find("target.txt:3:3", 1, true) ~= nil
				end,
				"target.txt",
			},
			{
				function()
					return query_is("target.txt")() and cur_has("target.txt:3:3")()
				end,
				"<CR>",
			},
		})
		assert(vim.wait(200, function()
			return api.nvim_buf_get_name(0) == target_file
				and api.nvim_win_get_cursor(0)[1] == 3
				and api.nvim_win_get_cursor(0)[2] == 2
		end), "Jumplist <leader>sj confirm must jump to target_file:3:3")
	end

	-- 21. In-place <M-d> deletion for Buffers, Marks, and Quickfix.
	do
		-- 21a. Buffers <M-d>: deletes clean buffer, skips modified buffer, keeps window intact.
		local clean_buf = api.nvim_create_buf(true, false)
		api.nvim_buf_set_name(clean_buf, vim.fs.joinpath(project, "del_clean.txt"))
		local dirty_buf = api.nvim_create_buf(true, false)
		api.nvim_buf_set_name(dirty_buf, vim.fs.joinpath(project, "del_dirty.txt"))
		api.nvim_buf_set_lines(dirty_buf, 0, -1, false, { "unsaved" })
		vim.bo[dirty_buf].modified = true
		local wins_before = #api.nvim_tabpage_list_wins(0)
		local warns = {}
		local orig_notify = vim.notify
		vim.notify = function(msg, level)
			if level == vim.log.levels.WARN then
				warns[#warns + 1] = msg
			end
		end
		local del_ok, del_err = pcall(function()
			interact(" sb", {
				{ has_results, "del_clean.txt" },
				{
					function()
						return query_is("del_clean.txt")() and cur_has("del_clean.txt")()
					end,
					"<M-d>",
				},
				{
					function()
						return #results_lines() == 0
					end,
					"<C-u>del_dirty.txt",
				},
				{
					function()
						return query_is("del_dirty.txt")() and cur_has("del_dirty.txt")()
					end,
					"<M-d>",
				},
				{
					function()
						return #warns >= 1 and warns[#warns]:find("modified", 1, true) ~= nil and #results_lines() == 1
					end,
					"<Esc>",
				},
			})
			assert(not api.nvim_buf_is_valid(clean_buf) or not vim.bo[clean_buf].buflisted, "Clean buffer must be deleted")
			assert(api.nvim_buf_is_valid(dirty_buf) and vim.bo[dirty_buf].buflisted, "Modified buffer must not be deleted")
			assert(#api.nvim_tabpage_list_wins(0) == wins_before, "Deleting buffer must not close windows")

			-- 21b. Marks <M-d>: deletes local a-z and global A-Z marks in place.
			vim.cmd.edit(target_file)
			api.nvim_win_set_cursor(0, { 2, 0 })
			vim.cmd("normal! mz")
			vim.cmd("normal! mZ")
			interact(" sm", {
				{ has_results, "^z " },
				{
					function()
						return query_is("^z ")() and cur_has("z │")()
					end,
					"<M-d>",
				},
				{
					function()
						return #results_lines() == 1 and cur_has("Z │")()
					end,
					"<M-d>",
				},
				{
					function()
						return #results_lines() == 0
					end,
					"<Esc>",
				},
			})
			assert(api.nvim_buf_get_mark(0, "z")[1] == 0, "Local mark z must be deleted")
			assert(api.nvim_get_mark("Z", {})[1] == 0, "Global mark Z must be deleted")

			-- 21c. Quickfix cp <M-d>: drops entry onto a new qf stack list preserving context.items.
			vim.fn.setqflist({}, " ", {
				title = "DelQfTest",
				items = {
					{ filename = source_file, lnum = 1, col = 1, text = "keep_me" },
					{ filename = target_file, lnum = 2, col = 1, text = "drop_me" },
				},
				context = {
					items = { { tag = "keep" }, { tag = "drop" } },
				},
			})
			local id_before = vim.fn.getqflist({ id = 0 }).id
			vim.cmd("botright copen")
			if vim.bo.filetype ~= "qf" then
				vim.bo.filetype = "qf"
			end
			interact("cp", {
				{
					function()
						return ready() and #results_lines() == 2
					end,
					"drop_me",
				},
				{
					function()
						return query_is("drop_me")() and cur_has("drop_me")()
					end,
					"<M-d>",
				},
				{
					function()
						return #results_lines() == 0
					end,
					"<C-u>",
				},
				{
					function()
						return query_is("")() and #results_lines() == 1 and cur_has("keep_me")()
					end,
					"<Esc>",
				},
			})
			assert(vim.fn.getqflist({ id = 0 }).id > id_before, "Quickfix <M-d> must push a new list onto the stack")
			local after_qf = vim.fn.getqflist({ items = 1, context = 1 })
			assert(#after_qf.items == 1 and after_qf.items[1].text == "keep_me", "Quickfix <M-d> kept wrong items")
			assert(after_qf.context.items[1].tag == "keep", "Quickfix <M-d> must keep aligned context.items")
			vim.cmd.cclose()
		end)
		vim.notify = orig_notify
		if api.nvim_buf_is_valid(dirty_buf) then
			api.nvim_buf_delete(dirty_buf, { force = true })
		end
		assert(del_ok, del_err)
	end

	-- 22. Selection movement O(1) highlight update, debounced preview, and safe preview title formatting.
	do
		local large_items = {}
		for i = 1, 500 do
			large_items[i] = { id = i, text = ("entry_%04d"):format(i) }
		end
		local show_calls = 0
		local preview_calls = 0
		local show_after_initial = 0
		interact(function()
			picker.open({
				source = {
					name = "Large Movement",
					items = large_items,
					show = function(item)
						show_calls = show_calls + 1
						return { { item.text, "PickerFile" } }
					end,
					preview = function(buf, item, ctx)
						preview_calls = preview_calls + 1
						if item.id == 2 then
							ctx.set_title({ { " chunked_title.lua ", "FloatTitle" } })
						else
							ctx.set_title(("item_%d.lua"):format(item.id))
						end
						api.nvim_buf_set_lines(buf, 0, -1, false, { "PREVIEW:" .. item.text })
					end,
				},
			})
		end, {
			{
				function()
					local _, pbuf = find_win_by_ft("picker_preview")
					if not ready() or input_footer():find("1/500", 1, true) == nil or not pbuf then
						return false
					end
					if api.nvim_buf_get_lines(pbuf, 0, 1, false)[1] ~= "PREVIEW:entry_0001" then
						return false
					end
					show_after_initial = show_calls
					return true
				end,
				"<C-n><C-n><C-p>",
			},
			{
				function()
					local _, pbuf = find_win_by_ft("picker_preview")
					if not cur_has("entry_0002")() or not pbuf then
						return false
					end
					return api.nvim_buf_get_lines(pbuf, 0, 1, false)[1] == "PREVIEW:entry_0002"
				end,
				function()
					assert(show_calls == show_after_initial,
						("Moving selection must not re-format all rows (before=%d, after=%d)"):format(show_after_initial, show_calls))
					local ptitle = win_title("picker_preview")
					assert(ptitle:find("chunked_title.lua", 1, true) ~= nil and ptitle:find("table:", 1, true) == nil,
						"Preview title must handle chunk tables cleanly: " .. ptitle)
					local _, rbuf = find_win_by_ft("picker_results")
					local ns_cur = api.nvim_get_namespaces()["picker/current"]
					local marks = api.nvim_buf_get_extmarks(rbuf, ns_cur, 0, -1, {})
					assert(#marks == 1 and marks[1][2] == 1, "picker/current extmark must track row 2 (0-based 1)")
					api.nvim_input("<Esc>")
				end,
			},
		})
	end

	-- 23. Streaming re-entrancy: preview synchronously starting a new search must not be clobbered by old settle_stream
	do
		local triggered = false
		local v2_stream = nil
		interact(function()
			picker.open({
				source = {
					name = "Stream Reentrant Preview",
					search = function(filter, _, stream)
						if filter.query == "" then
							stream.push({ "first" })
							stream.finish()
						elseif filter.query == "v2" then
							v2_stream = stream
							vim.defer_fn(function()
								stream.push({ "second" })
								stream.finish()
							end, 30)
						end
					end,
					preview = function(buf, item)
						api.nvim_buf_set_lines(buf, 0, -1, false, { "P:" .. item })
						if item == "first" and not triggered then
							triggered = true
							local _, ibuf = find_win_by_ft("picker_input")
							if ibuf then
								api.nvim_buf_set_lines(ibuf, 0, -1, false, { "v2" })
								api.nvim_exec_autocmds("TextChangedI", { buffer = ibuf })
							end
						end
					end,
				},
			})
		end, {
			{
				function()
					return v2_stream ~= nil and ready() and cur_has("second")()
				end,
				function()
					local lines = results_lines()
					assert(#lines == 1 and lines[1]:find("second", 1, true) ~= nil,
						"Re-entrant v2 stream must not be cleared by old stream settlement: " .. vim.inspect(lines))
					api.nvim_input("<Esc>")
				end,
			},
		})
	end

	-- 24. Input syntax highlighting: path filters, fzf-like operators/patterns, and :line suffix
	do
		local function input_hl_spans()
			local _, ibuf = find_win_by_ft("picker_input")
			local ns_in = api.nvim_get_namespaces()["picker/input"]
			assert(ibuf and ns_in, "Expected picker_input buffer and picker/input namespace")
			local line = api.nvim_buf_get_lines(ibuf, 0, 1, false)[1] or ""
			local marks = api.nvim_buf_get_extmarks(ibuf, ns_in, 0, -1, { details = true })
			local out = {}
			for _, m in ipairs(marks) do
				local sc, ec = m[3], m[4].end_col
				out[#out + 1] = { line:sub(sc + 1, ec), m[4].hl_group }
			end
			return out
		end

		interact(function()
			picker.open({
				initial_query = "{path}=",
				source = {
					name = "Filter HL",
					path_filter = true,
					items = { { path = "src/a.go", text = "a" } },
				},
			})
		end, {
			{
				ready,
				function()
					local spans = input_hl_spans()
					assert(
						vim.deep_equal(spans, { { "{path}", "PickerFilterField" }, { "=", "PickerFilterOp" } }),
						"Expected {path}= to highlight field and operator: " .. vim.inspect(spans)
					)
					local _, ibuf = find_win_by_ft("picker_input")
					api.nvim_buf_set_lines(
						ibuf,
						0,
						-1,
						false,
						{ "{path}=src/**/*.go {path}!=my\\ dir/*.lua -- 'func' !mock | ^main foo" }
					)
					api.nvim_exec_autocmds("TextChangedI", { buffer = ibuf })
				end,
			},
			{
				function()
					return #input_hl_spans() == 15
				end,
				function()
					local spans = input_hl_spans()
					assert(
						vim.deep_equal(spans, {
							{ "{path}", "PickerFilterField" },
							{ "=", "PickerFilterOp" },
							{ "src/**/*.go", "PickerFilterGlob" },
							{ "{path}", "PickerFilterField" },
							{ "!=", "PickerFilterOp" },
							{ "my\\ dir/*.lua", "PickerFilterGlob" },
							{ "--", "PickerFilterSep" },
							{ "'", "PickerFilterOp" },
							{ "func", "PickerFilterGlob" },
							{ "'", "PickerFilterOp" },
							{ "!", "PickerFilterOp" },
							{ "mock", "PickerFilterGlob" },
							{ "|", "PickerFilterOp" },
							{ "^", "PickerFilterOp" },
							{ "main", "PickerFilterGlob" },
						}),
						"Unexpected combined path-filter + fzf input highlights: " .. vim.inspect(spans)
					)
					local _, ibuf = find_win_by_ft("picker_input")
					api.nvim_buf_set_lines(ibuf, 0, -1, false, { "{path}=*.lua bad -- x" })
					api.nvim_exec_autocmds("TextChangedI", { buffer = ibuf })
				end,
			},
			{
				function()
					local spans = input_hl_spans()
					return #spans == 5 and spans[4][1] == "bad"
				end,
				function()
					local spans = input_hl_spans()
					assert(
						spans[4][2] == "PickerFilterError",
						"Expected invalid token to highlight as PickerFilterError: " .. vim.inspect(spans)
					)
					local _, ibuf = find_win_by_ft("picker_input")
					api.nvim_buf_set_lines(ibuf, 0, -1, false, { "git --version" })
					api.nvim_exec_autocmds("TextChangedI", { buffer = ibuf })
				end,
			},
			{
				function()
					return #input_hl_spans() == 0
				end,
				"<Esc>",
			},
		})

		-- Non-path_filter static source: ignores {path}=, still highlights fzf operators
		interact(function()
			picker.open({
				initial_query = "{path}=*.lua -- .lua$",
				source = {
					name = "No Filter HL",
					items = { "foo.lua" },
				},
			})
		end, {
			{
				ready,
				function()
					local spans = input_hl_spans()
					assert(
						vim.deep_equal(spans, {
							{ ".lua", "PickerFilterGlob" },
							{ "$", "PickerFilterOp" },
						}),
						"Non-path_filter static source must highlight fzf suffix only: " .. vim.inspect(spans)
					)
					api.nvim_input("<Esc>")
				end,
			},
		})

		-- Live Grep style (path_filter=true, highlight_matches=false): does NOT highlight rg regex as fzf
		interact(function()
			picker.open({
				initial_query = "{path}=*.go -- ^func|bar",
				source = {
					name = "Raw Regex HL",
					path_filter = true,
					highlight_matches = false,
					search = function(_, done)
						done({})
					end,
				},
			})
		end, {
			{
				ready,
				function()
					local spans = input_hl_spans()
					assert(
						vim.deep_equal(spans, {
							{ "{path}", "PickerFilterField" },
							{ "=", "PickerFilterOp" },
							{ "*.go", "PickerFilterGlob" },
							{ "--", "PickerFilterSep" },
						}),
						"Raw regex source must not highlight fzf operators after --: " .. vim.inspect(spans)
					)
					api.nvim_input("<Esc>")
				end,
			},
		})

		-- Files :line suffix highlighting
		interact(function()
			picker.open({
				initial_query = "^picker.lua:42",
				source = {
					name = "Files Line HL",
					path_filter = true,
					highlight_matches = true,
					match_query = function(q)
						return q:match("^(.+):([0-9]*)$")
					end,
					search = function(_, done)
						done({ "picker.lua" })
					end,
				},
			})
		end, {
			{
				ready,
				function()
					local spans = input_hl_spans()
					assert(
						vim.deep_equal(spans, {
							{ "^", "PickerFilterOp" },
							{ "picker.lua", "PickerFilterGlob" },
							{ ":42", "PickerLine" },
						}),
						"Files source must highlight :line suffix with PickerLine: " .. vim.inspect(spans)
					)
					api.nvim_input("<Esc>")
				end,
			},
		})
	end

	-- 25. Lazy Tree-sitter highlighting for code snippets in result rows
	do
		local has_lua_ts = pcall(vim.treesitter.language.add, "lua")
			and vim.treesitter.query.get("lua", "highlights") ~= nil
		if has_lua_ts then
			local code_items = {}
			for i = 1, 200 do
				code_items[i] = {
					path = ("mod_%03d.lua"):format(i),
					lnum = i,
					col = 1,
					line = ("local function fn_%d(x) return x + %d end"):format(i, i),
				}
			end
			interact(function()
				picker.open({
					source = {
						name = "Code Row TS",
						items = code_items,
						show = function(item, width)
							local loc = (":%d:%d │ "):format(item.lnum, item.col)
							return {
								{ item.path, "PickerFile" },
								{ loc, "PickerLine" },
								{ item.line, nil, item.path },
							}
						end,
					},
				})
			end, {
				{
					function()
						if not ready() or input_footer():find("1/200", 1, true) == nil then
							return false
						end
						vim.cmd("redraw")
						local _, rbuf = find_win_by_ft("picker_results")
						local ns_code = api.nvim_get_namespaces()["picker/code"]
						if not rbuf or not ns_code then
							return false
						end
						local marks = api.nvim_buf_get_extmarks(rbuf, ns_code, 0, -1, { details = true })
						return #marks > 0
					end,
					function()
						local rwin, rbuf = find_win_by_ft("picker_results")
						local ns_code = api.nvim_get_namespaces()["picker/code"]
						local marks = api.nvim_buf_get_extmarks(rbuf, ns_code, 0, -1, { details = true })
						local max_row = -1
						local has_lua_hl = false
						for _, m in ipairs(marks) do
							if m[2] > max_row then
								max_row = m[2]
							end
							if m[4].hl_group and vim.endswith(m[4].hl_group, ".lua") then
								has_lua_hl = true
							end
							assert(
								m[4].priority == 135,
								"Code snippet TS extmarks must use priority 135 (below PickerMatch 150)"
							)
						end
						local win_h = api.nvim_win_get_height(rwin)
						assert(has_lua_hl, "Expected @*.lua Tree-sitter highlight groups on visible code rows")
						assert(
							max_row < win_h + 5,
							("Expected lazy highlighting only for visible rows (max_row=%d, win_h=%d)"):format(max_row, win_h)
						)
						api.nvim_input("<Esc>")
					end,
				},
			})
		end
	end

	-- 26. Files (<leader>sf) path:line1-line2 range support
	do
		local range_file = project .. "/range.txt"
		local long_range_file = project .. "/long_range.txt"
		local range_lines = { "line 1", "line 2", "line 3", "line 4", "line 5", "line 6" }
		vim.fn.writefile(range_lines, range_file)
		local long_lines = {}
		for i = 1, 500 do
			long_lines[i] = ("long line %d"):format(i)
		end
		vim.fn.writefile(long_lines, long_range_file)

		local preview_ns = api.nvim_get_namespaces()["picker/preview"]
		local input_ns = api.nvim_get_namespaces()["picker/input"]

		local function input_hl_spans()
			local _, ibuf = find_win_by_ft("picker_input")
			assert(ibuf and input_ns, "Expected picker_input buffer and picker/input namespace")
			local line = api.nvim_buf_get_lines(ibuf, 0, 1, false)[1] or ""
			local marks = api.nvim_buf_get_extmarks(ibuf, input_ns, 0, -1, { details = true })
			local out = {}
			for _, m in ipairs(marks) do
				out[#out + 1] = { line:sub(m[3] + 1, m[4].end_col), m[4].hl_group }
			end
			return out
		end

		local function preview_ready_with_mark(min_lines)
			return function()
				local pwin, pbuf = find_win_by_ft("picker_preview")
				if not pwin or not pbuf or not preview_ns then
					return false
				end
				if min_lines and api.nvim_buf_line_count(pbuf) < min_lines then
					return false
				end
				return #api.nvim_buf_get_extmarks(pbuf, preview_ns, 0, -1, { details = true }) > 0
			end
		end

		local function preview_marks()
			local pwin, pbuf = find_win_by_ft("picker_preview")
			assert(pwin and pbuf and preview_ns, "Expected picker_preview buffer and namespace")
			return api.nvim_buf_get_extmarks(pbuf, preview_ns, 0, -1, { details = true }), pwin, pbuf
		end

		local function exit_visual()
			if vim.fn.mode() ~= "n" then
				api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
			end
		end

		local function assert_normal(expected_file, expected_line, label)
			assert(
				vim.wait(300, function()
					return not picker.is_active()
						and vim.fn.mode() == "n"
						and api.nvim_buf_get_name(0) == expected_file
						and (not expected_line or vim.fn.line(".") == expected_line)
				end),
				("%s: expected Normal %s:%s, got mode=%s %s:%d"):format(
					label,
					expected_file,
					tostring(expected_line),
					vim.fn.mode(),
					api.nvim_buf_get_name(0),
					vim.fn.line(".")
				)
			)
		end

		local function assert_visual_range(expected_file, expected_start, expected_end, label)
			assert(
				vim.wait(300, function()
					return not picker.is_active()
						and vim.fn.mode() == "V"
						and api.nvim_buf_get_name(0) == expected_file
						and vim.fn.line(".") == expected_start
						and vim.fn.line("v") == expected_end
				end),
				("%s: expected Visual V %s:%d..%d (cursor on %d), got mode=%s %s dot=%d v=%d"):format(
					label,
					expected_file,
					expected_start,
					expected_end,
					expected_start,
					vim.fn.mode(),
					api.nvim_buf_get_name(0),
					vim.fn.line("."),
					vim.fn.line("v")
				)
			)
		end

		-- 26.1 Intermediate typing `range.txt:2-` keeps result, highlights `:2-`, previews line 2, confirms in Normal mode
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:2-" },
			{
				function()
					return query_is("range.txt:2-")() and cur_has("range.txt")() and preview_ready_with_mark()()
				end,
				function()
					local spans = input_hl_spans()
					assert(
						vim.deep_equal(spans, { { ":2-", "PickerLine" } }),
						"Expected :2- highlighted as PickerLine: " .. vim.inspect(spans)
					)
					local marks, pwin = preview_marks()
					assert(
						marks[1][2] == 1 and marks[1][4].line_hl_group == "PickerPreviewLine",
						"Expected single-line preview highlight on line 2: " .. vim.inspect(marks[1])
					)
					assert(vim.deep_equal(api.nvim_win_get_cursor(pwin), { 2, 0 }))
					api.nvim_input("<CR>")
				end,
			},
		})
		assert_normal(range_file, 2, "intermediate range.txt:2-")

		-- 26.2 Range `range.txt:2-4` (Insert-mode <CR>), preview range, input hl, and yank
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:2-4" },
			{
				function()
					return query_is("range.txt:2-4")() and cur_has("range.txt")() and preview_ready_with_mark()()
				end,
				function()
					local spans = input_hl_spans()
					assert(
						vim.deep_equal(spans, { { ":2-4", "PickerLine" } }),
						"Expected :2-4 highlighted as PickerLine: " .. vim.inspect(spans)
					)
					local marks, pwin = preview_marks()
					local m = marks[1]
					assert(
						m[2] == 1
							and m[3] == 0
							and m[4].end_row == 4
							and m[4].end_col == 0
							and m[4].hl_eol == true
							and m[4].hl_group == "PickerPreviewLine",
						"Unexpected preview range extmark: " .. vim.inspect(m)
					)
					assert(vim.deep_equal(api.nvim_win_get_cursor(pwin), { 2, 0 }))
					api.nvim_input("<CR>")
				end,
			},
		})
		assert_visual_range(range_file, 2, 4, "range.txt:2-4")
		api.nvim_feedkeys('"ry', "nx", false)
		assert(vim.fn.mode() == "n", "Yank from Visual Line must return to Normal mode")
		assert(
			vim.fn.getreg("r") == "line 2\nline 3\nline 4\n",
			"Unexpected yanked range: " .. vim.inspect(vim.fn.getreg("r"))
		)

		-- Path filter combined with anchors and range suffix highlighting
		interact(" sf", {
			{ has_results, "{path}=*.txt -- ^range.txt$:2-4" },
			{
				function()
					return query_is("{path}=*.txt -- ^range.txt$:2-4")() and cur_has("range.txt")()
				end,
				function()
					local spans = input_hl_spans()
					assert(
						vim.deep_equal(spans, {
							{ "{path}", "PickerFilterField" },
							{ "=", "PickerFilterOp" },
							{ "*.txt", "PickerFilterGlob" },
							{ "--", "PickerFilterSep" },
							{ "^", "PickerFilterOp" },
							{ "range.txt", "PickerFilterGlob" },
							{ "$", "PickerFilterOp" },
							{ ":2-4", "PickerLine" },
						}),
						"Unexpected path-filter + range input spans: " .. vim.inspect(spans)
					)
					api.nvim_input("<Esc>")
				end,
			},
		})

		-- 26.3 Normal-mode confirm (`<C-\><C-n><CR>`)
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:2-4" },
			{
				function()
					return query_is("range.txt:2-4")() and cur_has("range.txt")()
				end,
				"<C-\\><C-n><CR>",
			},
		})
		assert_visual_range(range_file, 2, 4, "Normal-mode confirm range.txt:2-4")
		exit_visual()

		-- 26.4 Split action (`<C-v>`)
		vim.cmd.edit(source_file)
		local win_count_before = #api.nvim_tabpage_list_wins(0)
		interact(" sf", {
			{ has_results, "range.txt:2-4" },
			{
				function()
					return query_is("range.txt:2-4")() and cur_has("range.txt")()
				end,
				"<C-v>",
			},
		})
		assert_visual_range(range_file, 2, 4, "vsplit range.txt:2-4")
		assert(#api.nvim_tabpage_list_wins(0) == win_count_before + 1, "Expected <C-v> to open vertical split")
		exit_visual()
		vim.cmd.close()

		-- 26.5 Reversed range (`range.txt:4-2`)
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:4-2" },
			{
				function()
					return query_is("range.txt:4-2")() and cur_has("range.txt")() and preview_ready_with_mark()()
				end,
				function()
					local marks, pwin = preview_marks()
					local m = marks[1]
					assert(
						m[2] == 1 and m[3] == 0 and m[4].end_row == 4 and m[4].end_col == 0 and m[4].hl_eol == true,
						"Reversed range preview must normalize to 2..4: " .. vim.inspect(m)
					)
					assert(vim.deep_equal(api.nvim_win_get_cursor(pwin), { 2, 0 }))
					api.nvim_input("<CR>")
				end,
			},
		})
		assert_visual_range(range_file, 2, 4, "reversed range.txt:4-2")
		exit_visual()

		-- 26.6 Same-line range (`range.txt:3-3`)
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:3-3" },
			{
				function()
					return query_is("range.txt:3-3")() and cur_has("range.txt")() and preview_ready_with_mark()()
				end,
				function()
					local marks = preview_marks()
					local m = marks[1]
					assert(
						m[2] == 2 and m[3] == 0 and m[4].end_row == 3 and m[4].end_col == 0 and m[4].hl_eol == true,
						"Same-line range preview must highlight line 3: " .. vim.inspect(m)
					)
					api.nvim_input("<CR>")
				end,
			},
		})
		assert_visual_range(range_file, 3, 3, "same-line range.txt:3-3")
		exit_visual()

		-- 26.7 Out-of-bounds clamping
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:4-999" },
			{
				function()
					return query_is("range.txt:4-999")() and cur_has("range.txt")()
				end,
				"<CR>",
			},
		})
		assert_visual_range(range_file, 4, 6, "clamped end range.txt:4-999")
		exit_visual()

		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:500-999" },
			{
				function()
					return query_is("range.txt:500-999")() and cur_has("range.txt")()
				end,
				"<CR>",
			},
		})
		assert_visual_range(range_file, 6, 6, "clamped both range.txt:500-999")
		exit_visual()

		-- 26.8 Zero / malformed bounds
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:0-4" },
			{
				function()
					return query_is("range.txt:0-4")() and cur_has("range.txt")()
				end,
				"<CR>",
			},
		})
		assert_normal(range_file, 6, "zero start range.txt:0-4")

		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:2-0" },
			{
				function()
					return query_is("range.txt:2-0")() and cur_has("range.txt")()
				end,
				"<CR>",
			},
		})
		assert_normal(range_file, 2, "zero end range.txt:2-0")

		interact(" sf", {
			{ has_results, "range.txt:-4" },
			{
				function()
					return query_is("range.txt:-4")() and #results_lines() == 0
				end,
				"<Esc>",
			},
		})

		-- 26.9 Paste `<C-r>a` and history recall `<C-k>`
		vim.cmd.edit(source_file)
		vim.fn.setreg("a", "range.txt:2-4")
		interact(" sf", {
			{ has_results, "<C-r>a" },
			{
				function()
					return query_is("range.txt:2-4")() and cur_has("range.txt")()
				end,
				"<CR>",
			},
		})
		assert_visual_range(range_file, 2, 4, "pasted range.txt:2-4")
		exit_visual()

		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "<C-k>" },
			{
				function()
					return query_is("range.txt:2-4")() and cur_has("range.txt")()
				end,
				"<CR>",
			},
		})
		assert_visual_range(range_file, 2, 4, "recalled range.txt:2-4")
		exit_visual()

		-- 26.10 Safety guards: OR and negation must NOT split `:2-4`
		vim.cmd.edit(source_file)
		api.nvim_win_set_cursor(0, { 1, 0 })
		vim.cmd.edit(outside_file)
		interact(" sf", {
			{ has_results, "source.txt | range.txt:2-4" },
			{
				function()
					return query_is("source.txt | range.txt:2-4")() and cur_has("source.txt")()
				end,
				"<CR>",
			},
		})
		assert_normal(source_file, 1, "OR guard source.txt | range.txt:2-4")

		vim.cmd.edit(outside_file)
		interact(" sf", {
			{ has_results, "source.txt !range.txt:2-4" },
			{
				function()
					return query_is("source.txt !range.txt:2-4")() and cur_has("source.txt")()
				end,
				"<CR>",
			},
		})
		assert_normal(source_file, 1, "negation guard source.txt !range.txt:2-4")

		-- 26.11 Fold behavior
		local fold_range_file = project .. "/fold_range.txt"
		vim.fn.writefile({ "top", "-- {{{", "inner", "-- }}}", "bottom" }, fold_range_file)
		vim.cmd.edit(fold_range_file)
		vim.wo.foldmethod = "marker"
		vim.wo.foldlevel = 0
		vim.wo.foldenable = true
		assert(
			vim.fn.foldlevel(2) == 1 and vim.fn.foldclosed(2) == 2,
			"Expected marker fold on lines 2..4 to start closed"
		)
		api.nvim_win_set_cursor(0, { 1, 0 })
		interact(" sf", {
			{ has_results, "fold_range.txt:2-4" },
			{
				function()
					return query_is("fold_range.txt:2-4")() and cur_has("fold_range.txt")()
				end,
				"<CR>",
			},
		})
		assert_visual_range(fold_range_file, 2, 4, "closed fold fold_range.txt:2-4")
		assert(
			vim.fn.foldlevel(2) == 1 and vim.fn.foldclosed(2) == -1 and vim.fn.foldclosed(4) == -1,
			"Expected marker fold covering selected range to be opened"
		)
		exit_visual()

		vim.wo.foldenable = false
		api.nvim_win_set_cursor(0, { 1, 0 })
		interact(" sf", {
			{ has_results, "fold_range.txt:2-4" },
			{
				function()
					return query_is("fold_range.txt:2-4")() and cur_has("fold_range.txt")()
				end,
				"<CR>",
			},
		})
		assert_visual_range(fold_range_file, 2, 4, "foldenable=false fold_range.txt:2-4")
		assert(vim.wo.foldenable == false, "select_lines must not enable folding when foldenable is false")
		exit_visual()
		vim.wo.foldmethod = "manual"
		vim.wo.foldlevel = 99

		-- 26.12 Large end line preview limit (`long_range.txt:10-480`)
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "long_range.txt:10-480" },
			{
				function()
					return query_is("long_range.txt:10-480")()
						and cur_has("long_range.txt")()
						and preview_ready_with_mark(480)()
				end,
				function()
					local marks, pwin, pbuf = preview_marks()
					assert(api.nvim_buf_line_count(pbuf) >= 480, "Expected preview to load >= 480 lines")
					local m = marks[1]
					assert(
						m[2] == 9
							and m[3] == 0
							and m[4].end_row == 480
							and m[4].end_col == 0
							and m[4].hl_eol == true
							and m[4].hl_group == "PickerPreviewLine",
						"Unexpected long range preview extmark: " .. vim.inspect(m)
					)
					assert(vim.deep_equal(api.nvim_win_get_cursor(pwin), { 10, 0 }))
					api.nvim_input("<Esc>")
				end,
			},
		})

		-- 26.13 Quickfix export & isolation
		vim.fn.setqflist({}, "r")
		vim.cmd.edit(source_file)
		interact(" sf", {
			{ has_results, "range.txt:2-4" },
			{
				function()
					return query_is("range.txt:2-4")() and cur_has("range.txt")()
				end,
				"<M-CR>",
			},
		})
		assert(
			vim.wait(500, function()
				return not picker.is_active()
					and vim.fn.mode() == "n"
					and vim.bo.buftype == "quickfix"
					and #vim.fn.getqflist() == 1
			end),
			"range.txt:2-4 <M-CR> must export to quickfix in Normal mode"
		)
		local range_qf = vim.fn.getqflist()[1]
		assert(
			range_qf.lnum == 2 and range_qf.end_lnum == 4,
			"Expected quickfix entry lnum=2 end_lnum=4, got " .. vim.inspect(range_qf)
		)
		interact("cp", {
			{ has_results, "range.txt" },
			{ cur_has("range.txt"), "<CR>" },
		})
		assert_normal(range_file, 2, "quickfix cp confirm must stay in Normal mode")
		vim.cmd.cclose()

		for _, path in ipairs({ range_file, fold_range_file, long_range_file }) do
			local b = vim.fn.bufnr(path)
			if b > 0 then
				pcall(api.nvim_buf_delete, b, { force = true })
			end
			pcall(vim.uv.fs_unlink, path)
		end
	end
end

vim.defer_fn(function()
	local runner = coroutine.create(function()
		local ok, err = xpcall(run, debug.traceback)
		if not ok then
			fail(err)
		end
		print("Native picker core, sources, select, stale async, and persistent history passed")
		vim.cmd("qa!")
	end)
	local ok, err = coroutine.resume(runner)
	if not ok then
		fail(err)
	end
end, 50)
