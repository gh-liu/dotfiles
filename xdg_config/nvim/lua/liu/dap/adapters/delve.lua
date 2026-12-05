local dap = require("dap")

local utils = require("liu.dap.utils")
---@type dap.AdapterFactory
dap.adapters.go = function(callback, config)
	if config.request == "attach" and config.mode == "remote" and config.port then
		callback({
			type = "server",
			host = config.host or "127.0.0.1",
			port = config.port,
			options = {
				initialize_timeout_sec = 10,
			},
		})
		return
	end
	callback({
		type = "server",
		port = "${port}",
		executable = {
			command = "dlv",
			args = { "dap", "-l", "127.0.0.1:${port}" },
		},
		options = {
			max_retries = 20,
			initialize_timeout_sec = 10,
		},
	})
end
dap.adapters.delve = dap.adapters.go

local build_flags = "-tags=debug"
local outputMode = "remote"

---@class liu.dap.go_path_mapping
---@field from string
---@field to string

-- https://github.com/golang/vscode-go/wiki/debugging#configuration
---@class liu.dap.config_delve: dap.Configuration
---@field type 'go'|'delve'
---@field mode 'debug'|'test'|'auto'|'local'|'remote'
---@field args string[]|nil
---@field asRoot boolean|nil
---@field backend 'default'|'native'|'lldb'|'rr'|nil
---@field buildFlags string[]|string|nil
---@field console? liu.dap.console
---@field host string|nil
---@field port number|nil
---@field processId number|nil
---@field program string|nil
---@field substitutePath liu.dap.go_path_mapping[]|nil
---@field cwd string|nil
---@field env string|nil
---@field stopOnEntry boolean|nil
-- https://github.com/go-delve/delve/pull/3253/files
---@field outputMode 'remote'|'local'| nil

local configurations = {}

---@type liu.dap.config_delve[]
configurations.go = {
	{
		name = "Nvim: Launch file",
		type = "delve",
		request = "launch",
		mode = "debug",
		program = "${file}",
		buildFlags = build_flags,
		outputMode = outputMode,
	},
	{
		name = "Nvim: Launch file with args",
		type = "delve",
		request = "launch",
		mode = "debug",
		program = "${file}",
		args = utils.args_fn,
		buildFlags = build_flags,
		outputMode = outputMode,
	},
	{
		name = "Nvim: Launch main.go",
		type = "delve",
		request = "launch",
		mode = "debug",
		program = function()
			return require("dap.utils").pick_file({ filter = "**/main.go", executables = false })
		end,
		buildFlags = build_flags,
		outputMode = outputMode,
	},
	{
		name = "Nvim: Launch package",
		type = "delve",
		request = "launch",
		mode = "debug",
		program = "${fileDirname}",
		buildFlags = build_flags,
		outputMode = outputMode,
	},
	-- https://github.com/golang/vscode-go/wiki/debugging#remote-debugging
	{
		name = "Nvim: Attach local",
		type = "delve",
		request = "attach",
		mode = "local",
		processId = utils.filtered_pick_process,
	},
	{
		name = "Nvim: Attach remote",
		type = "delve",
		request = "attach",
		mode = "remote",
		host = function()
			return coroutine.create(function(dap_run_co)
				local host = vim.fn.input("Host [127.0.0.1]: ")
				host = host ~= "" and host or "127.0.0.1"
				coroutine.resume(dap_run_co, host)
			end)
		end,
		port = function()
			return coroutine.create(function(dap_run_co)
				local port = tonumber(vim.fn.input("Port [5678]: ")) or 5678
				coroutine.resume(dap_run_co, port)
			end)
		end,
	},
}

---@type liu.dap.config_delve[]
configurations.go_test = {
	{
		name = "Nvim: Launch test(go.mod)",
		type = "delve",
		request = "launch",
		mode = "test",
		program = "./${relativeFileDirname}",
		buildFlags = build_flags,
		outputMode = outputMode,
		args = { "-test.v" },
	},
	{
		name = "Nvim: Launch test function",
		type = "delve",
		request = "launch",
		mode = "test",
		program = "${fileDirname}",
		args = function()
			local fname = vim.api.nvim_buf_get_name(0)
			if not vim.endswith(fname, "_test.go") then
				vim.notify("Not a Go test file", vim.log.levels.WARN)
				return dap.ABORT
			end

			local node, cap_name =
				utils.closest_node("go", "funcs", { "testfuncname", "benchfuncname", "fuzzfuncname" })
			if not node then
				vim.notify("No Go test/benchmark/fuzz function found above cursor", vim.log.levels.WARN)
				return dap.ABORT
			end
			local func_name, kind = vim.treesitter.get_node_text(node, 0), cap_name
			local default_func_name = "^" .. func_name .. "$"
			local prompt = kind == "benchfuncname" and "Function to bench: "
				or (kind == "fuzzfuncname" and "Function to fuzz: " or "Function to test: ")
			local target = vim.fn.input({ prompt = prompt, default = default_func_name })
			if target == "" then
				return dap.ABORT
			end
			local args
			if kind == "benchfuncname" then
				args = { "-test.bench", target, "-test.run", "a^" }
			elseif kind == "fuzzfuncname" then
				args = { "-test.fuzz", target, "-test.fuzzcachedir", "./testdata", "-test.run", "a^" }
			else
				args = { "-test.run", target }
			end
			table.insert(args, "-test.v")
			return args
		end,
		buildFlags = build_flags,
		outputMode = outputMode,
	},
}

---@return boolean
local is_test = function(bufnr)
	local fname = vim.api.nvim_buf_get_name(bufnr)
	return vim.endswith(fname, "_test.go")
end
dap.providers.configs["delve"] = function(bufnr)
	if vim.bo[bufnr].filetype ~= "go" then
		return {}
	end

	if is_test(bufnr) then
		return configurations.go_test
	else
		return configurations.go
	end
end
