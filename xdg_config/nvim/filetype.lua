vim.filetype.add({
	extension = {
		gotmpl = "gotmpl",
		mdc = "markdown",
	},
	filename = {
		["buf.yaml"] = "buf-config",
		["buf.gen.yaml"] = "buf-config",
		["buf.policy.yaml"] = "buf-config",
		["buf.lock"] = "buf-config",
	},
	pattern = {
		[".*/%.vscode/.*%.json"] = "jsonc",
	},
})

vim.treesitter.language.register("yaml", "buf-config")
