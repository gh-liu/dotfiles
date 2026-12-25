# ==============================================================================
# Language Toolchains & Helpers — collapse all folds (`zM`) for a quick index
# ==============================================================================
# Sourced by .zshrc in Section 1 (before Homebrew, completions, and tools) so
# language bins are on PATH with higher priority than Homebrew.
# ==============================================================================

# 1. Go (GOROOT/GOPATH, gopprof, gotrace, gocover) {{{
export GO111MODULE=on
export GOROOT="$LIU_ENV/golang/go"
export GOPATH="$LIU_ENV/golang/gopath"
export GOBIN="$GOPATH/bin"
path+=("$GOBIN" "$GOROOT/bin")

_host_ip() {
	if [[ -n "${HOSTIP:-}" ]]; then
		print -r -- "$HOSTIP"
	elif [[ "$OS" == darwin ]]; then
		ipconfig getifaddr en0 2>/dev/null || echo 127.0.0.1
	else
		hostname -I 2>/dev/null | awk '{print $1}'
	fi
}

gopprof() { go tool pprof -http="$(_host_ip):7788" -no_browser "$@"; }
gotrace() { go tool trace -http="$(_host_ip):7799" "$@"; }

gocover() {
	local t
	t=$(mktemp "${TMPDIR:-/tmp}/gocover.XXXXXXXX") || return 1
	go test "${(@z)COVERFLAGS}" -coverprofile="$t" "$@" && go tool cover -func="$t" && unlink "$t"
}
# }}}

# 2. Python (uv, va/_venv) {{{
export UV_INSTALL_DIR="$LIU_ENV/python/uv"
export UV_TOOL_BIN_DIR="$LIU_ENV/python/bin"
export UV_PYTHON_INSTALL_DIR="$LIU_ENV/python"
path+=("$UV_INSTALL_DIR" "$UV_TOOL_BIN_DIR")

alias va='_venv'
_venv() {
	local venv_path="${1:-.venv}"
	if [[ -d "$venv_path" ]]; then
		source "$venv_path/bin/activate"
	else
		echo "Virtual environment not found: $venv_path" >&2
		return 1
	fi
}
# }}}

# 3. Rust (rustup, cargo) {{{
export RUSTUP_HOME="$LIU_ENV/rust/rustup"
export CARGO_HOME="$LIU_ENV/rust/cargo"
export CARGO_BIN="$CARGO_HOME/bin"
path+=("$CARGO_BIN")
# }}}

# 4. Zig {{{
path+=("$LIU_ENV/ziglang/zig")
# }}}

# 5. Node.js & Bun (prepended so self-managed runtimes beat system/Homebrew) {{{
export BUN_INSTALL="$LIU_ENV/nodejs/bun"
path=("$LIU_ENV/nodejs/node/bin" "$BUN_INSTALL/bin" $path)
# }}}

## vim: foldmethod=marker foldlevel=0
