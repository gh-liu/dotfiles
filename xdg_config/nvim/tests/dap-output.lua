-- nvim --headless -u NONE -i NONE -n -l xdg_config/nvim/tests/dap-output.lua
local api, fn = vim.api, vim.fn
local root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
vim.opt.rtp:prepend(root)
vim.cmd.packadd("nvim-dap")

vim.cmd.source(root .. "/after/plugin/term.lua")
vim.cmd.source(root .. "/after/plugin/bufdel.vim")

local dap = require("dap")
dofile(root .. "/lua/liu/dap/init.lua")
local output = require("liu.dap.output")

local adapter_script = [[
import json, sys

seq = 1

def send(msg):
    global seq
    msg["seq"] = seq
    seq += 1
    raw = json.dumps(msg).encode("utf-8")
    sys.stdout.buffer.write(f"Content-Length: {len(raw)}\r\n\r\n".encode("ascii") + raw)
    sys.stdout.buffer.flush()

def read_msg():
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        if line in (b"\r\n", b"\n"):
            break
        k, _, v = line.decode("ascii").partition(":")
        headers[k.strip().lower()] = v.strip()
    length = int(headers.get("content-length", "0"))
    if length <= 0:
        return None
    return json.loads(sys.stdin.buffer.read(length).decode("utf-8"))

while True:
    req = read_msg()
    if req is None:
        break
    cmd = req.get("command")
    if cmd == "initialize":
        send({"type": "response", "request_seq": req["seq"], "success": True, "command": cmd, "body": {}})
        send({"type": "event", "event": "initialized"})
    elif cmd == "launch":
        send({"type": "response", "request_seq": req["seq"], "success": True, "command": cmd})
        for ev in req.get("arguments", {}).get("events", []):
            send({"type": "event", "event": "output", "body": ev})
        send({"type": "event", "event": "terminated"})
    elif cmd == "disconnect":
        send({"type": "response", "request_seq": req["seq"], "success": True, "command": cmd})
        break
    else:
        send({"type": "response", "request_seq": req["seq"], "success": True, "command": cmd, "body": {}})
]]

dap.adapters.fake_ansi = {
	type = "executable",
	command = "/usr/bin/python3",
	args = { "-u", "-c", adapter_script },
}

local function non_empty_lines(buf)
	local out = {}
	for _, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
		if line ~= "" then
			out[#out + 1] = line
		end
	end
	return out
end

local function find_repl_buf()
	for _, b in ipairs(api.nvim_list_bufs()) do
		if api.nvim_buf_is_valid(b) and vim.bo[b].filetype == "dap-repl" then
			return b
		end
	end
end

local function run_session(name, events)
	local terminated = false
	dap.listeners.after.event_terminated["test.dap.output"] = function()
		terminated = true
	end
	dap.run({
		type = "fake_ansi",
		request = "launch",
		name = name,
		events = events,
	})
	assert(
		vim.wait(5000, function()
			return terminated and dap.session() == nil
		end, 20),
		"DAP session did not terminate: " .. name
	)
	dap.listeners.after.event_terminated["test.dap.output"] = nil
	vim.wait(50)
end

-- 0. Opening :DapOutput before any session creates a deletable idle buffer.
vim.o.laststatus = 2
vim.wo.statusline = "keep-me"
local main_win = api.nvim_get_current_win()

vim.cmd.DapOutput()
local idle_buf = assert(output.buf(), "expected idle [dap-output] buffer")
local idle_win = assert(fn.win_findbuf(idle_buf)[1], "expected idle [dap-output] window")
api.nvim_set_current_win(idle_win)
vim.cmd.BufDelete()
assert(not api.nvim_buf_is_valid(idle_buf), ":BufDelete failed on idle [dap-output]")
api.nvim_set_current_win(main_win)
if #api.nvim_tabpage_list_wins(0) > 1 then
	api.nvim_win_close(idle_win, false)
end

-- 1. Real DAP session: route stdout/stderr to [dap-output], console to dap-repl, ignore telemetry.

run_session("run-1", {
	{ category = "stdout", output = "\27[32mPASS\27[0m plain\n" },
	{ category = "stderr", output = "progress 50%\rprogress 100%\r\n" },
	{ category = "console", output = "console-only-line\n" },
	{ category = "telemetry", output = "secret-telemetry\n" },
})

local out_buf = output.buf()
assert(out_buf and api.nvim_buf_is_valid(out_buf), "expected [dap-output] buffer")
assert(vim.bo[out_buf].buftype == "terminal", "expected terminal buftype")
assert(vim.bo[out_buf].filetype == "dap-output", "expected dap-output filetype")
assert(vim.bo[out_buf].scrollback == 100000, "expected scrollback=100000")
assert(vim.b[out_buf].terminal_job_id == nil, "read-only term must not have terminal_job_id")

local lines = non_empty_lines(out_buf)
assert(
	vim.deep_equal(lines, { "PASS plain", "progress 100%" }),
	"unexpected [dap-output] lines: " .. vim.inspect(lines)
)
for _, line in ipairs(lines) do
	assert(not line:find("\27", 1, true), "raw ANSI escape leaked into buffer: " .. line)
end

local repl_buf = find_repl_buf()
assert(repl_buf, "expected dap-repl buffer for console output")
local repl_text = table.concat(api.nvim_buf_get_lines(repl_buf, 0, -1, false), "\n")
assert(repl_text:find("console-only-line", 1, true), "console output missing from dap-repl: " .. repl_text)
assert(not repl_text:find("PASS", 1, true), "stdout leaked into dap-repl")
assert(not repl_text:find("progress", 1, true), "stderr leaked into dap-repl")
assert(not repl_text:find("secret-telemetry", 1, true), "telemetry leaked into dap-repl")

-- 2. :DapOutput opens without stealing focus, preserves term.lua chrome, and renders ANSI colors.
vim.cmd.DapOutput()
assert(api.nvim_get_current_win() == main_win, ":DapOutput stole focus")
local out_wins = fn.win_findbuf(out_buf)
assert(#out_wins == 1, "expected 1 [dap-output] window")
local out_win = out_wins[1]
assert(vim.o.laststatus == 2, "opening [dap-output] hid laststatus")
assert(vim.wo[out_win].number == false and vim.wo[out_win].signcolumn == "no", "window options not applied")

api.nvim_set_current_win(out_win)
assert(vim.o.laststatus == 2, "entering [dap-output] hid laststatus")
assert(vim.wo[out_win].statusline ~= " ", "entering [dap-output] blanked statusline")
assert(api.nvim_get_mode().mode == "nt", "entering [dap-output] switched to terminal-job mode: " .. api.nvim_get_mode().mode)

-- Verify libvterm actually applied ANSI color highlight attributes on "PASS" vs "plain".
vim.cmd.redraw({ bang = true })
local win_pos = api.nvim_win_get_position(out_win)
local row = win_pos[1] + 1
local col = win_pos[2] + 1
local pass_attr = fn.screenattr(row, col)
local plain_attr = fn.screenattr(row, col + 5)
assert(pass_attr ~= plain_attr, ("expected ANSI color attr diff: pass=%d plain=%d"):format(pass_attr, plain_attr))

-- 3. Unfocused autoscroll follows tail and pauses when scrolled up.
api.nvim_set_current_win(main_win)
for i = 1, 35 do
	output.append(("stream-%02d\n"):format(i))
end
vim.wait(50)
out_buf = assert(output.buf(), "expected [dap-output] after append")
out_win = assert(fn.win_findbuf(out_buf)[1], "expected open window swapped to recreated [dap-output]")
local tail_after_stream = #non_empty_lines(out_buf)
assert(
	api.nvim_win_get_cursor(out_win)[1] == tail_after_stream,
	("unfocused [dap-output] did not autoscroll: cur=%d tail=%d"):format(
		api.nvim_win_get_cursor(out_win)[1],
		tail_after_stream
	)
)
api.nvim_win_set_cursor(out_win, { 3, 0 })
output.append("paused-tail\n")
vim.wait(50)
assert(
	api.nvim_win_get_cursor(out_win)[1] == 3,
	"scrolled-up [dap-output] moved cursor unexpectedly: " .. api.nvim_win_get_cursor(out_win)[1]
)

-- 4. Child session output does NOT clear root output; a new root session DOES clear it.
output.on_output({ id = 999, parent = { id = 1 } }, { category = "stdout", output = "from-child\n" })
vim.wait(50)
local after_child = table.concat(non_empty_lines(out_buf), "\n")
assert(after_child:find("stream-35", 1, true) and after_child:find("from-child", 1, true), "child session cleared output")

run_session("run-2", {
	{ category = "stdout", output = "second-run\n" },
})
out_buf = assert(output.buf(), "expected [dap-output] after run-2")
local run2_lines = non_empty_lines(out_buf)
assert(
	vim.deep_equal(run2_lines, { "second-run" }),
	"new root session did not clear previous output: " .. vim.inspect(run2_lines)
)

-- 5. :BufDelete works without ! once the session has closed its channel.
local run2_win = assert(fn.win_findbuf(out_buf)[1], "expected [dap-output] window after run-2")
api.nvim_set_current_win(run2_win)
vim.cmd.BufDelete()
assert(not api.nvim_buf_is_valid(out_buf), ":BufDelete failed to delete finished [dap-output]")
assert(output.buf() == nil, "output.buf() not cleared after wipeout")

-- 6. Recreates cleanly on next output; :DapOutput! clears; :DapOutput toggles; :vertical DapOutput honors mods.
output.append("recreated\n")
vim.wait(50)
local new_buf = assert(output.buf(), "did not recreate [dap-output]")
assert(vim.deep_equal(non_empty_lines(new_buf), { "recreated" }), "recreated buffer missing output")

vim.cmd("DapOutput!")
vim.wait(50)
assert(#non_empty_lines(assert(output.buf())) == 0, ":DapOutput! did not clear output")

vim.cmd("vertical DapOutput")
local vwins = fn.win_findbuf(assert(output.buf()))
assert(#vwins == 1, ":vertical DapOutput did not open window")
assert(api.nvim_win_get_width(vwins[1]) < vim.o.columns, ":vertical DapOutput did not split vertically")

vim.cmd.DapOutput()
assert(#fn.win_findbuf(assert(output.buf())) == 0, ":DapOutput did not close window")

print("DAP ANSI output buffer tests passed")
