# queries/

All Treesitter queries live under `queries/` (which precedes plugins in `runtimepath`).
Behavior is controlled solely by whether the file begins with `;; extends` (verified in `tests/query-precedence.lua`):

- **No `;; extends`** → **replaces** any plugin query of the same name (e.g. `go/context.scm` overriding `nvim-treesitter-context`), or defines a standalone custom query (e.g. `go/funcs.scm`).
- **With `;; extends`** → **appends** to the base query provided by Neovim or a plugin (e.g. `lua/injections.scm`, `markdown/folds.scm`, `markdown/textobjects.scm`, `python/injections.scm`).
