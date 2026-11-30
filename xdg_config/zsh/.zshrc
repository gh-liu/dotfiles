# time  zsh -i -c exit
# NOTE: uncomment below line for profile
# zmodload zsh/zprof

# `typeset -U` keeps array entries unique, useful for PATH/FPATH.
typeset -U path fpath # keep path/fpath unique
autoload -Uz add-zsh-hook

# 1. env vars{{{
if [[ -z "${OS}" ]]; then
	export OS="${$(uname -s):l}"
fi
if [[ -z "${ARCH}" ]]; then
	export ARCH="${$(uname -m):l}"
fi
if [[ -z "${HOSTIP}" ]]; then
	if [[ $OS == darwin ]]; then
		export HOSTIP="$(ipconfig getifaddr en0)"
	fi
	if [[ $OS == linux ]]; then
		export HOSTIP="$(hostname -I | awk '{print $1}')"
	fi
fi
export LIU_ENV="$HOME/env"
export LIU_DEV="$HOME/dev"
export LIU_TOOLS="$HOME/tools"
## sys
export SHELL="${commands[zsh]:-${SHELL:-/bin/zsh}}"
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8
export EDITOR=nvim
export MANPAGER='nvim +Man!'
# https://github.com/neovim/neovim/wiki/FAQ#colors-arent-displayed-correctly
# export TERM=xterm-256color
path+=("$HOME/bin" "$HOME/.local/bin")
# }}}

# 2. git{{{
alias g-repo="git config user.name gh-liu && git config user.email liugh.cs@gmail.com"
alias g="git"
alias gco='git checkout'
alias gcb='git checkout -b'
alias gcl='git clone '
alias ggl='git pull '
alias ggp='git push '
alias gst='git status'
alias gbd='git branch -D '
alias gbD='git push origin -d'
alias glog='git log --oneline --decorate --graph --pretty=format:"%C(auto)%h%d (%ci) %cn %s"'
alias gccs='git config credential.helper store'
## pretty git log
glogp() {
	HASH="%C(always,yellow)%h%C(always,reset)"
	RELATIVE_TIME="%C(always,green)%ar%C(always,reset)"
	AUTHOR="%C(always,bold blue)%an%C(always,reset)"
	REFS="%C(always,red)%d%C(always,reset)"
	SUBJECT="%s"
	FORMAT="$HASH $RELATIVE_TIME{$AUTHOR{$REFS $SUBJECT"
	git log --graph --pretty="tformat:$FORMAT" $* |
		column -t -s '{' |
		less -XRS --quit-if-one-screen
}
## [f]uzzy check[o]ut
fo() {
	git branch --no-color --sort=-committerdate --format='%(refname:short)' | fzf --header 'git checkout' | xargs git checkout
}
## [f]uzzy [r]emote check[o]ut
fro() {
	git branch --no-color --sort=-committerdate --format='%(refname:short)' --remote | fzf --header 'git checkout remote' | xargs git checkout -t
}
## [f]uzzy [p]ull request check[o]ut
fpo() {
	# gh pr list --author "@me" | fzf --header 'checkout PR' | awk '{print $(NF-5)}' | xargs git checkout
	gh pr list --limit 1000 | fzf --header 'checkout PR' | awk '{print $(1)}' | xargs gh pr checkout
}
## [f]uzzy gh [r]epo [c]lone
frc() {
	gh repo list --limit 1000 $1 | fzf --header 'clone repo' | awk '{print $(1)}' | xargs gh repo clone
}
# }}}

# 3. tmux{{{
alias f='ftmux'
ftmux() {
	if [[ ! -n $TMUX ]]; then
		# get the IDs
		ID="$(tmux list-sessions)"
		if [[ -z "$ID" ]]; then
			session=$(basename "$PWD")
			tmux new-session -s $session
		else
			create_new_session="Create New Session"
			ID="$ID\n${create_new_session}:"
			ID="$(echo $ID | fzf | cut -d: -f1)"
			if [[ "$ID" = "${create_new_session}" ]]; then
				printf "%s" "Enter session name: "
				read session
				if [ -z "$session" ]; then
					session=$(basename $(pwd))
				fi
				tmux new-session -s $session
			elif [[ -n "$ID" ]]; then
				printf '\033]777;tabbedx;set_tab_name;%s\007' "$ID"
				tmux attach-session -t "$ID"
			else
				: # Start terminal normally
			fi
		fi
	fi
}
alias fp='ftmuxp'
ftmuxp() {
	sessions="$(tmuxp ls)"
	session=$(echo "$sessions" | eval "fzf --header \"tmux sessions\"")
	[[ -z "$session" ]] && exit
	tmuxp load --yes $session >/dev/null
}
# }}}

# 4. alias, function{{{
alias .='cd .'
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias mkdir='mkdir -v'
alias mv='mv -v'
alias cp='cp -v'
alias rm='rm -v'
alias ln='ln -v'
alias cls='clear'
alias now='date +%s'
alias grep="grep --color"
alias ll='ls -F -a -l -h'
## function
alias cdf='cdfiledir '
function cdfiledir {
	[ $# -eq 0 ] && {
		echo "Usage: cdf <file-or-dir>" >&2
		return 1
	}
	cd "$(dirname -- "$1")"
}

alias extr='extract '
function extract {
	if [ -z "$1" ]; then
		echo "Usage: extract <path/file_name>.<zip|rar|bz2|gz|tar|tbz2|tgz|Z|7z|xz|ex|tar.bz2|tar.gz|tar.xz>"
	else
		if [ -f $1 ]; then
			case $1 in
			*.tar.bz2) tar xvjf $1 ;;
			*.tar.gz) tar xvzf $1 ;;
			*.tar.xz) tar xvJf $1 ;;
			*.lzma) unlzma $1 ;;
			*.bz2) bunzip2 $1 ;;
			*.rar) unrar x -ad $1 ;;
			*.gz) gunzip $1 ;;
			*.tar) tar xvf $1 ;;
			*.tbz2) tar xvjf $1 ;;
			*.tgz) tar xvzf $1 ;;
			*.zip) unzip $1 ;;
			*.Z) uncompress $1 ;;
			*.7z) 7z x $1 ;;
			*.xz) unxz $1 ;;
			*.exe) cabextract $1 ;;
			*) echo "extract: '$1' - unknown archive method" ;;
			esac
		else
			echo "$1 - file does not exist"
		fi
	fi
}

# bun i -g skills vercel-labs/agent-skills
alias skillsra="skills remove --all -g -y"
alias skillsua="skills update --all -g -y"

mdagent() {
	ln -svf $XDG_CONFIG_HOME/agents/AGENTS.md ~/.config/AGENT.md

	# https://developers.openai.com/codex/guides/agents-md
	ln -svf $XDG_CONFIG_HOME/agents/AGENTS.md $HOME/.codex/AGENTS.md
	# https://ampcode.com/manual#AGENTS.md
	ln -svf $XDG_CONFIG_HOME/agents/AGENTS.md $XDG_CONFIG_HOME/amp/AGENTS.md
	# https://pi.dev/docs/latest/usage#context-files
	ln -svf $XDG_CONFIG_HOME/agents/AGENTS.md $XDG_CONFIG_HOME/pi/agent/AGENTS.md
	# https://antigravity.google/docs/rules
	mkdir -p $HOME/.gemini/config
	ln -svf $XDG_CONFIG_HOME/agents/AGENTS.md $HOME/.gemini/config/AGENTS.md
}
# }}}

# 5. plugins{{{
declare -a USERPLUGINS
export USERPLUGINSHOME="$HOME/.zsh-plugins"
function update_zsh_plugins() {
	mkdir -p $USERPLUGINSHOME
	for plugin in "${USERPLUGINS[@]}"; do
		print $plugin
		name=${plugin##*/}
		pluginpath=$HOME/.zsh-plugins/$name
		# print $pluginpath
		git clone "$plugin" "$pluginpath" 2>/dev/null && echo 'Clone status: Success' || (
			cd "$pluginpath"
			git pull
		)
	done
}
# }}}
# 6. plugin: zsh-vi-mode{{{
WORDCHARS=${WORDCHARS//./}  # treat dot as a word separator for Ctrl-W
WORDCHARS=${WORDCHARS//\//} # treat slash as a word separator for path segments
## https://github.com/jeffreytse/zsh-vi-mode
USERPLUGINS+=(https://github.com/jeffreytse/zsh-vi-mode)
function zvm_config() {
	ZVM_VI_INSERT_ESCAPE_BINDKEY=jk

	ZVM_INSERT_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BEAM
	ZVM_NORMAL_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BLOCK
	# ZVM_NORMAL_MODE_CURSOR=$ZVM_CURSOR_BLINKING_BLOCK

	# https://github.com/jeffreytse/zsh-vi-mode?tab=readme-ov-file#custom-widgets-and-keybindings
	# zvm_bindkey <keymap> <keys> <widget>
	# NOTE: Run `cat` then press keys to see the codes your shortcut send
	zvm_bindkey viins '^[f' vi-forward-word
	zvm_bindkey viins '^[b' vi-backward-word
}
## disable in nvim terminal buffer
if [[ -z "${NVIM}" ]]; then
	function zvm_after_init() {
		bindkey -M viins '^R' fzf-history-widget
		bindkey -M vicmd '^R' fzf-history-widget
	}
	source "$HOME/.zsh-plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh"
fi
# }}}
# 6. plugin: zsh-autosuggestions{{{
## https://github.com/zsh-users/zsh-autosuggestions
USERPLUGINS+=(https://github.com/zsh-users/zsh-autosuggestions)
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=12
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
source "$USERPLUGINSHOME/zsh-autosuggestions/zsh-autosuggestions.zsh"
# bindkey '^l' forward-word
# }}}
# 6. plugin: zsh-syntax-highlighting{{{
## https://github.com/zsh-users/zsh-syntax-highlighting
## Lazy load to improve startup time (load after first prompt)
USERPLUGINS+=(https://github.com/zsh-users/zsh-syntax-highlighting)
_load_syntax_highlighting() {
	source "$USERPLUGINSHOME/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
	# Re-bind widgets if zsh-vi-mode is active
	[[ -n "${ZVM_VERSION}" ]] && zvm_bindkey viins '^[f' vi-forward-word && zvm_bindkey viins '^[b' vi-backward-word
	# Remove this hook after first execution
	add-zsh-hook -d precmd _load_syntax_highlighting
}
add-zsh-hook precmd _load_syntax_highlighting
# }}}

# 8. changing directories{{{
## https://zsh.sourceforge.io/Doc/Release/Options.html#Changing-Directories
setopt AUTO_PUSHD
setopt PUSHD_IGNORE_DUPS
setopt PUSHD_SILENT
# }}}
# 8. history{{{
## https://zsh.sourceforge.io/Doc/Release/Options.html#History
export HISTFILE=${ZDOTDIR:-$HOME}/.zsh_history
export HISTSIZE=100000
export SAVEHIST=100000
setopt INC_APPEND_HISTORY     # Immediately append to history file.
setopt EXTENDED_HISTORY       # Record timestamp in history.
setopt HIST_EXPIRE_DUPS_FIRST # Expire duplicate entries first when trimming history.
setopt HIST_IGNORE_DUPS       # Dont record an entry that was just recorded again.
setopt HIST_IGNORE_ALL_DUPS   # Delete old recorded entry if new entry is a duplicate.
setopt HIST_FIND_NO_DUPS      # Do not display a line previously found.
setopt HIST_IGNORE_SPACE      # Dont record an entry starting with a space.
setopt HIST_SAVE_NO_DUPS      # Dont write duplicate entries in the history file.
setopt SHARE_HISTORY          # Share history between all sessions.
unsetopt HIST_VERIFY          # Execute commands using history (e.g.: using !$) immediately
# setopt HIST_VERIFY # !!
# }}}
# 8. zle{{{
## https://zsh.sourceforge.io/Guide/zshguide04.html
## https://zsh.sourceforge.io/Doc/Release/Zsh-Line-Editor.html#Zle-Widgets
## man zshzle
# }}}
# 8. completion{{{
# }}}
# 8. functions{{{
## https://github.com/zsh-users/zsh/blob/master/Functions/Misc/zmv
autoload -Uz zmv
# }}}

# 7. lang: go{{{
export GO111MODULE=on
export GOROOT="$LIU_ENV/golang/go"
export GOPATH="$LIU_ENV/golang/gopath"
export GOBIN="$GOPATH/bin"
path+=("$GOBIN" "$GOROOT/bin")
## pprof
function gopprof() {
	go tool pprof -http="$HOSTIP:7788" -no_browser "$@"
}
## trace
function gotrace() {
	go tool trace -http="$HOSTIP:7799" "$@"
}
## test cover
function gocover() {
	local t
	t=$(mktemp -t)
	go test "${(@z)COVERFLAGS}" -coverprofile="$t" "$@" && go tool cover -func="$t" && unlink "$t"
}
# }}}
# 7. lang: python{{{
## uv: curl -LsSf https://astral.sh/uv/install.sh | sh
export UV_INSTALL_DIR="$LIU_ENV/python/uv"
export UV_TOOL_BIN_DIR="$LIU_ENV/python/bin"
path+=("$UV_INSTALL_DIR" "$UV_TOOL_BIN_DIR")
export UV_PYTHON_INSTALL_DIR="$LIU_ENV/python"
## venv activate
alias va=_venv
function _venv() {
	local venv_path=${1:=".venv"}
	if [ -d "$venv_path" ]; then
		source "$venv_path/bin/activate"
	else
		echo "Virtual environment not found: $venv_path"
		return 1
	fi
}
# }}}
# 7. lang: rust{{{
## rustup: curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
export RUSTUP_HOME="$LIU_ENV/rust/rustup"
## cargo
export CARGO_HOME="$LIU_ENV/rust/cargo"
export CARGO_BIN="$CARGO_HOME/bin"
path+=("$CARGO_BIN")
# }}}
# 7. lang: zig{{{
path+=("$LIU_ENV/ziglang/zig")
# }}}
# 7. lang: js{{{
export NVM_DIR="$HOME/env/nodejs/nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh" # This loads nvm
## bun: curl -fsSL https://bun.sh/install | bash
export BUN_INSTALL="$LIU_ENV/nodejs/bun"
path=("$BUN_INSTALL/bin" $path)
# bun completions
# https://github.com/oven-sh/bun/issues/11179#issuecomment-2151457758
# }}}
# 7. lang: swift{{{
export SWIFTLY_HOME_DIR=~/dev/swift
export SWIFTLY_BIN_DIR=~/dev/swift/bin
export SWIFTLY_TOOLCHAINS_DIR=~/dev/swift/toolchains
path=("$SWIFTLY_BIN_DIR" $path)
# }}}

# 9. tools: AS many tools install by lang, so let it at BOTTOM{{{
## brew: all the bins installed by brew should put after
if [[ "${OS:-}" == darwin ]]; then
	typeset _homebrew_prefix="${HOMEBREW_RESOLVED_PREFIX:-${HOMEBREW_PREFIX:-}}"
	if [[ -z "$_homebrew_prefix" ]]; then
		if [[ -d /opt/homebrew ]]; then
			_homebrew_prefix=/opt/homebrew
		elif [[ -d /usr/local ]]; then
			_homebrew_prefix=/usr/local
		fi
	fi
	[[ -d "$_homebrew_prefix/bin" ]] && path+=("$_homebrew_prefix/bin")
	export HOMEBREW_BUNDLE_FILE="$XDG_CONFIG_HOME/Brewfile"
	unset _homebrew_prefix
fi
## starship
# curl -sS https://starship.rs/install.sh | sh
export STARSHIP_CONFIG="$ZDOTDIR/starship/starship.toml"
(($+commands[starship])) && eval "$(starship init zsh)"
## direnv
# curl -sfL https://direnv.net/install.sh | bash
(($+commands[direnv])) && eval "$(direnv hook zsh)"
## zoxide
(($+commands[zoxide])) && eval "$(zoxide init zsh)" # must be added after compinit is called.

(($+commands[nvim])) && alias e=nvim
(($+commands[fd])) && alias find="fd"
(($+commands[eza])) && alias ls="eza"
(($+commands[bat])) && alias cat="bat --theme=\"Nord\" --style=\"changes\""
# wt config shell install zsh
(($+commands[wt])) && eval "$(wt config shell init zsh)"

# }}}

# 99. docker command{{{
# https://docs.confluent.io/kafka/operations-tools/kafka-tools.html
# https://kafka.apache.org/43/getting-started/
kafka() {
	script="$1"
	shift
	case "$script" in *.sh) ;; *) script="kafka-${script}.sh" ;; esac
	[ -n "${KAFKA_BOOTSTRAP_SERVER:-}" ] && set -- --bootstrap-server "$KAFKA_BOOTSTRAP_SERVER" "$@"
	docker run --rm -it --network host apache/kafka:4.2.0 "/opt/kafka/bin/${script}" "$@"
}
# }}}

# 999. misc{{{
# NOTE: `man zshmisc`, see `EXPANSION`
# %n     $USERNAME.
# %M     The full machine hostname.
# %~     Current working directory.
#
# https://www.x.org/docs/xterm/ctlseqs.pdf
# \e]2;balabala  -> Change Window Title to balabala
#
# https://zsh.sourceforge.io/Doc/Release/Functions.html
# precmd: Executed before each prompt.
# chpwd: Executed whenever the current working directory is changed.
precmd() {
	_set_title "$@"
}
## from: https://github.com/tpope/dotfiles/blob/30b0609c6bdc38eb607530d6a1b603dbfdc8a8ef/.zshrc#L52
_set_title() {
	case "$1" in
	*install*)
		hash -r
		;;
	esac
	print -Pn '\e]1;%l@%m${1+*}\a'
	print -Pn '\e]2;%n@%m:%~'
	if [ -n "$1" ]; then
		print -Pnr ' (%24>..>$1%>>)' | tr '\0-\037' '?'
	fi
	print -Pn " [%l]\a"
}

print_osc7() {
	printf '\033]7;file://%s%s\033\\' "${HOST:-$HOSTNAME}" "$PWD"
}
# autoload -Uz add-zsh-hook
add-zsh-hook chpwd print_osc7
print_osc7

PROMPT=$'%{\033]133;A\007%}'"$PROMPT"

path+=("$XDG_CONFIG_HOME/bin")
[ -f "$ZDOTDIR/zsh-conf/custom.zsh" ] && source "$ZDOTDIR/zsh-conf/custom.zsh"

source "$ZDOTDIR/completion.zsh"
source "$ZDOTDIR/fzf.zsh" # !make sure fzf after completion, cause use <tab> for ,, completion
# }}}

# 9999. LLM {{{
# curl -fsSL https://pi.dev/install.sh | bash
# https://pi.dev/docs/latest/usage#environment-variables
export PI_CODING_AGENT_DIR=$XDG_CONFIG_HOME/pi/agent
# function update_llm_clis() {
# curl -fsSL https://claude.ai/install.sh | bash
# curl -fsSL https://chatgpt.com/codex/install.sh | bash
# curl -fsSL https://ampcode.com/install.sh | bash
# curl -fsSL https://opencode.ai/install | bash
# curl -fsSL https://fx.sh/setup.sh | bash
# }
# #claude
# export ANTHROPIC_API_KEY=""
# export ANTHROPIC_BASE_URL=""
# export ANTHROPIC_MODEL=
# export ANTHROPIC_SMALL_FAST_MODEL=
# #openai
# export OPENAI_API_KEY=""
# export OPENAI_BASE_URL=""
# #deepseek
# export DEEPSEEK_API_KEY=""
# #gemini
# export GOOGLE_GEMINI_BASE_URL=""
# export GEMINI_API_KEY=""
# }}}

# NOTE: uncomment below line for profile
# zprof

## vim: foldmethod=marker foldlevel=0
