local dap = require("dap")
local utils = require("liu.dap.utils")

-- mute event
dap.listeners.before["event_debugpySockets"]["debugpy"] = function() end

local function get_python()
	local venv = vim.fs.find({ "venv", ".venv" }, {
		path = vim.fn.expand("%:p:h"),
		upward = true,
	})[1]
	if venv and vim.fn.executable(venv .. "/bin/python") == 1 then
		return venv .. "/bin/python"
	end
	local py = vim.fn.exepath("python3")
	return py ~= "" and py or vim.fn.exepath("python")
end

---@type dap.AdapterFactory
dap.adapters.python = function(on_config, config, _)
	if config.request == "attach" and type(config.connect) == "table" and config.connect.port then
		on_config({
			type = "server",
			host = config.connect.host or "127.0.0.1",
			port = config.connect.port,
			options = {
				source_filetype = "python",
				initialize_timeout_sec = 10,
			},
		})
		return
	end

	on_config({
		type = "executable",
		command = "uv",
		args = { "run", "--with", "debugpy", "python", "-m", "debugpy.adapter" },
		options = {
			source_filetype = "python",
			initialize_timeout_sec = 10,
		},
	})
end
dap.adapters.debugpy = dap.adapters.python

-- https://github.com/microsoft/debugpy/wiki/Debug-configuration-settings
dap.configurations.python = {
	{
		name = "Nvim: Launch file",
		type = "python",
		request = "launch",
		program = "${file}",
		cwd = "${workspaceFolder}",
		pythonPath = get_python,
	},
	{
		name = "Nvim: Launch file with args",
		type = "python",
		request = "launch",
		program = "${file}",
		cwd = "${workspaceFolder}",
		args = utils.args_fn,
		pythonPath = get_python,
	},
	{
		name = "Nvim: Current File(pytest)",
		type = "python",
		request = "launch",
		module = "pytest",
		cwd = "${workspaceFolder}",
		args = { "-s", "${file}", "-W ignore::DeprecationWarning" },
		pythonPath = get_python,
	},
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
			return {
				host = host ~= "" and host or "127.0.0.1",
				port = tonumber(vim.fn.input("Port [5678]: ")) or 5678,
			}
		end,
	},
}
