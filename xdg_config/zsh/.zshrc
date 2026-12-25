# ==============================================================================
# Zsh Setup (.zshrc) — collapse all folds (`zM`) for a full overview
# ==============================================================================
# Benchmark: time zsh -i -c exit   |   Profile: uncomment zprof lines
# zmodload zsh/zprof

typeset -U path fpath
autoload -Uz add-zsh-hook

# 1. PATH & Language Toolchains (Go, Python, Rust, Zig, Node/Bun) {{{
export SHELL="${commands[zsh]:-${SHELL:-/bin/zsh}}"

typeset -a _prepend_path=()
typeset -a _append_path=("$HOME/bin" "$HOME/.local/bin" "$XDG_CONFIG_HOME/bin")

# Go
export GO111MODULE=on
export GOROOT="$LIU_ENV/golang/go"
export GOPATH="$LIU_ENV/golang/gopath"
export GOBIN="$GOPATH/bin"
_append_path+=("$GOBIN" "$GOROOT/bin")

# Python (uv)
export UV_INSTALL_DIR="$LIU_ENV/python/uv"
export UV_TOOL_BIN_DIR="$LIU_ENV/python/bin"
export UV_PYTHON_INSTALL_DIR="$LIU_ENV/python"
_append_path+=("$UV_INSTALL_DIR" "$UV_TOOL_BIN_DIR")

# Rust
export RUSTUP_HOME="$LIU_ENV/rust/rustup"
export CARGO_HOME="$LIU_ENV/rust/cargo"
export CARGO_BIN="$CARGO_HOME/bin"
_append_path+=("$CARGO_BIN")

# Zig
_append_path+=("$LIU_ENV/ziglang/zig")

# Node.js & Bun (prepended so self-managed runtimes beat system/Homebrew)
_prepend_path+=("$LIU_ENV/nodejs/node/bin")
export BUN_INSTALL="$LIU_ENV/nodejs/bun"
_prepend_path+=("$BUN_INSTALL/bin")

# Keep toolchain directories even if they do not exist yet, so a tool installed
# later in this shell is found without restarting. Only probe Homebrew's location.
path=($_prepend_path $path $_append_path)
unset _prepend_path _append_path

# System package manager: Homebrew (macOS, appended after language toolchains)
if [[ "$OS" == darwin ]]; then
	typeset _brew_prefix="${HOMEBREW_RESOLVED_PREFIX:-${HOMEBREW_PREFIX:-}}"
	if [[ -z "$_brew_prefix" ]]; then
		if [[ -d /opt/homebrew ]]; then
			_brew_prefix=/opt/homebrew
		elif [[ -d /usr/local/Homebrew || -x /usr/local/bin/brew ]]; then
			_brew_prefix=/usr/local
		fi
	fi
	[[ -n "$_brew_prefix" && -d "$_brew_prefix/bin" ]] && path+=("$_brew_prefix/bin")
	unset _brew_prefix
	[[ -f "$XDG_CONFIG_HOME/Brewfile" ]] && export HOMEBREW_BUNDLE_FILE="$XDG_CONFIG_HOME/Brewfile"
fi

if (($+commands[nvim])); then
	export EDITOR=nvim
	export MANPAGER='nvim +Man!'
elif (($+commands[vim])); then
	export EDITOR=vim
fi
# }}}

# 2. Shell Options & History (pushd, 100k shared history, WORDCHARS, zmv) {{{
setopt AUTO_PUSHD
setopt PUSHD_IGNORE_DUPS
setopt PUSHD_SILENT

export HISTFILE="${ZDOTDIR:-$HOME}/.zsh_history"
export HISTSIZE=100000
export SAVEHIST=100000
setopt EXTENDED_HISTORY       # Save timestamps alongside commands
setopt SHARE_HISTORY          # Share history across sessions in real time
setopt HIST_IGNORE_ALL_DUPS   # Drop older duplicates when recording a new entry
setopt HIST_EXPIRE_DUPS_FIRST # Evict duplicates first when trimming history
setopt HIST_FIND_NO_DUPS      # Skip duplicates while searching history
setopt HIST_SAVE_NO_DUPS      # Never write duplicate lines to HISTFILE
setopt HIST_IGNORE_SPACE      # Prefix a command with space to keep it out of history
unsetopt HIST_VERIFY          # Run history expansions (e.g. `!!`) immediately

WORDCHARS=${WORDCHARS//./}    # Let Ctrl-W stop at dots
WORDCHARS=${WORDCHARS//\//}   # Let Ctrl-W stop at path slashes
autoload -Uz zmv
# }}}

# 3. Completion -> completion.zsh (fpath, zstyle, cached compinit) {{{
source "$ZDOTDIR/completion.zsh"
# }}}

# 4. Vi Mode -> vi-mode.zsh (native bindkey -v, jk, v/vv->nvim, text objects, surround) {{{
# Runs before fzf.zsh (so fzf --zsh binds ^I on viins) and before starship (so starship wraps cursor hook).
source "$ZDOTDIR/vi-mode.zsh"
# }}}

# 5. FZF & fzf-tab -> fzf.zsh (Nord theme, fd, previews, fzf-tab, ,,<Tab>) {{{
# Must run AFTER compinit and vi-mode, and BEFORE widget-wrapping plugins below.
source "$ZDOTDIR/fzf.zsh"
# }}}

# 6. Editing Plugins (autosuggestions -> lazy syntax-highlighting) {{{
typeset -ga USERPLUGINS=(
	https://github.com/zsh-users/zsh-completions
	https://github.com/Aloxaf/fzf-tab
	https://github.com/zsh-users/zsh-autosuggestions
	https://github.com/zsh-users/zsh-syntax-highlighting
)

## 6.1 zsh-autosuggestions
if [[ -f "$USERPLUGINSHOME/zsh-autosuggestions/zsh-autosuggestions.zsh" ]]; then
	ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=12
	ZSH_AUTOSUGGEST_STRATEGY=(history completion)
	# aws_completer and gh pr list are external/networked; only run them on explicit completion.
	ZSH_AUTOSUGGEST_COMPLETION_IGNORE='(aws|gh)*'
	source "$USERPLUGINSHOME/zsh-autosuggestions/zsh-autosuggestions.zsh"
fi

## 6.2 zsh-syntax-highlighting (lazy-loaded on first prompt to keep startup fast)
if [[ -f "$USERPLUGINSHOME/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]]; then
	_load_syntax_highlighting() {
		source "$USERPLUGINSHOME/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
		add-zsh-hook -d precmd _load_syntax_highlighting
	}
	add-zsh-hook precmd _load_syntax_highlighting
fi
# }}}

# 7. Shell Integrations & Tools (starship, direnv, zoxide, wt, pi) {{{
# Runs after compinit (for zoxide/wt compdef) and after vi-mode (for starship zle-keymap-select wrap).
if (($+commands[starship])); then
	[[ -f "$ZDOTDIR/starship/starship.toml" ]] && export STARSHIP_CONFIG="$ZDOTDIR/starship/starship.toml"
	# Re-sourcing must not let Starship wrap its own keymap widget.
	case "${widgets[zle-keymap-select]:-}" in
	user:starship_zle-keymap-select|user:starship_zle-keymap-select-wrapped)
		if [[ -z "${NVIM:-}" ]] && (( $+functions[_vi_zle_keymap_select] )); then
			zle -N zle-keymap-select _vi_zle_keymap_select
		else
			zle -D zle-keymap-select
		fi
		unset __starship_preserved_zle_keymap_select
		;;
	esac
	eval "$(starship init zsh)"
fi
# Neovim terminal prompt signs depend on OSC 133;A. Add it after Starship owns PROMPT.
if [[ "$PROMPT" != *$'\033]133;A'* ]]; then
	PROMPT=$'%{\033]133;A\007%}'"$PROMPT"
fi
(($+commands[direnv])) && eval "$(direnv hook zsh)"
(($+commands[zoxide])) && eval "$(zoxide init zsh)"
(($+commands[wt]))     && eval "$(wt config shell init zsh)"
[[ -d "$XDG_CONFIG_HOME/pi/agent" ]] && export PI_CODING_AGENT_DIR="$XDG_CONFIG_HOME/pi/agent"
# }}}

# 8. Aliases & Functions -> aliases.zsh (git, fzf/tmux helpers, dev tools) {{{
source "$ZDOTDIR/aliases.zsh"
# }}}

# 9. Terminal Integration (window title preexec/precmd hooks, OSC 7) {{{
_set_title() {
	case "${1:-}" in
	*install*) hash -r ;;
	esac
	print -Pn "\e]1;%l@%m${1+*}\a"
	print -Pn '\e]2;%n@%m:%~'
	if [[ -n "${1:-}" ]]; then
		local cmd=$1
		(( $#cmd > 24 )) && cmd="..${cmd[-22,-1]}"
		print -rn -- " ($cmd)" | tr '\0-\037' '?'
	fi
	print -Pn " [%l]\a"
}
_set_title_preexec() { _set_title "$1"; }
_set_title_precmd()  { _set_title; }
add-zsh-hook preexec _set_title_preexec
add-zsh-hook precmd  _set_title_precmd

_print_osc7() {
	printf '\033]7;file://%s%s\033\\' "${HOST:-$HOSTNAME}" "$PWD"
}
add-zsh-hook chpwd _print_osc7
_print_osc7
# }}}

# 10. Local Overrides -> zsh-conf/custom.zsh (gitignored secrets & host overrides) {{{
[[ -f "$ZDOTDIR/zsh-conf/custom.zsh" ]] && source "$ZDOTDIR/zsh-conf/custom.zsh"
# }}}

# zprof
## vim: foldmethod=marker foldlevel=0
