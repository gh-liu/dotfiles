# ==============================================================================
# gh completion extension
# ==============================================================================
# Official `_gh` forwards `gh __complete`, which returns subcommands and flags
# but no pull requests. This wrapper adds PR numbers only where a command
# accepts a PR selector, then falls back to `_gh`.
# Loaded by completion.zsh after compinit.
# ==============================================================================

(( $+commands[gh] )) || return 0

typeset -gA _gh_pr_cache _gh_pr_cache_at

_gh_flag_takes_value() {
	case "$1" in
	-R|--repo|-b|--branch|--worktree|-t|--title|-F|--body-file|-a|--assignee|-r|--reviewer|-l|--label|-m|--milestone|-p|--project|--jq|--template|-q)
		return 0
		;;
	esac
	return 1
}

# Print "<state>\t<repo>" when CURRENT is a PR selector, otherwise return 1.
_gh_pr_selector() {
	local -a positional
	local word repo="${GH_REPO:-}"
	local i skip=0

	[[ "${words[CURRENT]}" != -* ]] || return 1

	for (( i = 2; i < CURRENT; i++ )); do
		word="${words[i]}"
		if (( skip )); then
			case "${words[i-1]}" in
			-R|--repo) repo="$word" ;;
			esac
			skip=0
			continue
		fi
		case "$word" in
		--repo=*) repo="${word#--repo=}" ;;
		-R?*) repo="${word#-R}" ;;
		--*=*) ;;
		-R|--repo)
			skip=1
			;;
		-*)
			_gh_flag_takes_value "$word" && skip=1
			;;
		*)
			positional+=("$word")
			;;
		esac
	done

	# CURRENT is the value of a flag such as `--repo` or `--branch`.
	(( skip )) && return 1

	local state=""
	if (( ${#positional} == 1 )) && [[ "${positional[1]}" == co ]]; then
		state=open
	elif (( ${#positional} == 2 )) && [[ "${positional[1]}" == pr ]]; then
		case "${positional[2]}" in
		co|checkout|checks|close|merge|ready|review|revert|update-branch) state=open ;;
		reopen) state=closed ;;
		comment|diff|edit|lock|unlock|view) state=all ;;
		*) return 1 ;;
		esac
	else
		return 1
	fi

	print -r -- "$state"$'\t'"$repo"
}

# Populate `_gh_pr_rows` in the current shell so the 30s cache persists across <Tab> presses.
_gh_pr_fetch() {
	local state=$1 repo=$2
	local key now
	local -a cmd

	_gh_pr_rows=()
	zmodload zsh/datetime
	now=$EPOCHSECONDS
	key="${repo:-$PWD}|$state"
	if [[ -n "${_gh_pr_cache[$key]:-}" ]] && (( now - ${_gh_pr_cache_at[$key]:-0} < 30 )); then
		_gh_pr_rows=(${(f)_gh_pr_cache[$key]})
		return 0
	fi

	cmd=(gh pr list --state "$state" --limit 30 --json number,title,state,author,headRefName,updatedAt,isDraft)
	[[ -n "$repo" ]] && cmd+=(--repo "$repo")
	_gh_pr_rows=(${(f)"$( "${cmd[@]}" --jq '.[] | [
		(.number | tostring),
		(if .isDraft then "DRAFT" else .state end),
		(.author.login // ""),
		(.headRefName // ""),
		((.updatedAt // "") | sub("T.*"; "")),
		((.title // "") | gsub("[\r\n\t]+"; " "))
	] | join("\t")' 2>/dev/null )"})
	(( ${#_gh_pr_rows} )) || return 1
	_gh_pr_cache[$key]=${(F)_gh_pr_rows}
	_gh_pr_cache_at[$key]=$now
}

_gh_fallback() {
	_gh "$@"
	local ret=$?
	# Official `_gh` runs `compdef _gh gh` on first autoload; re-pin our wrapper.
	compdef _gh_complete gh
	return $ret
}

_gh_complete() {
	local context state repo
	context="$(_gh_pr_selector)" || {
		_gh_fallback "$@"
		return
	}
	state="${context%%$'\t'*}"
	repo="${context#*$'\t'}"

	local -a _gh_pr_rows nums disp
	_gh_pr_fetch "$state" "$repo" || return 1

	export GH_PR_PREVIEW_FILE="${TMPDIR:-/tmp}/zsh-gh-pr-preview-${UID}.tsv"
	(umask 077 && print -rl -- "${_gh_pr_rows[@]}" >| "$GH_PR_PREVIEW_FILE")

	local row number pr_state author branch updated title
	local prefix="${words[CURRENT]}"
	for row in "${_gh_pr_rows[@]}"; do
		IFS=$'\t' read -r number pr_state author branch updated title <<< "$row"
		[[ -n "$prefix" && "$number" != ${prefix}* ]] && continue
		nums+=("$number")
		disp+=("$number  $pr_state  $title")
	done

	if (( ${#nums} )); then
		# Open fzf-tab immediately on first <Tab> instead of stopping at a shared
		# numeric prefix (e.g. "43" when recent PRs are all 43xxx).
		(( ${#nums} > 1 )) && compstate[list]=force
		compadd -V 'pull-requests' -Q -d disp -a nums
		return 0
	fi
	# Do not fall back to `_gh` here: it returns ShellCompDirectiveDefault,
	# which causes Zsh to suggest local files when a repo has no matching PRs.
	return 1
}

autoload -Uz +X _gh 2>/dev/null
zstyle ':completion:*:gh:*' sort false
compdef _gh_complete gh
