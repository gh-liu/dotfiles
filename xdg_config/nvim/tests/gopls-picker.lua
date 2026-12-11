-- From the repository root: nvim --headless -u NONE -i NONE -n '+luafile xdg_config/nvim/tests/gopls-picker.lua'
local function fail(err)
	io.stderr:write(tostring(err) .. "\n")
	io.stderr:flush()
	vim.cmd.cquit()
end

local pick, original, buf, win, client
local setup_ok, setup_err = xpcall(function()
	local config = vim.fn.fnamemodify("xdg_config/nvim", ":p")
	local root = vim.fn.tempname()
	vim.fn.mkdir(root, "p")
	root = assert(vim.uv.fs_realpath(root))
	vim.env.XDG_STATE_HOME = root .. "/state"
	vim.env.GOPROXY, vim.env.GOSUMDB, vim.env.GOTOOLCHAIN = "off", "off", "local"
	local plugin = vim.fn.globpath(vim.fn.stdpath("data") .. "/site/pack", "*/opt/mini.nvim", false, true)[1]
	assert(plugin, "Install mini.nvim before running this test")
	assert(vim.fn.executable("gopls") == 1, "Install gopls before running this test")
	vim.opt.runtimepath:prepend(config)
	vim.opt.runtimepath:append(plugin)
	pick = require("mini.pick")
	pick.setup()
	require("mini.extra").setup()
	vim.g.mapleader = " "
	local orig_enable = vim.lsp.enable
	vim.lsp.enable = function() end
	require("liu.lsp")
	vim.lsp.enable = orig_enable
	dofile(config .. "/after/plugin/mini_pick.lua")

	local file = root .. "/main.go"
	vim.fn.writefile({ "module example.com/minigri", "", "go 1.25" }, root .. "/go.mod")
	original = {
		"package minigri",
		"",
		"type UniqueGreeter interface { Greet() string }",
		"",
		"type Greeter struct{}",
		"",
		"type AlternateGreeter interface { Alternate() }",
		"",
		"func StandaloneSymbol() {}",
	}
	vim.fn.writefile(original, file)
	vim.cmd.cd(root)
	vim.cmd.edit(file)
	buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
	vim.treesitter.start(buf, "go")
	local cfg = dofile(config .. "/after/lsp/gopls.lua")
	client = assert(vim.lsp.get_client_by_id(assert(vim.lsp.start(vim.tbl_extend("force", cfg, {
		name = "gopls-picker-test",
		cmd = { "gopls" },
		root_dir = root,
	})))))
end, debug.traceback)
if not setup_ok then
	return fail(setup_err)
end

local function await(predicate, next_step, label)
	local deadline = vim.uv.now() + 7000
	local function tick()
		local ok, err = xpcall(function()
			if predicate() then
				return next_step()
			end
			assert(
				vim.uv.now() < deadline,
				"Timeout: " .. label .. "; items = " .. vim.inspect(pick.get_picker_items()) .. "; qf = " .. vim.inspect(vim.fn.getqflist())
			)
			vim.defer_fn(tick, 15)
		end, debug.traceback)
		if not ok then
			fail(err)
		end
	end
	vim.defer_fn(tick, 15)
end

local function active_items()
	return pick.is_picker_active() and pick.get_picker_items() ~= nil
end

local function closed()
	return not pick.is_picker_active()
end

local function check_symbols_qf(next_step)
	-- Wait until gopls finishes indexing the temporary module before triggering grs.
	local indexed = false
	local function probe()
		client:request("workspace/symbol", { query = "AlternateGreeter" }, function(_, result)
			if result and #result > 0 then
				indexed = true
			end
		end, buf)
	end
	probe()
	await(function()
		if not indexed then
			probe()
		end
		return indexed
	end, function()
		-- `grs` (no count) opens current-buffer document symbols in loclist without touching quickfix.
		vim.api.nvim_win_set_cursor(win, { 1, 0 })
		vim.fn.setqflist({}, " ", { title = "review", items = { { filename = vim.api.nvim_buf_get_name(buf), lnum = 1, text = "keep" } } })
		local review_qf = vim.fn.getqflist({ id = 0, idx = 0 })
		vim.api.nvim_input("grs")
		await(function()
			local loc = vim.fn.getloclist(win)
			return vim.bo.buftype == "quickfix"
				and (vim.fn.getwininfo(vim.api.nvim_get_current_win())[1] or {}).loclist == 1
				and #loc >= 3
		end, function()
			assert(vim.deep_equal(vim.fn.getqflist({ id = 0, idx = 0 }), review_qf), "grs must not clobber quickfix")
			vim.cmd.lclose()
			assert(vim.api.nvim_get_current_win() == win)
			-- `1grs` single match (`StandaloneSymbol` on line 9) jumps directly without opening or modifying qf.
			vim.api.nvim_win_set_cursor(win, { 1, 0 })
			vim.api.nvim_input("1grsStandaloneSymbol<CR>")
			await(function()
				return vim.api.nvim_get_current_buf() == buf and vim.fn.line(".") == 9
			end, function()
				assert(vim.bo.buftype ~= "quickfix", "Single workspace symbol should jump directly without opening qf")
				assert(vim.deep_equal(vim.fn.getqflist({ id = 0, idx = 0 }), review_qf), "Single 1grs match must not clobber quickfix")
				-- `1grs` multiple matches (`Greeter`) open botright quickfix.
				vim.api.nvim_win_set_cursor(win, { 1, 0 })
				vim.fn.setqflist({}, "r")
				vim.api.nvim_input("1grsGreeter<CR>")
				await(function()
					return vim.bo.buftype == "quickfix" and #vim.fn.getqflist() >= 2
				end, function()
					vim.cmd.cclose()
					assert(vim.api.nvim_get_current_win() == win)
					next_step()
				end, "multi workspace symbol opens quickfix")
			end, "single workspace symbol jumps")
		end, "document symbols quickfix opens")
	end, "gopls indexes workspace")
end

local held_reply
local empty_enum_requests = 0
local implementation_commands = 0
local request = client.request
function client:request(method, params, handler, bufnr)
	if method == "interactive/listEnum" and params.query == "" then
		empty_enum_requests = empty_enum_requests + 1
	elseif method == "interactive/listEnum" and params.query == "AlternateGreeter" then
		local original_handler = handler
		handler = function(err, result, ...)
			if
				err
				or not vim.tbl_contains(
					vim.tbl_map(function(entry)
						return entry.value
					end, result or {}),
					"example.com/minigri.AlternateGreeter"
				)
			then
				return fail("No alternate interface returned by gopls")
			end
			local context = { ... }
			held_reply = function()
				original_handler(err, result, unpack(context))
			end
		end
	elseif method == "workspace/executeCommand" and params.command == "gopls.implement_interface" then
		implementation_commands = implementation_commands + 1
	end
	return request(self, method, params, handler, bufnr)
end

local function verify_navigation(next_step)
	vim.api.nvim_input("Greeter")
	await(function()
		return #((pick.get_picker_matches() or {}).all or {}) >= 2
	end, function()
		local matches = pick.get_picker_matches()
		local top, second = matches.all[1], matches.all[2]
		assert(matches.current == top and top ~= second)
		local steps = { { "<Down>", second }, { "<Up>", top }, { "<C-n>", second }, { "<C-p>", top } }
		local function move(index)
			local step = steps[index]
			if not step then
				return next_step()
			end
			vim.api.nvim_input(step[1])
			await(function()
				return (pick.get_picker_matches() or {}).current == step[2]
			end, function()
				move(index + 1)
			end, "grI selection moves with " .. step[1])
		end
		move(1)
	end, "grI lists multiple candidates")
end

local function run_grI(key, next_step)
	vim.api.nvim_win_set_cursor(win, { 5, 5 })
	local function test_queries()
		vim.api.nvim_input("<C-u>AlternateGreeter")
		await(function()
			return held_reply ~= nil
		end, function()
			vim.api.nvim_input("<C-u>UniqueGreeter")
			await(function()
				return (pick.get_picker_matches() or {}).current == "example.com/minigri.UniqueGreeter"
			end, function()
				local reply = held_reply
				held_reply = nil
				reply()
				vim.schedule(function()
					if (pick.get_picker_matches() or {}).current ~= "example.com/minigri.UniqueGreeter" then
						return fail("Stale gopls response replaced the current candidate")
					end
					vim.api.nvim_input(key)
					await(closed, next_step, "grI closes")
				end)
			end, "current gopls interface result")
		end, "hold stale gopls response")
	end
	await(active_items, function()
		assert(empty_enum_requests == 1, "Expected 1 initial listEnum request, got " .. empty_enum_requests)
		if key == "<Esc>" then
			verify_navigation(test_queries)
		else
			test_queries()
		end
	end, "grI opens")
	empty_enum_requests = 0
	vim.api.nvim_input("grI")
end

await(function()
	return client.initialized
		and client.attached_buffers[buf]
		and vim.fn.maparg("grI", "n") ~= ""
		and vim.fn.maparg("grs", "n") ~= ""
end, function()
	check_symbols_qf(function()
		run_grI("<Esc>", function()
			assert(implementation_commands == 0 and vim.api.nvim_get_current_win() == win)
			assert(vim.deep_equal(original, vim.api.nvim_buf_get_lines(buf, 0, -1, false)))
			run_grI("<CR>", function()
				await(function()
					local content = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
					return content:match("func %(%w+ %*Greeter%) Greet%(") ~= nil
				end, function()
					assert(implementation_commands == 1 and vim.api.nvim_get_current_win() == win)
					print("Native grs workspace symbols and real gopls grI passed")
					vim.cmd("qa!")
				end, "gopls applies interface implementation")
			end)
		end)
	end)
end, "gopls attaches")
