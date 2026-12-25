# ==============================================================================
# Zsh Completion System
# ==============================================================================
# Sourced by .zshrc BEFORE fzf.zsh (fzf-tab) and shell tools (zoxide, wt).
# Sets up fpath, baseline completion styles (overridden by fzf-tab when active),
# and cached compinit. Regenerate static completions via `update_zsh_completions`.
# ==============================================================================

## 1. Completion search paths (fpath)
USERPLUGINS+=(https://github.com/zsh-users/zsh-completions)

typeset -a _completion_fpath=(
	"$ZDOTDIR/zsh-completions"
	"$USERPLUGINSHOME/zsh-completions/src"
)
if [[ "$OS" == darwin ]]; then
	typeset _brew_prefix="${HOMEBREW_RESOLVED_PREFIX:-${HOMEBREW_PREFIX:-}}"
	if [[ -z "$_brew_prefix" ]]; then
		if [[ -d /opt/homebrew ]]; then
			_brew_prefix=/opt/homebrew
		elif [[ -d /usr/local/Homebrew || -x /usr/local/bin/brew ]]; then
			_brew_prefix=/usr/local
		fi
	fi
	[[ -n "$_brew_prefix" && -d "$_brew_prefix/share/zsh/site-functions" ]] &&
		_completion_fpath+=("$_brew_prefix/share/zsh/site-functions")
	unset _brew_prefix
fi
fpath=($_completion_fpath $fpath)

## 2. Baseline completion styles (fallback native menu; fzf-tab overrides in fzf.zsh)
if (( ! $+functions[enable-fzf-tab] && ! $+widgets[fzf-completion] )); then
	setopt MENU_COMPLETE
	zmodload zsh/complist
	bindkey -M menuselect 'H' vi-backward-char
	bindkey -M menuselect 'K' vi-up-line-or-history
	bindkey -M menuselect 'J' vi-down-line-or-history
	bindkey -M menuselect 'L' vi-forward-char
	bindkey '^I' menu-complete
	[[ -n "${terminfo[kcbt]:-}" ]] && bindkey "$terminfo[kcbt]" reverse-menu-complete

	zstyle ':completion:*' menu select
	zstyle ':completion:*:descriptions' format '%F{blue}-- %d --%f'
fi

# Matching, grouping & feedback
zstyle ':completion:*' group-name ''
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' completer _extensions _complete _approximate
zstyle ':completion:*' matcher-list '' 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*:*:*:*:warnings'    format '%F{red}-- no matches found --%f'
zstyle ':completion:*:*:*:*:corrections' format '%F{yellow}!- %d (errors: %e) -!%f'
zstyle ':completion:*:*:*:*:messages'    format ' %F{purple} -- %d --%f'

# Command-specific rules
zstyle ':completion:*:(ssh|scp):*:hosts' hosts
zstyle ':completion:*:ssh:argument-1:'   tag-order hosts users
zstyle ':completion:*:scp:argument-rest:' tag-order hosts files users

zstyle ':completion:*:*:kill:*' command 'ps -u $USER -o pid,user,%cpu,tty,cputime,command'
zstyle ':completion:*:*:kill:*:processes' list-colors '=(#b) #([0-9]#)*=0=01;32'

## 3. Fast compinit (skip full scan unless completion dirs or generated _* files are newer than .zcompdump)
autoload -U +X compinit
typeset _zcompdump="$ZDOTDIR/.zcompdump"
typeset -i _zcompdump_stale=0
if [[ ! -f "$_zcompdump" ]]; then
	_zcompdump_stale=1
else
	typeset _completion_path
	# Check directory mtimes (catches Homebrew / plugin additions in O(1))
	for _completion_path in "${_completion_fpath[@]}"; do
		if [[ -d "$_completion_path" && "$_completion_path" -nt "$_zcompdump" ]]; then
			_zcompdump_stale=1
			break
		fi
	done
	# Check individual generated files (catches in-place overwrites)
	if ((! _zcompdump_stale)); then
		for _completion_path in "$ZDOTDIR"/zsh-completions/_*(N); do
			if [[ "$_completion_path" -nt "$_zcompdump" ]]; then
				_zcompdump_stale=1
				break
			fi
		done
	fi
fi

if ((_zcompdump_stale)); then
	# compinit reuses an existing dump when the file count and zsh version match,
	# even if a completion file changed in place. Drop the dump so this scan rebuilds it.
	rm -f "$_zcompdump" "$_zcompdump.zwc"
	compinit -d "$_zcompdump"
else
	compinit -C -d "$_zcompdump"
fi
unset _completion_fpath _zcompdump _zcompdump_stale _completion_path

## 3.1 Command-specific completion extensions
[[ -f "$ZDOTDIR/gh-completion.zsh" ]] && source "$ZDOTDIR/gh-completion.zsh"

## 4. Manual maintenance: regenerate static completion files
update_zsh_completions() {
	emulate -L zsh

	local completion_dir="$ZDOTDIR/zsh-completions"
	local cargo_completion dest tmp
	local -i failed=0
	mkdir -p "$completion_dir"

	_zsh_write_completion() {
		dest="$1"
		shift
		tmp="$(mktemp "$completion_dir/.completion.XXXXXXXX")" || return 1
		if "$@" >"$tmp" && [[ -s "$tmp" ]]; then
			mv -f "$tmp" "$dest"
		else
			rm -f "$tmp"
			return 1
		fi
	}

	_zsh_generate_completion() {
		local dest="$1"
		shift
		_zsh_write_completion "$dest" "$@" || failed=1
	}

	(($+commands[gh]))         && _zsh_generate_completion "$completion_dir/_gh" gh completion -s zsh
	if (($+commands[jj])); then
		if _zsh_write_completion "$completion_dir/_jj" env COMPLETE=zsh jj; then
			print -r -- '[[ "$funcstack[1]" == "_jj" ]] && _clap_dynamic_completer_jj "$@"' >>"$completion_dir/_jj"
		else
			failed=1
		fi
	fi
	(($+commands[git-absorb])) && _zsh_generate_completion "$completion_dir/_git-absorb" git-absorb --gen-completions zsh
	(($+commands[just]))       && _zsh_generate_completion "$completion_dir/_just" just --completions=zsh
	(($+commands[starship]))   && _zsh_generate_completion "$completion_dir/_starship" starship completions zsh
	(($+commands[kubectl]))    && _zsh_generate_completion "$completion_dir/_kubectl" kubectl completion zsh
	(($+commands[kind]))       && _zsh_generate_completion "$completion_dir/_kind" kind completion zsh
	(($+commands[rustup]))     && _zsh_generate_completion "$completion_dir/_rustup" rustup completions zsh
	(($+commands[uv]))         && _zsh_generate_completion "$completion_dir/_uv" uv generate-shell-completion zsh
	(($+commands[uvx]))        && _zsh_generate_completion "$completion_dir/_uvx" uvx --generate-shell-completion zsh
	(($+commands[kaf]))        && _zsh_generate_completion "$completion_dir/_kaf" kaf completion zsh
	(($+commands[docker]))     && _zsh_generate_completion "$completion_dir/_docker" docker completion zsh

	if (($+commands[bun])); then
		if _zsh_write_completion "$completion_dir/_bun" env SHELL=zsh bun completions; then
			local bun_completion="$(<"$completion_dir/_bun")"
			# Upstream bun completions execute history entries as a command. Filter them instead.
			bun_completion=${bun_completion//'exact=($($inexact | grep -E "^$words[$CURRENT]"))'/'exact=(${(M)inexact:#${words[CURRENT]}*})'}
			if [[ "$bun_completion" != *'funcstack[1]'* ]]; then
				bun_completion+=$'\n[[ "$funcstack[1]" == "_bun" ]] && _bun "$@"\n'
			fi
			print -r -- "$bun_completion" >"$completion_dir/_bun"
		else
			failed=1
		fi
	fi

	if (($+commands[rustc])); then
		cargo_completion="$(rustc --print sysroot)/share/zsh/site-functions/_cargo"
		[[ -f "$cargo_completion" ]] && cp "$cargo_completion" "$completion_dir/_cargo"
	fi

	if (($+commands[aws_completer])); then
		cat <<-'EOF' >"$completion_dir/_aws"
		#compdef aws
		_aws_s3_candidates() {
			local current=$1
			if [[ -z "$current" || "$current" == s3://* && "$current" != s3://*/* ]]; then
				local bucket_prefix=${current#s3://}
				aws s3api list-buckets --query 'Buckets[].Name' --output text 2>/dev/null |
					tr '\t' '\n' |
					awk -v bucket_prefix="$bucket_prefix" '
						NF {
							if (bucket_prefix == "" || index($1, bucket_prefix) == 1) {
								print "s3://" $1 "/"
							}
						}
					'
				return
			fi
			local remainder=${current#s3://}
			local bucket=${remainder%%/*}
			local key_prefix=${remainder#*/}
			local parent_prefix="" name_prefix=""
			[[ -n "$bucket" && "$remainder" != "$bucket" ]] || return 0
			if [[ "$key_prefix" == */ ]]; then
				parent_prefix=$key_prefix
			elif [[ "$key_prefix" == */* ]]; then
				parent_prefix="${key_prefix%/*}/"
				name_prefix="${key_prefix##*/}"
			else
				name_prefix=$key_prefix
			fi
			aws s3 ls "s3://$bucket/${parent_prefix}" 2>/dev/null |
				awk -v bucket="$bucket" -v parent_prefix="$parent_prefix" -v name_prefix="$name_prefix" '
					/^[[:space:]]*PRE[[:space:]]+/ {
						entry = $0
						sub(/^[[:space:]]*PRE[[:space:]]+/, "", entry)
						if (name_prefix == "" || index(entry, name_prefix) == 1) {
							print "s3://" bucket "/" parent_prefix entry
						}
						next
					}
					NF {
						entry = $0
						sub(/^[0-9-]+[[:space:]][0-9:]+[[:space:]]+[0-9]+[[:space:]]+/, "", entry)
						if (entry != "" && (name_prefix == "" || index(entry, name_prefix) == 1)) {
							print "s3://" bucket "/" parent_prefix entry
						}
					}
					'
		}
		_aws() {
			local cur=${words[CURRENT]}
			local cmd=${words[2]-} sub=${words[3]-}
			local -a matches prev
			local token
			if [[ "$cmd" == s3 ]]; then
				case "$sub" in
				ls|mb|presign|rb|rm)
					if [[ -z "$cur" || "$cur" == s3://* ]]; then
						matches=(${(f)"$(_aws_s3_candidates "$cur")"})
						(( ${#matches} )) && compadd -Q -a matches && return
					fi
					;;
				cp|mv|sync)
					for token in "${words[@]:3}"; do
						[[ "$token" == --* || "$token" == "$cur" ]] && continue
						prev+=("$token")
					done
					if [[ "$cur" == s3://* ]] || { (( ${#prev} >= 1 )) && [[ "${prev[1]}" != s3://* ]]; }; then
						matches=(${(f)"$(_aws_s3_candidates "$cur")"})
						(( ${#matches} )) && compadd -Q -a matches && return
					fi
					;;
				esac
			fi
			matches=(${(f)"$(COMP_LINE="$BUFFER" COMP_POINT="$CURSOR" aws_completer 2>/dev/null)"})
			matches=(${matches[@]% })
			(( ${#matches} )) && compadd -Q -a matches
		}
		[[ "$funcstack[1]" == "_aws" ]] && _aws "$@"
		EOF
	fi

	rm -f "$completion_dir/_wt" "$completion_dir/wt.zsh"
	rm -f "$ZDOTDIR/.zcompdump" "$ZDOTDIR/.zcompdump.zwc"
	unfunction _zsh_write_completion _zsh_generate_completion 2>/dev/null
	return $failed
}
