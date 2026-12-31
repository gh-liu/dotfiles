# ==============================================================================
# FZF & fzf-tab Configuration
# ==============================================================================
# Keybindings:
#   <Tab>      Normal completion via fzf-tab (with live previews)
#   ,,<Tab>    FZF trigger completion (files, directories, processes, env vars)
#   Ctrl-T     Insert selected file(s) with bat/ls preview
#   Alt-C      cd into selected directory with ls preview
#   Ctrl-R     Search command history (Ctrl-Y copies command, Ctrl-/ toggles preview)
#
# Inside fzf:
#   Ctrl-/     Toggle preview window
#   Ctrl-U/D   Scroll preview half-page up / down
#   < / >      Switch completion group in fzf-tab
# ==============================================================================

export FZF_COMPLETION_TRIGGER=',,'

_fzf_version_at_least() {
	local raw=${"$(fzf --version 2>/dev/null)"%% *}
	local -a have=(${(s:.:)raw}) need=(${(s:.:)1})
	local i
	[[ -n "$raw" ]] || return 1
	for i in 1 2 3; do
		(( ${have[i]:-0} > ${need[i]:-0} )) && return 0
		(( ${have[i]:-0} < ${need[i]:-0} )) && return 1
	done
	return 0
}

## 1. Global appearance & navigation (Nord theme)
typeset -a _fzf_default_opts=(
	# Layout
	--height 50%
	--layout=reverse
	--border=rounded

	# Shared preview navigation
	--bind="ctrl-/:toggle-preview,ctrl-u:preview-half-page-up,ctrl-d:preview-half-page-down"

	# Nord palette (bg+:#3b4252 highlights the focused line)
	--color="fg:#e5e9f0,bg:#2e3440,hl:#81a1c1"
	--color="fg+:#eceff4,bg+:#3b4252,hl+:#88c0d0"
	--color="info:#ebcb8b,prompt:#bf616a,pointer:#b48ead"
	--color="marker:#a3be8b,spinner:#b48ead,header:#88c0d0"
	--color="border:#4c566a,gutter:#2e3440"
)
# --info=inline-right requires fzf >= 0.42
if (( $+commands[fzf] )) && _fzf_version_at_least 0.42; then
	_fzf_default_opts+=(--info=inline-right)
fi
export FZF_DEFAULT_OPTS="${_fzf_default_opts[*]}"
unset _fzf_default_opts

## 2. File & directory generators (use `fd` so .gitignore is respected)
if (( $+commands[fd] )); then
	export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git'
	export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
	export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git'

	_fzf_compgen_path() {
		fd --color never --hidden --follow --exclude ".git" . "$1"
	}
	_fzf_compgen_dir() {
		fd --type d --color never --hidden --follow --exclude ".git" . "$1"
	}
fi

## 3. Shared preview helper & per-widget options
_fzf_file_preview_for() {
	local p=$1
	if (( $+commands[bat] )); then
		print -r -- "if [[ -d ${p} ]]; then ls -la ${p}; elif [[ -f ${p} ]]; then bat --color=always --style=numbers --line-range=:200 ${p} 2>/dev/null || head -n 200 ${p}; fi"
	else
		print -r -- "if [[ -d ${p} ]]; then ls -la ${p}; elif [[ -f ${p} ]]; then head -n 200 ${p}; fi"
	fi
}
_fzf_file_preview="$(_fzf_file_preview_for '{}')"
_ftb_file_preview="$(_fzf_file_preview_for '$realpath')"

# Ctrl-T: file picker
export FZF_CTRL_T_OPTS="--preview '$_fzf_file_preview' --preview-window='right:55%:border-left'"

# Alt-C: directory jumper
export FZF_ALT_C_OPTS="--preview 'ls -la {}' --preview-window='right:50%:border-left'"

# Ctrl-R: history search. Use printf so backslashes in commands stay literal.
if (( $+commands[pbcopy] )); then
	export FZF_CTRL_R_OPTS="\
--preview 'printf \"%s\\n\" {}' --preview-window='down:3:hidden:wrap' \
--bind='ctrl-/:toggle-preview' \
--bind='ctrl-y:execute-silent(printf %s {2..} | pbcopy)+abort' \
--header='CTRL-Y: copy | CTRL-/: preview'"
else
	export FZF_CTRL_R_OPTS="\
--preview 'printf \"%s\\n\" {}' --preview-window='down:3:hidden:wrap' \
--bind='ctrl-/:toggle-preview' \
--header='CTRL-/: preview'"
fi

# ,,<Tab>: command-aware previews. Honor FZF_TMUX the same way fzf's own completion does.
_fzf_run() {
	if [[ -n "${TMUX_PANE:-}" ]] && { [[ "${FZF_TMUX:-0}" != 0 ]] || [[ -n "${FZF_TMUX_OPTS:-}" ]] }; then
		if [[ -n "${FZF_TMUX_OPTS:-}" ]]; then
			fzf-tmux ${(Q)${(Z+n+)FZF_TMUX_OPTS}} -- "$@"
		else
			fzf-tmux -d ${FZF_TMUX_HEIGHT:-40%} -- "$@"
		fi
	else
		fzf "$@"
	fi
}
_fzf_comprun() {
	local command=$1
	shift
	case "$command" in
	cd)           _fzf_run --preview 'ls -la {}' "$@" ;;
	export|unset) _fzf_run --preview "eval 'echo \$'{}" "$@" ;;
	ssh)          _fzf_run --preview 'dig +short {}' "$@" ;;
	*)            _fzf_run --preview "$_fzf_file_preview" "$@" ;;
	esac
}

## 4. fzf-tab (replace default <Tab> completion menu with fzf)
# Must load AFTER compinit and vi-mode, and BEFORE autosuggestions / syntax-highlighting.
# Requires the fzf binary; otherwise keep the native completion menu from completion.zsh.
USERPLUGINS+=(https://github.com/Aloxaf/fzf-tab)

if [[ -f "$USERPLUGINSHOME/fzf-tab/fzf-tab.plugin.zsh" ]] && (( $+commands[fzf] )) && _fzf_version_at_least 0.48; then
	unsetopt MENU_COMPLETE
	zstyle ':completion:*' menu no
	zstyle ':completion:*:descriptions' format '[%d]'

	(( $+functions[enable-fzf-tab] )) || source "$USERPLUGINSHOME/fzf-tab/fzf-tab.plugin.zsh"

	zstyle ':fzf-tab:*' use-fzf-default-opts yes
	# Account for --border=rounded (2 extra lines) and keep previews usable on small lists.
	zstyle ':fzf-tab:*' fzf-pad 4
	zstyle ':fzf-tab:*' fzf-min-height 15
	zstyle ':fzf-tab:*' switch-group '<' '>'

	zstyle ':fzf-tab:complete:cd:*'          fzf-preview 'ls -la $realpath 2>/dev/null'
	zstyle ':fzf-tab:complete:__zoxide_z:*'  fzf-preview 'ls -la $realpath 2>/dev/null'
	zstyle ':fzf-tab:complete:(cat|bat|nvim|vim|e|less|head|tail|rm|cp|mv):*' fzf-preview "$_ftb_file_preview"
	zstyle ':fzf-tab:complete:(kill|ps):argument-rest' fzf-preview \
		'[[ $group == "[process ID]" ]] && ps -p $word -o pid,ppid,user,%cpu,%mem,etime,command'
	zstyle ':fzf-tab:complete:(kill|ps):argument-rest' fzf-flags --preview-window=down:3:wrap
	zstyle ':fzf-tab:complete:(kill|ps):argument-rest' fzf-pad 9
	zstyle ':fzf-tab:complete:git-(add|diff|restore):*' fzf-preview \
		'git diff --color=always -- $word 2>/dev/null | head -n 200'
	zstyle ':fzf-tab:complete:git-(log|show|checkout|switch):*' fzf-preview \
		'git log --oneline --graph --color=always -n 30 $word 2>/dev/null || ls -la $realpath 2>/dev/null'
	zstyle ':fzf-tab:complete:gh:*' fzf-preview \
		'[[ $word == <-> && -r "${GH_PR_PREVIEW_FILE:-}" ]] && awk -F "\t" -v id="$word" '\''$1 == id { printf "PR #%s (%s)\nAuthor:  %s\nBranch:  %s\nUpdated: %s\n\n%s\n", $1, $2, $3, $4, $5, $6; exit }'\'' "$GH_PR_PREVIEW_FILE"'
fi
unset _ftb_file_preview

## 5. Shell keybindings & trigger completion (Ctrl-T, Alt-C, Ctrl-R, ,,<Tab>)
# fzf --zsh requires fzf >= 0.48
if [[ -z "${FZF_SHELL_INITIALIZED:-}" ]] && (( $+commands[fzf] )) && _fzf_version_at_least 0.48 && [[ -o interactive ]] && [[ -t 0 && -t 1 ]]; then
	source <(fzf --zsh)
	typeset -g FZF_SHELL_INITIALIZED=1
fi
unset -f _fzf_version_at_least
