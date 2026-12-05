local uv = vim.uv
local server = vim.v.servername
local link = "/tmp/nvim.sock"
local aug = vim.api.nvim_create_augroup("liu/server", { clear = true })

local function publish_socket()
	if vim.env.NVIM or server == "" or server == link then
		return
	end
	local temporary = string.format("%s.%d", link, uv.os_getpid())
	uv.fs_unlink(temporary)
	if uv.fs_symlink(server, temporary) and not uv.fs_rename(temporary, link) then
		uv.fs_unlink(temporary)
	end
end

vim.api.nvim_create_autocmd("UIEnter", {
	group = aug,
	callback = function()
		publish_socket()
		vim.schedule(function()
			vim.cmd("silent! detach!")
		end)
	end,
})

vim.api.nvim_create_autocmd("VimLeavePre", {
	group = aug,
	callback = function()
		if server ~= "" and uv.fs_readlink(link) == server then
			uv.fs_unlink(link)
		end
	end,
})
