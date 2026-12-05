-- Run inside Rex: nvim --clean -l xdg_config/nvim/tests/dispatch_rex.lua
-- Requires vim-dispatch installed in Neovim's standard package directory.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.runtimepath:prepend(root)
vim.opt.packpath:prepend(vim.fn.stdpath("data") .. "/site")
vim.cmd.packadd("vim-dispatch")
vim.cmd.runtime("plugin/dispatch.vim")
vim.g.dispatch_handlers = { "rex", "job", "terminal" }
vim.o.shell = "/bin/sh"
vim.o.makeprg = "env"
vim.o.errorformat = "%f:%l:%c:%m"

assert(vim.env.REX_BLOCK and vim.fn.executable("rex") == 1, "Run this test inside Rex")
local anchor = vim.env.REX_BLOCK
local directory = vim.fn.tempname() .. " space's"
vim.fn.mkdir(directory, "p")
directory = assert(vim.uv.fs_realpath(directory))
local blocks = {}
local old_path = vim.env.PATH
local real_rex = vim.fn.exepath("rex")
local shim_dir = directory .. "/bin"
local launcher_log = directory .. "/launcher-path"
vim.fn.mkdir(shim_dir, "p")
vim.fn.writefile({
	"#!/bin/sh",
	[[if [ "${2:-}" = run ]; then]],
	[[  for arg in "$@"; do]],
	[[    case "$arg" in DISPATCH_REX_TEST=*) echo 'Environment leaked into Rex argv' >&2; exit 1;; esac]],
	[[    launcher=$arg]],
	[[  done]],
	[[  printf '%s\n' "$launcher" > ]] .. vim.fn.shellescape(launcher_log),
	[[  case "${DISPATCH_REX_JSON:-}" in]],
	"    mixed) printf '%s\\n' 'Rex diagnostic';;",
	"    malformed) "
		.. vim.fn.shellescape(real_rex)
		.. [[ "$@" >/dev/null || exit $?; printf '%s\n' 'not JSON'; exit 0;;]],
	"  esac",
	"fi",
	"exec " .. vim.fn.shellescape(real_rex) .. [[ "$@"]],
}, shim_dir .. "/rex")
vim.fn.setfperm(shim_dir .. "/rex", "rwx------")
vim.env.PATH = shim_dir .. ":" .. old_path
local function rex(args)
	local result = vim.system(vim.list_extend({ "rex", "--autostart=false" }, args), { text = true }):wait()
	assert(result.code == 0, result.stderr)
	return result.stdout
end
local function focused_block()
	local view = vim.json.decode(rex({ "window", "ls", "--json" }))
	for _, window in ipairs(view.windows) do
		if window.window_id == view.active_window_id then
			return window.focused_block_id
		end
	end
end
local function wait_for(predicate)
	assert(vim.wait(10000, predicate, 20), "Timed out waiting for dispatch")
end
local function request()
	local value = vim.fn["dispatch#request"]()
	assert(value.handler == "rex", vim.inspect(value))
	blocks[#blocks + 1] = value.rex_block
	return value
end
local function complete(value)
	wait_for(function()
		return vim.fn["dispatch#completed"](value.id) == 1
	end)
	return vim.fn.readfile(value.file .. ".complete")[1]
end

local ok, err = xpcall(function()
	rex({ "focus", anchor })
	vim.cmd.cd(vim.fn.fnameescape(directory))
	vim.env.DISPATCH_REX_TEST = "quoted ' value $HOME"
	local command = "printf 'sample.c:7:3:%s\\n' \"$DISPATCH_REX_TEST\"; "
		.. "printf 'sample.c:9:2:stderr\\n' >&2; pwd; printf '%s\\n' \"$REX_BLOCK\"; sh -c 'exit 7'"
	vim.cmd("Dispatch -- " .. command)
	local failed = request()
	assert(focused_block() == anchor, "Dispatch must preserve editor focus")
	assert(complete(failed) == "7")
	local launcher = vim.fn.readfile(launcher_log)[1]
	assert(vim.endswith(launcher, "/launch.sh"))
	assert(not vim.uv.fs_stat(vim.fs.dirname(launcher)), "Rex launcher directory should be removed after startup")
	local output = vim.fn.readfile(failed.file)
	assert(vim.tbl_contains(output, directory), vim.inspect(output))
	assert(vim.tbl_contains(output, failed.rex_block), "Child must receive its own Rex block ID")
	local errors = vim.tbl_filter(function(item)
		return item.valid == 1
	end, vim.fn.getqflist())
	assert(#errors == 2, vim.inspect(errors))
	assert(errors[1].lnum == 7 and errors[1].col == 3 and errors[1].text == vim.env.DISPATCH_REX_TEST)
	assert(errors[2].lnum == 9 and errors[2].text == "stderr")

	vim.cmd("Dispatch! -- printf 'success\\n'")
	assert(complete(request()) == "0")
	vim.g.dispatch_fifo_callback = 0
	vim.cmd("Dispatch! -- printf 'without callback\\n'; sh -c 'exit 4'")
	assert(complete(request()) == "4")

	vim.env.DISPATCH_REX_JSON = "mixed"
	vim.cmd("Dispatch! -- printf 'mixed response\\n'")
	local mixed = request()
	assert(mixed.rex_block:match("^block:"), "Diagnostic output hid valid Rex metadata")
	assert(complete(mixed) == "0")
	vim.env.DISPATCH_REX_JSON = "malformed"
	vim.cmd("Dispatch! -- printf 'malformed response\\n'")
	local malformed = vim.fn["dispatch#request"]()
	assert(malformed.handler == "rex" and malformed.rex_block == "")
	assert(complete(malformed) == "0", "Missing Rex metadata prevented dispatch completion")
	vim.env.DISPATCH_REX_JSON = nil

	local timers_before = vim.fn.timer_info()
	vim.cmd("Dispatch! -- sleep 30")
	local closed = request()
	assert(#vim.fn.timer_info() == #timers_before + 1, "Expected a polling timer")
	rex({ "block", "close", closed.rex_block })
	assert(complete(closed) == "-1", "Closing a Rex pane must complete the dispatch")
	assert(#vim.fn.timer_info() == #timers_before, "Closing a Rex pane must stop the polling timer")
	vim.g.dispatch_fifo_callback = 1

	vim.cmd("Dispatch! -- sleep 5")
	local aborted = request()
	local pid = vim.fn["dispatch#pid"](aborted)
	vim.cmd.AbortDispatch()
	assert(vim.fn["dispatch#request"]().aborted == 1)
	wait_for(function()
		return vim.uv.kill(pid, 0) == nil
	end)

	vim.cmd("Start! -wait=always printf 'interactive\\n'")
	local started = vim.g.dispatch_last_start
	assert(started.handler == "rex")
	blocks[#blocks + 1] = started.rex_block
	assert(focused_block() == anchor, "Start! must preserve editor focus")
	wait_for(function()
		return rex({ "capture", "-b", started.rex_block, "--trim" }):find("Press ENTER", 1, true) ~= nil
	end)
	vim.cmd("Start -wait=always printf 'interactive\\n'")
	assert(focused_block() == started.rex_block, "Start must reactivate the existing pane")
	rex({ "send", "-b", started.rex_block, "\n" })
	wait_for(function()
		return vim.fn.filereadable(started.file .. ".complete") == 1
	end)

	vim.env.REX_BLOCK = nil
	vim.cmd("Dispatch! -- printf 'fallback\\n'")
	local fallback = vim.fn["dispatch#request"]()
	assert(fallback.handler == "job")
	assert(complete(fallback) == "0")
end, debug.traceback)

vim.env.REX_BLOCK = anchor
vim.env.PATH = old_path
for _, block in ipairs(blocks) do
	vim.system({ "rex", "--autostart=false", "block", "close", block }):wait()
end
rex({ "focus", anchor })
vim.fn.delete(directory, "rf")
if not ok then
	error(err)
end
print("Rex dispatch integration tests passed")
