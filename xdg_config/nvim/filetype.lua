vim.filetype.add({
	extension = {
		gotmpl = "gotmpl",
		mdc = "markdown",
	},
	pattern = {
		[".*/%.vscode/.*%.json"] = "jsonc",
	},
})
