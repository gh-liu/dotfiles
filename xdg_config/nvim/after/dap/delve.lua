local dap, utils = require("dap"), require("liu.dap.utils")

---@type dap.AdapterFactory
dap.adapters.go = function(callback, config)
	if config.request == "attach" and config.mode == "remote" and config.port then
		return callback({
			type = "server",
			host = config.host or "127.0.0.1",
			port = config.port,
			options = { initialize_timeout_sec = 10 },
		})
	end
	callback({
		type = "server",
		port = "${port}",
		executable = { command = "dlv", args = { "dap", "-l", "127.0.0.1:${port}" } },
		options = { max_retries = 20, initialize_timeout_sec = 10 },
	})
end
dap.adapters.delve = dap.adapters.go

local function dlv(spec)
	return vim.tbl_extend("keep", spec, {
		type = "delve",
		request = "launch",
		mode = "debug",
		buildFlags = "-tags=debug",
		outputMode = "remote",
	})
end

local go_configs = {
	dlv({ name = "Nvim: Launch file", program = "${file}" }),
	dlv({ name = "Nvim: Launch file with args", program = "${file}", args = utils.args_fn }),
	dlv({
		name = "Nvim: Launch main.go",
		program = function()
			return require("dap.utils").pick_file({ filter = "**/main.go", executables = false })
		end,
	}),
	dlv({ name = "Nvim: Launch package", program = "${fileDirname}" }),
	{
		name = "Nvim: Attach local",
		type = "delve",
		request = "attach",
		mode = "local",
		processId = function()
			return require("dap.utils").pick_process({})
		end,
	},
	{
		name = "Nvim: Attach remote",
		type = "delve",
		request = "attach",
		mode = "remote",
		host = function()
			local host = vim.fn.input("Host [127.0.0.1]: ")
			return host ~= "" and host or "127.0.0.1"
		end,
		port = function()
			return tonumber(vim.fn.input("Port [5678]: ")) or 5678
		end,
	},
}

local test_prompts = { benchfuncname = "Function to bench: ", fuzzfuncname = "Function to fuzz: " }
local go_test_configs = {
	dlv({
		name = "Nvim: Launch test(go.mod)",
		mode = "test",
		program = "./${relativeFileDirname}",
		args = { "-test.v" },
	}),
	dlv({
		name = "Nvim: Launch test function",
		mode = "test",
		program = "${fileDirname}",
		args = function()
			if not vim.endswith(vim.api.nvim_buf_get_name(0), "_test.go") then
				vim.notify("Not a Go test file", vim.log.levels.WARN)
				return dap.ABORT
			end
			local node, kind = utils.closest_node("go", "funcs", { "testfuncname", "benchfuncname", "fuzzfuncname" })
			if not node then
				vim.notify("No Go test/benchmark/fuzz function found above cursor", vim.log.levels.WARN)
				return dap.ABORT
			end
			local target = vim.fn.input({
				prompt = test_prompts[kind] or "Function to test: ",
				default = "^" .. vim.treesitter.get_node_text(node, 0) .. "$",
			})
			if target == "" then
				return dap.ABORT
			end
			if kind == "benchfuncname" then
				return { "-test.bench", target, "-test.run", "a^", "-test.v" }
			end
			if kind == "fuzzfuncname" then
				return { "-test.fuzz", target, "-test.fuzzcachedir", "./testdata", "-test.run", "a^", "-test.v" }
			end
			return { "-test.run", target, "-test.v" }
		end,
	}),
}

dap.providers.configs["delve"] = function(bufnr)
	if vim.bo[bufnr].filetype ~= "go" then
		return {}
	end
	return vim.endswith(vim.api.nvim_buf_get_name(bufnr), "_test.go") and go_test_configs or go_configs
end
