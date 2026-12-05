-- https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md#buf_ls
vim.api.nvim_create_autocmd("BufReadPost", {
	group = vim.api.nvim_create_augroup("liu.lsp.buf_ls", { clear = true }),
	pattern = { "buf.yaml", "buf.gen.yaml" },
	callback = function(ev)
		local buf = ev.buf
		vim.schedule(function()
			if not vim.api.nvim_buf_is_valid(buf) then
				return
			end
			local cfg = vim.lsp.config["buf_ls"]
			if not cfg or not cfg.cmd or vim.fn.executable(cfg.cmd[1]) == 0 then
				return
			end
			local start_cfg = vim.deepcopy(cfg)
			start_cfg.root_dir = start_cfg.root_dir
				or vim.fs.root(buf, cfg.root_markers or { "buf.yaml", "buf.gen.yaml", ".git" })
			vim.lsp.start(start_cfg, { bufnr = buf })
		end)
	end,
})
---@type vim.lsp.Config
return {}
