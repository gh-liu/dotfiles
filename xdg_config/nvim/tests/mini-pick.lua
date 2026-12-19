-- From the repository root: nvim --headless -u NONE -i NONE -n '+luafile xdg_config/nvim/tests/mini-pick.lua'
local function fail(message)
	io.stderr:write(tostring(message) .. "\n")
	io.stderr:flush()
	vim.cmd.cquit()
end

local config, root, project, source, target, outside, pick, history, test_mode
local setup_ok, setup_err = xpcall(function()
	config = vim.fn.fnamemodify("xdg_config/nvim", ":p")
	root = vim.fn.tempname()
	vim.fn.mkdir(root .. "/project", "p")
	root = assert(vim.uv.fs_realpath(root))
	test_mode = vim.env.LIU_PICKER_TEST_MODE
	local reload_state = vim.env.LIU_PICKER_TEST_RELOAD_STATE
	vim.env.XDG_STATE_HOME = reload_state or root .. "/state"
	local plugin = vim.fn.globpath(vim.fn.stdpath("data") .. "/site/pack", "*/opt/mini.nvim", false, true)[1]
	assert(plugin, "Install mini.nvim before running this test")
	vim.opt.runtimepath:prepend(vim.fn.fnamemodify(config, ":p"))
	vim.opt.runtimepath:append(plugin)
	vim.cmd.colorscheme("nord")
	pick = require("mini.pick")
	pick.setup()
	local current_bg = vim.api.nvim_get_hl(0, { name = "MiniPickMatchCurrent", link = false }).bg
	local preview_bg = vim.api.nvim_get_hl(0, { name = "MiniPickPreviewLine", link = false }).bg
	local normal_bg = vim.api.nvim_get_hl(0, { name = "MiniPickNormal", link = false }).bg
	assert(current_bg and normal_bg and current_bg ~= normal_bg, "Selected picker row blends into the floating window")
	assert(preview_bg and preview_bg ~= normal_bg, "Preview highlight line blends into the floating window")
	require("mini.extra").setup()
	vim.g.mapleader = " "
	vim.cmd.source(config .. "/lua/liu/config/keymaps.vim")
	require("liu.config.options")
	require("liu.config.autocmds")
	require("liu.diagnostics")
	dofile(config .. "/after/plugin/mini_pick.lua")
	assert(vim.fn.maparg(" sO", "n") == "", "<leader>sO should not be mapped")
	assert(vim.fn.maparg(" ss", "n") == "", "<leader>ss should not be mapped")
	assert(vim.fn.maparg(" sd", "n") == "", "<leader>sd should not be mapped")
	assert(vim.fn.maparg(" sw", "n") == "", "<leader>sw should not be mapped")
	assert(pick.registry.liu_registers == nil and pick.registry.liu_recent == nil, "No custom liu_* registry entries")
	assert(
		vim.fn.maparg("\\C", "n"):lower() == "ms:<c-u>grep  | cw<left><left><left><left><left>",
		"\\C should prefill :grep  | cw"
	)
	history = assert(_G._picker_history, "_G._picker_history was not registered")

	project = root .. "/project"
	source = project .. "/source.txt"
	target = project .. "/target.txt"
	outside = root .. "/outside.txt"
	vim.fn.writefile({ "needle" }, source)
	vim.fn.writefile({ "needle_suffix", "needle", "other" }, target)
	vim.fn.writefile({ "needle" }, outside)
	vim.cmd.cd(project)
end, debug.traceback)
if not setup_ok then
	return fail(setup_err)
end

local function interact(open, actions)
	local index = 1
	local runner = type(open) == "string" and coroutine.running() or nil
	local deadline = vim.uv.now() + 4000
	local function tick()
		local ok, err = pcall(function()
			local action = actions[index]
			if not action and not pick.is_picker_active() then
				local resumed, resume_err = coroutine.resume(runner)
				assert(resumed, resume_err)
				return
			end
			if action and action[1]() then
				index = index + 1
				vim.api.nvim_input(action[2])
			end
			assert(
				vim.uv.now() < deadline,
				"Timed out during " .. (runner and open or "picker") .. ": " .. (action and action[2] or "close")
			)
			if actions[index] or runner then
				vim.defer_fn(tick, 15)
			end
		end)
		if not ok then
			fail(err)
		end
	end
	vim.defer_fn(tick, 15)
	if runner then
		vim.api.nvim_input(open)
		coroutine.yield()
	else
		open()
	end
	assert(index == #actions + 1, "Picker stopped before all keys were delivered")
end

local function current_matches(text)
	return function()
		local item = (pick.get_picker_matches() or {}).current
		return item and vim.inspect(item):find(text, 1, true)
	end
end

local function grep(id)
	return function()
		pick.builtin.grep_live({ tool = "rg" }, history(id, { source = { cwd = project } }))
	end
end

local function current_query(query)
	return table.concat(pick.get_picker_query() or {}) == query
end

local function caret_at(column)
	return function()
		return pick.get_picker_state().caret == column
	end
end

local function items_ready()
	return pick.get_picker_items() ~= nil
end

local function assert_target(line)
	assert(vim.fn.expand("%:p") == target and (not line or vim.fn.line(".") == line))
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
		"+luafile xdg_config/nvim/tests/mini-pick.lua",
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
		interact(grep("first"), {
			{ items_ready, "<C-k>" },
			{
				function()
					return current_query("other") and current_matches("other")()
				end,
				"<C-u>from_b",
			},
			{
				function()
					return current_query("from_b")
				end,
				"<Esc>",
			},
		})
		return
	elseif test_mode == "verify_merge" then
		interact(grep("first"), {
			{ items_ready, "<C-k>" },
			{
				function()
					return current_query("from_b")
				end,
				"<C-k>",
			},
			{
				function()
					return current_query("other") and current_matches("other")()
				end,
				"<C-k>",
			},
			{
				function()
					return current_query("needle") and current_matches("needle")()
				end,
				"<Esc>",
			},
		})
		return
	elseif test_mode == "corrupt_read" then
		local notifications = {}
		local orig_notify = vim.notify
		vim.notify = function(msg, level)
			notifications[#notifications + 1] = { msg = msg, level = level }
		end
		interact(grep("corrupt"), {
			{ items_ready, "<C-k>" },
			{
				function()
					return current_query("needle") and current_matches("needle")()
				end,
				"<Esc>",
			},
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
		interact(grep("unwritable"), {
			{ items_ready, "needle" },
			{ current_matches("needle"), "<Esc>" },
		})
		assert(vim.wait(200, function()
			return #notifications > 0
		end), "Expected write failure warning")
		assert(notifications[1].level == vim.log.levels.WARN)
		-- Query must still be recallable in-process even when persisting fails.
		interact(grep("unwritable"), {
			{ items_ready, "<C-k>" },
			{
				function()
					return current_query("needle") and current_matches("needle")()
				end,
				"<Esc>",
			},
		})
		vim.notify = orig_notify
		return
	end

	vim.cmd.edit(source)
	vim.api.nvim_feedkeys(vim.keycode("\\c-wF -- <C-r><C-w><CR>"), "mx", false)
	assert(
		vim.bo.buftype == "quickfix" and (vim.fn.getwininfo(vim.api.nvim_get_current_win())[1] or {}).loclist == 0,
		"\\c should open quickfix window via | cw"
	)
	local buf_qf = vim.fn.getqflist()
	assert(#buf_qf == 1 and vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf_qf[1].bufnr), ":p") == source)
	vim.cmd.cclose()

	vim.api.nvim_feedkeys(vim.keycode("\\C-wF -- <C-r><C-w><CR>"), "mx", false)
	assert(vim.bo.buftype == "quickfix", "\\C should open quickfix window via | cw")
	local qf_info = vim.fn.getqflist({ title = 1, items = 1 })
	assert(
		qf_info.title:find("rg --vimgrep", 1, true) and qf_info.title:find("-wF -- needle", 1, true),
		"Unexpected grep title: " .. tostring(qf_info.title)
	)
	local qf = qf_info.items
	assert(#qf == 2, "Expected 2 literal whole-word matches, got " .. #qf)
	for _, entry in ipairs(qf) do
		assert(not entry.text:find("needle_suffix", 1, true))
		assert(entry.col > 0, "Expected column number from rg --vimgrep")
	end
	local target_idx
	for i, entry in ipairs(qf) do
		if vim.fn.fnamemodify(vim.api.nvim_buf_get_name(entry.bufnr), ":p") == target then
			target_idx = i
		end
	end
	assert(target_idx, "target.txt missing from \\C quickfix list")
	vim.cmd("cc " .. target_idx)
	vim.cmd.cclose()
	assert(vim.fn.expand("%:p") == target and vim.fn.line(".") == 2)

	vim.v.oldfiles = { outside, target }
	interact(" so", {
		{
			function()
				local items = pick.get_picker_items() or {}
				return #items == 1 and current_matches("target.txt")()
			end,
			"<CR>",
		},
	})
	assert(vim.fn.expand("%:p") == target)

	vim.cmd.enew()
	vim.api.nvim_set_current_line("AB")
	vim.fn.setreg("a", "PASTE", "v")
	interact(" sr", {
		{
			function()
				return pick.get_picker_items() ~= nil
			end,
			"PASTE",
		},
		{ current_matches('regname = "a"'), "<C-a>" },
		{ caret_at(1), "<C-e>" },
		{ caret_at(6), "<CR>" },
	})
	assert(vim.wait(200, function()
		return vim.api.nvim_get_current_line() == "PASTEAB"
	end), "Expected extra.pickers.registers charwise paste: " .. vim.api.nvim_get_current_line())

	-- Linewise register pastes on its own line via extra.pickers.registers.
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "hello world" })
	vim.api.nvim_win_set_cursor(0, { 1, 6 })
	vim.fn.setreg("l", "LINEWISE_VALUE\n", "V")
	interact(" sr", {
		{ items_ready, "LINEWISE_VALUE" },
		{ current_matches('regname = "l"'), "<CR>" },
	})
	assert(vim.wait(200, function()
		return vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "LINEWISE_VALUE", "hello world" })
	end), "Expected extra.pickers.registers linewise paste")
	vim.bo.modified = false

	interact(" sf", { { items_ready, "target" }, { current_matches("target.txt"), "<CR>" } })
	assert_target()

	interact(" sf", {
		{ items_ready, "target.txt:" },
		{
			function()
				return current_query("target.txt:") and current_matches("target.txt")()
			end,
			"2",
		},
		{
			function()
				return current_query("target.txt:2") and current_matches("target.txt")()
			end,
			"<CR>",
		},
	})
	assert_target(2)

	vim.cmd.edit(source)
	vim.fn.setreg("a", "target.txt:3")
	interact(" sf", { { items_ready, "<C-r>a" }, { current_matches("target.txt"), "<CR>" } })
	assert_target(3)

	vim.cmd.edit(source)
	interact(" sf", {
		{ items_ready, "<C-k>" },
		{
			function()
				return current_query("target.txt:3") and current_matches("target.txt")()
			end,
			"<CR>",
		},
	})
	assert_target(3)

	vim.api.nvim_buf_set_mark(0, "a", 3, 0, {})
	interact(" sm", { { items_ready, "a" }, { current_matches("a │"), "<CR>" } })
	assert_target(3)
	vim.cmd.edit(source)
	interact(" sb", { { items_ready, "target" }, { current_matches("target.txt"), "<CR>" } })
	assert_target()
	interact(" sh", { { items_ready, "mini.pick" }, { current_matches("mini.pick"), "<CR>" } })
	assert(vim.wait(500, function()
		return vim.bo.buftype == "help"
	end))
	vim.cmd.helpclose()
	interact(" sg", { { items_ready, "other" }, { current_matches("other"), "<CR>" } })
	assert_target(3)

	-- <M-a> + <M-CR> sends all picker matches into quickfix list.
	vim.fn.setqflist({}, "r")
	interact(" sg", {
		{ items_ready, "needle" },
		{
			function()
				return #((pick.get_picker_matches() or {}).all or {}) >= 2
			end,
			"<M-a>",
		},
		{
			function()
				local m = pick.get_picker_matches() or {}
				return m.marked and m.all and #m.marked == #m.all
			end,
			"<M-CR>",
		},
	})
	assert(vim.wait(500, function()
		return vim.bo.buftype == "quickfix" and #vim.fn.getqflist() >= 2
	end), "<M-a><M-CR> should send all matches to quickfix")
	vim.cmd.cclose()

	local ns = vim.api.nvim_create_namespace("test/mini-picker")
	local target_buf = vim.fn.bufnr(target)
	vim.diagnostic.set(ns, target_buf, { { lnum = 1, col = 0, message = "target diagnostic" } })
	vim.diagnostic.set(ns, vim.fn.bufnr(source), { { lnum = 0, col = 0, message = "source diagnostic" } })
	local diag_notes = {}
	local saved_notify = vim.notify
	vim.notify = function(msg, level)
		diag_notes[#diag_notes + 1] = { msg = msg, level = level }
	end
	vim.api.nvim_feedkeys("\\d", "mx", false)
	assert(#diag_notes == 0, "Non-empty \\d must not notify 'No diagnostics'")
	assert(vim.bo.buftype == "quickfix" and (vim.fn.getwininfo(vim.api.nvim_get_current_win())[1] or {}).loclist == 0)
	local buf_diag = vim.fn.getqflist({ title = 1, items = 1 })
	assert(buf_diag.title == "Buffer Diagnostics")
	assert(#buf_diag.items == 1 and buf_diag.items[1].text:find("target diagnostic", 1, true))
	vim.cmd.cfirst()
	vim.cmd.cclose()
	assert_target(2)

	vim.api.nvim_feedkeys("\\D", "mx", false)
	assert(#diag_notes == 0, "Non-empty \\D must not notify 'No diagnostics'")
	assert(vim.bo.buftype == "quickfix" and (vim.fn.getwininfo(vim.api.nvim_get_current_win())[1] or {}).loclist == 0)
	local all_qf = vim.fn.getqflist()
	assert(#all_qf == 2)
	local source_idx
	for i, entry in ipairs(all_qf) do
		if entry.text:find("source diagnostic", 1, true) then
			source_idx = i
		end
	end
	assert(source_idx)
	vim.cmd("cc " .. source_idx)
	vim.cmd.cclose()
	assert(vim.fn.expand("%:p") == source and vim.fn.line(".") == 1)

	-- Empty diagnostics notifies cleanly without overwriting the active quickfix list.
	local prev_qf = vim.fn.getqflist({ id = 0, size = 0 })
	vim.diagnostic.reset(ns)
	vim.api.nvim_feedkeys("\\d", "mx", false)
	vim.notify = saved_notify
	assert(#diag_notes == 1 and diag_notes[1].msg == "No diagnostics")
	assert(vim.fn.getqflist({ id = 0 }).id == prev_qf.id and vim.fn.getqflist({ size = 0 }).size == prev_qf.size)

	local item = {}
	for _, key in ipairs({ "<CR>", "<Esc>" }) do
		local calls = 0
		interact(function()
			vim.ui.select({ item }, {
				format_item = function()
					return "one item"
				end,
			}, function(...)
				local selection, index = ...
				assert(select("#", ...) == 2)
				if key == "<CR>" then
					assert(selection == item and index == 1)
				else
					assert(selection == nil and index == nil)
				end
				calls = calls + 1
			end)
		end, { { current_matches("one item"), key } })
		assert(calls == 1)
	end
	-- vim.ui.select must accept nil opts per Neovim contract.
	local nil_opts_choice
	interact(function()
		vim.ui.select({ "plain item" }, nil, function(choice, index)
			assert(choice == "plain item" and index == 1)
			nil_opts_choice = choice
		end)
	end, { { current_matches("plain item"), "<CR>" } })
	assert(nil_opts_choice == "plain item")

	interact(grep("first"), {
		{ pick.is_picker_active, "needle" },
		{ current_matches("needle"), "<Esc>" },
	})
	interact(grep("second"), {
		{ pick.is_picker_active, "other" },
		{ current_matches("other"), "<C-k>Z" },
		{
			function()
				return current_query("otherZ")
			end,
			"<Esc>",
		},
	})
	-- Verify boundary no-op and edited draft preservation after returning to draft.
	local tick_before_noop
	interact(grep("first"), {
		{ pick.is_picker_active, "oth" },
		{
			function()
				return current_query("oth")
			end,
			"<C-a>",
		},
		{
			function()
				if caret_at(1)() then
					tick_before_noop = pick.get_querytick()
					return true
				end
			end,
			"<C-j><Right>",
		},
		{
			function()
				return current_query("oth") and caret_at(2)() and pick.get_querytick() == tick_before_noop
			end,
			"<C-k>",
		},
		{
			function()
				return current_query("needle")
			end,
			"<C-a>",
		},
		{
			function()
				if caret_at(1)() then
					tick_before_noop = pick.get_querytick()
					return true
				end
			end,
			"<C-k><Right>",
		},
		{
			function()
				return current_query("needle") and caret_at(2)() and pick.get_querytick() == tick_before_noop
			end,
			"<C-j>",
		},
		{
			function()
				return current_query("oth")
			end,
			"er",
		},
		{
			function()
				return current_query("other") and current_matches("other")()
			end,
			"<C-k>",
		},
		{
			function()
				return current_query("needle") and current_matches("needle")()
			end,
			"<C-j>",
		},
		{
			function()
				return current_query("other") and current_matches("other")()
			end,
			"<C-a>",
		},
		{ caret_at(1), "<C-f>" },
		{ caret_at(2), "<C-b>" },
		{ caret_at(1), "<C-e>" },
		{
			function()
				return caret_at(6)() and pick.get_picker_opts().source.name:find("regex", 1, true)
			end,
			"<Home>",
		},
		{ caret_at(1), "<End>" },
		{ caret_at(6), "<M-e>" },
		{
			function()
				return pick.get_picker_opts().source.name:find("plain", 1, true)
					and current_query("other")
					and current_matches("other")()
			end,
			"<CR>",
		},
	})
	assert_target(3)
	local saved_state = vim.env.XDG_STATE_HOME
	-- Process B reads Process A's history and appends its own record; Process C reads the merged result.
	run_child({ LIU_PICKER_TEST_RELOAD_STATE = saved_state, LIU_PICKER_TEST_MODE = "append" })
	run_child({ LIU_PICKER_TEST_RELOAD_STATE = saved_state, LIU_PICKER_TEST_MODE = "verify_merge" })

	-- Corrupt JSONL records warn and still load valid entries.
	local corrupt_state = root .. "/corrupt_state"
	local corrupt_dir = corrupt_state .. "/nvim/liu/picker-history"
	vim.fn.mkdir(corrupt_dir, "p")
	vim.fn.writefile({ "not json", '["n","e","e","d","l","e"]', "{}" }, corrupt_dir .. "/corrupt.jsonl")
	run_child({ LIU_PICKER_TEST_RELOAD_STATE = corrupt_state, LIU_PICKER_TEST_MODE = "corrupt_read" })

	-- Write failure warns and still preserves in-process recall.
	local blocked_state = root .. "/blocked_state"
	vim.fn.mkdir(blocked_state .. "/nvim/liu", "p")
	vim.fn.writefile({ "blocker" }, blocked_state .. "/nvim/liu/picker-history")
	run_child({ LIU_PICKER_TEST_RELOAD_STATE = blocked_state, LIU_PICKER_TEST_MODE = "write_error" })
end

vim.defer_fn(function()
	local runner = coroutine.create(function()
		local ok, err = xpcall(run, debug.traceback)
		if not ok then
			fail(err)
		end
		print("Mini picker mappings, select callbacks, and persistent history passed")
		vim.cmd("qa!")
	end)
	local ok, err = coroutine.resume(runner)
	if not ok then
		fail(err)
	end
end, 50)
