vim.cmd("hi clear")
if vim.g.syntax_on then
	vim.cmd("syntax reset")
end
vim.o.background = "dark"
vim.o.termguicolors = true
vim.g.colors_name = "nord"

local p = {
	-- Polar Night
	nord0 = "#2E3440", nord0_5 = "#343A48", nord1 = "#353C48",
	nord2 = "#3F4656", nord3 = "#485061", nord3_5 = "#525A6C",
	-- Snow Storm
	nord4 = "#D8DEE9", nord5 = "#E5E9F0", nord6 = "#ECEFF4",
	-- Frost
	nord7 = "#8FBCBB", nord8 = "#88C0D0", nord9 = "#81A1C1", nord10 = "#5E81AC",
	-- Aurora
	nord11 = "#BF616A", nord12 = "#D08770", nord13 = "#EBCB8B", nord14 = "#A3BE8C", nord15 = "#B48EAD",
}

local c = {
	fg = p.nord4, bg = p.nord0,
	red = p.nord11, green = p.nord14, blue = p.nord10, yellow = p.nord13,
	cyan = p.nord8, orange = p.nord12, magenta = p.nord15,
	lightgreen = p.nord7, lightblue = p.nord9,
	white = p.nord6, darkwhite = p.nord5, black = p.nord0,
	gray = p.nord1, brightgray = p.nord2, brightergray = p.nord3,
	dimgray = p.nord3_5, border = "#616E88", muted = "#7B88A1", cursorline = p.nord0_5,
	-- Diff tinted backgrounds (hue-shifted toward nord frost/aurora)
	diff_add_b = "#354535", diff_change_b = "#394558", diff_delete_b = "#4A353C",
	diff_text_b = "#3E507A", diff_text_add_b = "#3E6E42", diff_text_delete_b = "#654550",
}

local term_colors = {
	[0] = p.nord1, p.nord11, p.nord14, p.nord13, p.nord9, p.nord15, p.nord8, p.nord5,
	p.nord3, p.nord11, p.nord14, p.nord13, p.nord9, p.nord15, p.nord7, p.nord6,
}
for i = 0, 15 do
	vim.g["terminal_color_" .. i] = term_colors[i]
end

local highlights = {
	-- Base & UI
	Normal = { bg = c.bg, fg = c.fg },
	NormalNC = { fg = c.darkwhite, bg = c.bg },
	NormalFloat = { fg = c.fg, bg = c.cursorline },
	Underlined = { underline = true, sp = c.gray },
	NonText = { fg = c.dimgray },
	Conceal = { fg = c.brightergray },
	Whitespace = { link = "NonText" },
	EndOfBuffer = { link = "NonText" },

	-- Diff (bg-only linewise/inline so syntax fg shows through)
	Added = { fg = c.green },
	Removed = { fg = c.red },
	Changed = { fg = c.yellow },
	DiffAdd = { bg = c.diff_add_b },
	DiffChange = { bg = c.diff_change_b },
	DiffDelete = { fg = c.brightergray, bg = c.bg },
	DiffDeleteLine = { bg = c.diff_delete_b },
	DiffText = { bg = c.diff_text_b, bold = true },
	DiffTextAdd = { bg = c.diff_text_add_b, bold = true },
	DiffTextDelete = { bg = c.diff_text_delete_b, bold = true },

	-- Floats & bars
	FloatBorder = { fg = c.border, bg = c.cursorline },
	FloatTitle = { fg = c.magenta, bg = c.cursorline, bold = true },
	FloatFooter = { fg = c.muted, bg = c.cursorline },
	FloatShadow = { bg = c.black, blend = 80 },
	FloatShadowThrough = { bg = c.black, blend = 100 },
	WinBar = { bold = true },
	WinBarNC = { link = "WinBar" },
	StatusLine = { fg = c.darkwhite, bg = c.gray },
	StatusLineNC = { fg = c.brightergray, bg = c.bg },
	StatusLineTerm = { fg = c.fg, bg = c.blue },
	TabLine = { fg = c.muted, bg = c.gray },
	TabLineSel = { fg = c.gray, bg = c.lightgreen },
	TabLineFill = { fg = c.brightergray },

	-- Cursor, folds, columns, lines
	Cursor = { fg = c.bg, bg = c.fg },
	lCursor = { link = "Cursor" },
	CursorLine = { bg = c.cursorline },
	CursorLineNr = { fg = c.lightblue },
	CursorLineSign = { link = "SignColumn" },
	CursorLineFold = { fg = c.dimgray, bold = true },
	TermCursor = { fg = c.fg, bg = c.brightgray },
	Folded = { fg = c.dimgray },
	FoldColumn = { link = "Folded" },
	SignColumn = { link = "Normal" },
	CursorColumn = { link = "CursorLine" },
	ColorColumn = { link = "CursorLine" },
	LineNr = { fg = c.gray },

	-- Messages, search, visual, pmenu, spell
	OkMsg = { fg = c.green },
	WarningMsg = { fg = c.yellow },
	ErrorMsg = { fg = c.red },
	ModeMsg = { fg = c.green, bold = true },
	MoreMsg = { fg = c.orange },
	MsgArea = { fg = c.fg },
	MsgSeparator = { link = "WinSeparator" },
	Search = { fg = c.white, bg = c.yellow, bold = true },
	CurSearch = { fg = c.white, bg = c.orange, bold = true },
	Visual = { bg = c.brightergray },
	VisualNOS = { bg = c.brightergray },
	Pmenu = { fg = c.fg, bg = c.cursorline },
	PmenuSel = { fg = c.fg, bg = c.brightergray },
	PmenuThumb = { bg = c.dimgray },
	PmenuSbar = { bg = c.gray },
	PmenuBorder = { fg = c.border, bg = c.cursorline },
	PmenuShadow = { link = "FloatShadow" },
	PmenuShadowThrough = { link = "FloatShadowThrough" },
	PmenuKind = { link = "Pmenu" },
	PmenuKindSel = { link = "PmenuSel" },
	PmenuExtra = { link = "Pmenu" },
	PmenuExtraSel = { link = "PmenuSel" },
	PmenuMatch = { fg = c.yellow, bold = true },
	PmenuMatchSel = { fg = c.yellow, bg = c.brightergray, bold = true },
	SpellBad = { fg = c.red, undercurl = true },
	SpellCap = { fg = c.lightgreen, undercurl = true },
	SpellLocal = { fg = c.cyan, undercurl = true },
	SpellRare = { fg = c.lightgreen, undercurl = true },
	RedrawDebugNormal = { reverse = true },
	RedrawDebugClear = { fg = c.yellow },
	RedrawDebugComposed = { fg = c.green },
	RedrawDebugRecompose = { fg = c.red },

	-- Misc
	Question = { fg = c.green, bold = true },
	QuickFixLine = { bg = c.brightgray, bold = true },
	QuickFixLineNr = { fg = c.darkwhite },
	qfLineNr = { link = "QuickFixLineNr" },
	Title = { fg = c.magenta, bold = true },
	WinSeparator = { fg = c.dimgray },
	Todo = { fg = c.orange, bold = true, italic = true },
	SpecialKey = { fg = c.lightgreen },
	MatchParen = { underline = true, italic = true, bold = true },
	Directory = { fg = c.lightgreen },
	SnippetTabstop = { fg = c.fg, bg = c.gray },
	SnippetTabstopActive = { fg = c.bg, bg = c.cyan, bold = true },
	debugPC = { link = "Debug" },
	debugBreakpoint = { link = "Debug" },

	-- Syntax
	Constant = { fg = c.darkwhite },
	Operator = { fg = c.lightblue },
	PreProc = { fg = c.blue },
	Type = { fg = c.lightgreen },
	Delimiter = { fg = c.lightblue },
	Number = { fg = c.magenta },
	Boolean = { fg = c.lightgreen },
	Conditional = { link = "Keyword" },
	Repeat = { link = "Conditional" },
	Label = { fg = c.lightgreen },
	Keyword = { fg = c.blue, bold = true },
	Exception = { fg = c.red },
	Debug = { fg = c.orange },
	Ignore = { fg = c.dimgray },
	Identifier = { fg = c.fg },
	Function = { fg = c.cyan },
	Special = { fg = c.yellow },
	Error = { underline = true, sp = c.red },
	Comment = { fg = c.dimgray, italic = true },
	String = { fg = c.green },

	-- Diagnostics
	DiagnosticError = { fg = c.red },
	DiagnosticWarn = { fg = c.orange },
	DiagnosticInfo = { fg = c.cyan },
	DiagnosticHint = { fg = c.blue },
	DiagnosticOk = { fg = c.green },
	DiagnosticDeprecated = { strikethrough = true, sp = c.red },
	DiagnosticUnderlineError = { underline = true, sp = c.red },
	DiagnosticUnderlineWarn = { underline = true, sp = c.orange },
	DiagnosticUnderlineInfo = { underline = true, sp = c.cyan },
	DiagnosticUnderlineHint = { underline = true, sp = c.blue },
	DiagnosticUnderlineOk = { underline = true, sp = c.green },

	-- LSP & Treesitter overrides
	["@lsp"] = {},
	["@lsp.type.string"] = {},
	["@lsp.type.comment"] = {},
	["@lsp.type.macro"] = { link = "Macro" },
	["@lsp.type.keyword"] = { link = "@keyword" },
	["@lsp.mod.readonly"] = { link = "@constant.builtin" },
	["@lsp.mod.deprecated"] = { link = "DiagnosticDeprecated" },
	LspReferenceText = { bg = c.brightgray, italic = true },
	LspReferenceRead = { bg = c.brightgray, bold = true },
	LspReferenceWrite = { bg = c.brightgray, italic = true, bold = true },
	LspInlayHint = { fg = c.dimgray },
	LspCodeLens = { fg = c.dimgray, bold = true, italic = true },
	LspCodeLensSeparator = { link = "WinSeparator" },
	LspSignatureActiveParameter = { fg = c.green, bold = true },
	["@constructor"] = { link = "Type" },
	["@diff.plus"] = { link = "DiffAdd" },
	["@diff.minus"] = { link = "DiffDeleteLine" },
	["@diff.delta"] = { link = "DiffChange" },
	["@variable"] = { link = "Identifier" },
	["@module"] = { link = "Include" },
	["@keyword.function"] = { link = "Function" },

	-- Plugins
	MiniIconsAzure = { fg = c.cyan },
	MiniIconsBlue = { fg = c.blue },
	MiniIconsCyan = { fg = c.lightgreen },
	MiniIconsGreen = { fg = c.green },
	MiniIconsGrey = { fg = c.dimgray },
	MiniIconsOrange = { fg = c.orange },
	MiniIconsPurple = { fg = c.magenta },
	MiniIconsRed = { fg = c.red },
	MiniIconsYellow = { fg = c.yellow },
	MiniFilesBorder = { link = "FloatBorder" },
	MiniFilesBorderModified = { fg = c.orange },
	MiniFilesCursorLine = { link = "CursorLine" },
	MiniFilesDirectory = { link = "Directory" },
	MiniFilesFile = { link = "Normal" },
	MiniFilesNormal = { link = "NormalFloat" },
	MiniFilesTitle = { link = "Title" },
	MiniFilesTitleFocused = { fg = c.yellow, bold = true },
	MiniDiffSignAdd = { link = "Added" },
	MiniDiffSignDelete = { link = "Removed" },
	MiniDiffSignChange = { link = "Changed" },
	diffAdded = { link = "DiffAdd" },
	diffRemoved = { link = "DiffDeleteLine" },
	diffChanged = { link = "DiffText" },
	diffLine = { fg = c.lightblue, bold = true },
	StatusLineFugitive = { fg = c.cyan, bg = c.gray },
	StatusLineTitle = { fg = c.magenta, bg = c.gray, bold = true },
	StatusLineDim = { fg = c.muted, bg = c.gray },
	StatusLineBusy = { fg = c.yellow, bg = c.gray },
	DapBreakpoint = { fg = c.red },
	DapBreakpointCondition = { fg = c.yellow },
	DapLogPoint = { fg = c.blue },
	DapStopped = { fg = c.green },
	DapBreakpointRejected = { fg = c.dimgray },
	SnacksNormal = { link = "NormalFloat" },
	SnacksNormalNC = { link = "NormalFloat" },
	SnacksWinBar = { link = "WinBar" },
	SnacksWinBarNC = { link = "WinBarNC" },
	SnacksTitle = { link = "Title" },
	SnacksFooter = { link = "Title" },
	SnacksWinSeparator = { link = "WinSeparator" },
	SnacksInputNormal = { link = "NormalFloat" },
	SnacksInputBorder = { link = "FloatBorder" },
	SnacksInputTitle = { link = "Title" },
	SnacksInputIcon = { fg = c.yellow },
	LspInfoList = { link = "Function" },
	LspInfoTip = { link = "Comment" },
	LspInfoTitle = { link = "Title" },
	LspInfoFiletype = { link = "Type" },
	LspInfoBorder = { link = "FloatBorder" },
}

local set_hl = vim.api.nvim_set_hl
for group, opts in pairs(highlights) do
	set_hl(0, group, opts)
end
