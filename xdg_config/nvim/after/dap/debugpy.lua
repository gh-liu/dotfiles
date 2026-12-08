local dap, utils = require("dap"), require("liu.dap.utils")

dap.listeners.before["event_debugpySockets"]["debugpy"] = function() end

local function get_python()
	local venv = vim.fs.find({ "venv", ".venv" }, { path = vim.fn.expand("%:p:h"), upward = true })[1]
	if venv and vim.fn.executable(venv .. "/bin/python") == 1 then
		return venv .. "/bin/python"
	end
	local py = vim.fn.exepath("python3")
	return py ~= "" and py or vim.fn.exepath("python")
end

local opts = { source_filetype = "python", initialize_timeout_sec = 10 }
---@type dap.AdapterFactory
dap.adapters.python = function(on_config, config)
	if config.request == "attach" and type(config.connect) == "table" and config.connect.port then
		return on_config({
			type = "server",
			host = config.connect.host or "127.0.0.1",
			port = config.connect.port,
			options = opts,
		})
	end
	on_config({
		type = "executable",
		command = "uv",
		args = { "run", "--with", "debugpy", "python", "-m", "debugpy.adapter" },
		options = opts,
	})
end
dap.adapters.debugpy = dap.adapters.python

local function py(spec)
	return vim.tbl_extend(
		"keep",
		spec,
		{ type = "python", request = "launch", cwd = "${workspaceFolder}", pythonPath = get_python }
	)
end

dap.configurations.python = {
	py({ name = "Nvim: Launch file", program = "${file}" }),
	py({ name = "Nvim: Launch file with args", program = "${file}", args = utils.args_fn }),
	py({
		name = "Nvim: Current File(pytest)",
		module = "pytest",
		args = { "-s", "${file}", "-W ignore::DeprecationWarning" },
	}),
	{
		name = "Nvim: Attach local",
		type = "python",
		request = "attach",
		pid = function()
			return require("dap.utils").pick_process({})
		end,
	},
	{
		name = "Nvim: Attach remote",
		type = "python",
		request = "attach",
		connect = function()
			local host = vim.fn.input("Host [127.0.0.1]: ")
			return { host = host ~= "" and host or "127.0.0.1", port = tonumber(vim.fn.input("Port [5678]: ")) or 5678 }
		end,
	},
}
