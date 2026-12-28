local api = vim.api

local function fail(msg)
	io.stderr:write(msg .. "\n")
	vim.cmd("cq!")
end

local function run()
	local script_dir = vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))
	local nvim_dir = vim.fs.dirname(script_dir)
	dofile(vim.fs.joinpath(nvim_dir, "after/plugin/qfsave.lua"))

	local tmpdir = vim.fn.tempname()
	vim.fn.mkdir(tmpdir, "p")
	tmpdir = vim.uv.fs_realpath(tmpdir) or tmpdir

	local f1 = vim.fs.joinpath(tmpdir, "main.lua")
	local f2 = vim.fs.joinpath(tmpdir, "with space.lua")
	local f3 = vim.fs.joinpath(tmpdir, "empty_msg.lua")
	vim.fn.writefile({ "line1", "local x = 1", "line3" }, f1)
	vim.fn.writefile({ "中文内容", "col test line" }, f2)
	vim.fn.writefile({ "a", "b", "c", "d", "e", "f", "g", "1234567890" }, f3)

	local messages = {}
	local orig_notify = vim.notify
	vim.notify = function(msg, level)
		messages[#messages + 1] = { msg = msg, level = level }
	end

	local ok, err = pcall(function()
		-- 1. Empty quickfix list refuses to write.
		local empty_out = vim.fs.joinpath(tmpdir, "empty.qf")
		vim.fn.setqflist({}, "r")
		vim.cmd("Csave " .. vim.fn.fnameescape(empty_out))
		assert(vim.fn.filereadable(empty_out) == 0, "Empty list must not create output file")
		assert(messages[#messages].level == vim.log.levels.ERROR, "Empty list must notify ERROR")

		-- 2. Full round-trip via :Csave -> :cfile (spaces, Chinese, multiline, empty text, lnum=0/col=0, colons, URI, skipped invalid).
		local uri = "fugitive:///tmp/repo/.git//deadbeef/file.lua"
		local uri_buf = vim.fn.bufadd(uri)
		vim.fn.setqflist({}, " ", {
			items = {
				{ filename = f1, lnum = 2, col = 7, text = "normal: colon: 中文" },
				{ filename = f2, lnum = 2, col = 0, text = "23:leading number\nsecond line" },
				{ filename = f3, lnum = 8, col = 4, text = "" },
				{ filename = f1, lnum = 0, col = 0, text = "zero pos" },
				{ bufnr = uri_buf, lnum = 5, col = 2, text = "from uri" },
				{ text = "plain note without file" },
			},
		})
		local out1 = vim.fs.joinpath(tmpdir, "saved list.qf")
		vim.cmd("Csave " .. vim.fn.fnameescape(out1))
		assert(vim.fn.filereadable(out1) == 1, "Csave must write target file")
		assert(messages[#messages].level == vim.log.levels.INFO, "Csave must notify INFO on success")
		assert(messages[#messages].msg:find("skipped 1", 1, true) ~= nil, "Csave must report skipped count")

		-- Overwrite without ! must fail and preserve existing contents.
		local before_lines = vim.fn.readfile(out1)
		vim.fn.setqflist({}, " ", { items = { { filename = f1, lnum = 1, col = 1, text = "new" } } })
		vim.cmd("Csave " .. vim.fn.fnameescape(out1))
		assert(messages[#messages].level == vim.log.levels.ERROR, "Csave without ! must refuse overwrite")
		assert(messages[#messages].msg:find("File exists", 1, true) ~= nil, "Expected File exists error")
		assert(vim.deep_equal(vim.fn.readfile(out1), before_lines), "Failed Csave must not modify existing file")

		-- Load saved file via native :cfile from a different cwd to confirm absolute paths work.
		local other_dir = vim.fs.joinpath(tmpdir, "other_cwd")
		vim.fn.mkdir(other_dir, "p")
		local prev_cwd = vim.fn.getcwd()
		vim.cmd.cd(other_dir)
		vim.fn.setqflist({}, "r")
		vim.cmd("silent cfile " .. vim.fn.fnameescape(out1))
		vim.cmd.cd(prev_cwd)

		local loaded = vim.fn.getqflist()
		assert(#loaded == 5, "Expected 5 loaded entries, got " .. #loaded)
		assert(api.nvim_buf_get_name(loaded[1].bufnr) == f1 and loaded[1].lnum == 2 and loaded[1].col == 7, "Entry 1 mismatch")
		assert(loaded[1].text == "normal: colon: 中文", "Entry 1 text mismatch: " .. loaded[1].text)
		assert(api.nvim_buf_get_name(loaded[2].bufnr) == f2 and loaded[2].lnum == 2 and loaded[2].col == 0, "Entry 2 mismatch")
		assert(loaded[2].text == "23:leading number second line", "Entry 2 text mismatch: " .. loaded[2].text)
		assert(api.nvim_buf_get_name(loaded[3].bufnr) == f3 and loaded[3].lnum == 8 and loaded[3].col == 4, "Entry 3 empty text must preserve col")
		assert(api.nvim_buf_get_name(loaded[4].bufnr) == f1 and loaded[4].lnum == 0 and loaded[4].col == 0, "Entry 4 zero pos must stay 0:0")
		assert(api.nvim_buf_get_name(loaded[5].bufnr) == uri and loaded[5].lnum == 5 and loaded[5].col == 2, "Entry 5 URI mismatch")

		-- 3. :Csave! overwrites existing file.
		vim.fn.setqflist({}, " ", { items = { { filename = f1, lnum = 3, col = 1, text = "overwritten" } } })
		vim.cmd("Csave! " .. vim.fn.fnameescape(out1))
		assert(messages[#messages].level == vim.log.levels.INFO, "Csave! must succeed")
		assert(#vim.fn.readfile(out1) == 1, "Csave! must overwrite previous contents")

		-- 4. Round-trip ambiguity check rejects entries that default errorformat misparses.
		local bad_out = vim.fs.joinpath(tmpdir, "ambiguous.qf")
		vim.fn.setqflist({}, " ", {
			items = { { filename = f1, lnum = 2, col = 4, text = 'say "a.lua", line 42: unexpected' } },
		})
		vim.cmd("Csave " .. vim.fn.fnameescape(bad_out))
		assert(vim.fn.filereadable(bad_out) == 0, "Ambiguous errorformat entry must not be written")
		assert(messages[#messages].level == vim.log.levels.ERROR, "Ambiguous entry must notify ERROR")
		assert(messages[#messages].msg:find("Round-trip check failed", 1, true) ~= nil, "Expected round-trip error message")

		-- 5. :Lsave from editing window and from loclist window -> :lfile round-trip.
		vim.cmd.edit(f1)
		local win = api.nvim_get_current_win()
		vim.fn.setloclist(win, {}, " ", {
			items = {
				{ filename = f1, lnum = 1, col = 1, text = "loc1" },
				{ filename = f2, lnum = 2, col = 5, text = "loc2" },
			},
		})
		local loc_out = vim.fs.joinpath(tmpdir, "loc.qf")
		vim.cmd("Lsave " .. vim.fn.fnameescape(loc_out))
		assert(vim.fn.filereadable(loc_out) == 1, "Lsave from edit window must write file")

		vim.cmd("lopen")
		vim.cmd("Lsave! " .. vim.fn.fnameescape(loc_out))
		assert(messages[#messages].level == vim.log.levels.INFO, "Lsave! from loclist window must succeed")
		vim.cmd.lclose()

		vim.fn.setloclist(win, {}, "r")
		vim.cmd("silent lfile " .. vim.fn.fnameescape(loc_out))
		local loc_loaded = vim.fn.getloclist(win)
		assert(#loc_loaded == 2 and loc_loaded[2].lnum == 2 and loc_loaded[2].col == 5, "lfile round-trip mismatch")
	end)

	vim.notify = orig_notify
	vim.fn.delete(tmpdir, "rf")
	if not ok then
		fail(err)
	end
	print("qfsave Csave/Lsave and :cfile/:lfile round-trip passed")
	vim.cmd("qa!")
end

local ok, err = xpcall(run, debug.traceback)
if not ok then
	fail(err)
end
