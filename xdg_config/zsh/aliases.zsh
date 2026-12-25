# ==============================================================================
# Aliases & Helpers — collapse all folds (`zM`) for a quick index
# ==============================================================================
# Order-independent and safe to re-source anytime: `source $ZDOTDIR/aliases.zsh`
# ==============================================================================

# 1. Coreutils & Navigation (cd, ll, cdf, extr, modern CLI: e/find/ls/cat) {{{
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
alias grep='grep --color'
alias ll='ls -F -a -l -h'

# Modern CLI replacements
(($+commands[nvim])) && alias e=nvim
(($+commands[fd])) && alias find='fd'
(($+commands[eza])) && alias ls='eza'
(($+commands[bat])) && alias cat='bat --theme="Nord" --style="changes"'

alias cdf='cdfiledir '
cdfiledir() {
	if (($# == 0)); then
		echo "Usage: cdf <file-or-dir>" >&2
		return 1
	fi
	cd "$(dirname -- "$1")"
}

alias extr='extract '
extract() {
	if [[ -z "${1:-}" ]]; then
		echo "Usage: extract <archive>" >&2
		return 1
	fi
	if [[ ! -f "$1" ]]; then
		echo "extract: '$1' does not exist" >&2
		return 1
	fi
	case "$1" in
	*.tar.bz2) tar xvjf "$1" ;;
	*.tar.gz) tar xvzf "$1" ;;
	*.tar.xz) tar xvJf "$1" ;;
	*.lzma) unlzma "$1" ;;
	*.bz2) bunzip2 "$1" ;;
	*.rar) unrar x -ad "$1" ;;
	*.gz) gunzip "$1" ;;
	*.tar) tar xvf "$1" ;;
	*.tbz2) tar xvjf "$1" ;;
	*.tgz) tar xvzf "$1" ;;
	*.zip) unzip "$1" ;;
	*.Z) uncompress "$1" ;;
	*.7z) 7z x "$1" ;;
	*.xz) unxz "$1" ;;
	*.exe) cabextract "$1" ;;
	*)
		echo "extract: '$1' - unknown archive method" >&2; return 1
		;;
	esac
}
# }}}

# 2. Git (g, gco, gcb, gst, glog/glogp, fzf: fo/fro) {{{
alias g='git'
alias gco='git checkout'
alias gcb='git checkout -b'
alias gcl='git clone '
alias ggl='git pull '
alias ggp='git push '
alias gst='git status'
alias gbd='git branch -D '
alias gbD='git push origin -d'
alias gccs='git config credential.helper store'
alias g-repo='git config user.name gh-liu && git config user.email liugh.cs@gmail.com'
alias glog='git log --oneline --decorate --graph --pretty=format:"%C(auto)%h%d (%ci) %cn %s"'

glogp() {
	local HASH="%C(always,yellow)%h%C(always,reset)"
	local RELATIVE_TIME="%C(always,green)%ar%C(always,reset)"
	local AUTHOR="%C(always,bold blue)%an%C(always,reset)"
	local REFS="%C(always,red)%d%C(always,reset)"
	local FORMAT="$HASH $RELATIVE_TIME{$AUTHOR{$REFS %s"
	git log --graph --pretty="tformat:$FORMAT" "$@" |
		column -t -s '{' |
		less -XRS --quit-if-one-screen
}

fo() { # [f]uzzy check[o]ut local branch
	local branch
	branch=$(git branch --no-color --sort=-committerdate --format='%(refname:short)' |
		fzf --header 'git checkout' --preview 'git log --oneline --graph --color=always -n 30 {}')
	[[ -n "$branch" ]] && git checkout "$branch"
}

fro() { # [f]uzzy [r]emote check[o]ut
	local branch
	branch=$(git branch --no-color --sort=-committerdate --format='%(refname:short)' --remote |
		fzf --header 'git checkout remote' --preview 'git log --oneline --graph --color=always -n 30 {}')
	[[ -n "$branch" ]] && git checkout -t "$branch"
}
# }}}

# 3. GitHub CLI / gh (fzf: fpo, frc) {{{
fpo() { # [f]uzzy [p]ull request check[o]ut
	local pr
	pr=$(gh pr list --limit 1000 |
		fzf --header 'checkout PR' --preview 'gh pr view {1}' |
		awk '{print $1}')
	[[ -n "$pr" ]] && gh pr checkout "$pr"
}

frc() { # [f]uzzy gh [r]epo [c]lone
	local repo
	repo=$(gh repo list --limit 1000 ${1:+"$1"} |
		fzf --header 'clone repo' --preview 'gh repo view {1}' |
		awk '{print $1}')
	[[ -n "$repo" ]] && gh repo clone "$repo"
}
# }}}

# 4. Tmux & tmuxp (f/ftmux, fp/ftmuxp) {{{
alias f='ftmux'
ftmux() {
	[[ -n "${TMUX:-}" ]] && return 0

	local sessions session create_new_session="Create New Session"
	sessions="$(tmux list-sessions 2>/dev/null)"
	if [[ -z "$sessions" ]]; then
		tmux new-session -s "$(basename "$PWD")"
		return
	fi

	session=$(printf '%s\n%s:\n' "$sessions" "$create_new_session" | fzf --header 'tmux sessions' | cut -d: -f1)
	if [[ "$session" == "$create_new_session" ]]; then
		printf '%s' "Enter session name: "
		read -r session
		[[ -z "$session" ]] && session=$(basename "$PWD")
		tmux new-session -s "$session"
	elif [[ -n "$session" ]]; then
		printf '\033]777;tabbedx;set_tab_name;%s\007' "$session"
		tmux attach-session -t "$session"
	fi
}

alias fp='ftmuxp'
ftmuxp() {
	local session
	session=$(tmuxp ls | fzf --header 'tmuxp sessions')
	[[ -z "$session" ]] && return 0
	tmuxp load --yes "$session" >/dev/null
}
# }}}

# 5. Language: Go (gopprof, gotrace, gocover) {{{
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

# 6. Language: Python (va/_venv) {{{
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

# 7. Docker & Ops (kafka) {{{
kafka() {
	local script="$1"
	shift
	case "$script" in *.sh) ;; *) script="kafka-${script}.sh" ;; esac
	[[ -n "${KAFKA_BOOTSTRAP_SERVER:-}" ]] && set -- --bootstrap-server "$KAFKA_BOOTSTRAP_SERVER" "$@"
	docker run --rm -it --network host apache/kafka:4.2.0 "/opt/kafka/bin/${script}" "$@"
}
# }}}

# 8. Dotfiles & Maintenance (mdagent, skillsra/skillsua, update_zsh_plugins) {{{
alias skillsra='skills remove --all -g -y'
alias skillsua='skills update --all -g -y'

mdagent() { make -C "$XDG_CONFIG_HOME/.." agents; }

update_zsh_plugins() {
	mkdir -p "$USERPLUGINSHOME"
	local plugin name pluginpath
	for plugin in "${USERPLUGINS[@]}"; do
		print -- "$plugin"
		name="${plugin##*/}"
		pluginpath="$USERPLUGINSHOME/$name"
		if [[ -d "$pluginpath/.git" ]]; then
			git -C "$pluginpath" pull --ff-only
		else
			git clone --depth=1 "$plugin" "$pluginpath"
		fi
	done
}
# }}}

## vim: foldmethod=marker foldlevel=0
