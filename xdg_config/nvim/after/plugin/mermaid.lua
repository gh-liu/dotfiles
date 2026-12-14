-- Mermaid preview and browser-link fallback for Markdown fenced blocks.
-- Implementation lives in lua/liu/mermaid.lua and loads lazily on Markdown buffers or :MermaidPreview.
if vim.g.loaded_mermaid ~= nil then
	return
end
vim.g.loaded_mermaid = true

local api = vim.api

api.nvim_create_autocmd("FileType", {
	group = api.nvim_create_augroup("liu/mermaid", { clear = true }),
	pattern = "markdown",
	once = true,
	callback = function()
		require("liu.mermaid").ensure_provider()
	end,
})
if vim.bo.filetype == "markdown" then
	require("liu.mermaid").ensure_provider()
end

api.nvim_create_user_command("MermaidPreview", function()
	require("liu.mermaid").preview_current()
end, {
	desc = "Preview the Mermaid code block under the cursor with selkie",
})
