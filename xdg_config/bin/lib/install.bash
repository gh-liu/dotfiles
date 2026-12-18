# shellcheck shell=bash
# Shared helpers for ilangs / ibins. Source only; not an executable.

# Platform {{{
: "${OS:=$(uname -s | tr '[:upper:]' '[:lower:]')}"
: "${ARCH:=$(uname -m)}"

have_cmd() {
	command -v "$1" >/dev/null 2>&1
}

norm_arch() {
	printf '%s' "$ARCH" | sed 's/^x86_64$/amd64/; s/^aarch64$/arm64/'
}

# }}}

# Downloads and archives {{{
download() {
	local url=$1
	local out=$2
	mkdir -p "$(dirname "$out")" || return 1
	curl -fL --retry 3 --connect-timeout 10 -o "$out" "$url"
}

extract_archive() {
	local archive=$1
	local dir=${2:-.}

	case "$archive" in
	*.tar.gz | *.tgz)
		tar -xzf "$archive" -C "$dir"
		;;
	*.tar.xz)
		tar -xJf "$archive" -C "$dir"
		;;
	*.zip)
		unzip -q "$archive" -d "$dir"
		;;
	*)
		echo "unsupported archive: $archive" >&2
		return 1
		;;
	esac
}

# }}}

# GitHub releases {{{
gh_latest_tag() {
	gh release list --json tagName,isLatest --jq '.[] | select(.isLatest) | .tagName' -R "$1"
}

gh_download_release() {
	local repo=$1
	local pattern=$2
	local dir=$3
	gh release download -R "$repo" --pattern "$pattern" --dir "$dir" --clobber
}

# }}}

# Local binaries {{{
# Stage releases on the destination filesystem so publishing is a rename.
local_bin_stage() {
	mkdir -p "$HOME/.local/bin" || return 1
	mktemp -d "$HOME/.local/bin/.ibins.XXXXXXXX"
}

install_local_bin() {
	local src=$1
	local dest="$HOME/.local/bin/$2"
	if [[ ! -f "$src" || ! -s "$src" || -d "$dest" ]]; then
		echo "$2: missing or empty binary, or destination is a directory" >&2
		return 1
	fi
	chmod +x "$src" && mv -f "$src" "$dest"
}

# Usage: install_url_bin <url> <bin_name> [path_in_archive]
install_url_bin() (
	local url=$1 name=$2 rel_path=${3:-}
	local stage asset
	stage=$(local_bin_stage) || return 1
	trap 'rm -rf "$stage"' EXIT
	asset="$stage/${url##*/}"
	download "$url" "$asset" || return 1
	if [[ -n "$rel_path" ]]; then
		extract_archive "$asset" "$stage" || return 1
		asset="$stage/$rel_path"
	fi
	install_local_bin "$asset" "$name"
)

# Download a GitHub release asset (raw binary or archive) and install it to ~/.local/bin.
# Usage: gh_install_bin <repo> <pattern> <bin_name> [path_in_archive]
# path_in_archive may contain globs (e.g. shellcheck-v*/shellcheck); omit it for raw binaries.
gh_install_bin() (
	local repo=$1 pattern=$2 name=$3 rel_path=${4:-}
	local stage assets asset
	stage=$(local_bin_stage) || return 1
	trap 'rm -rf "$stage"' EXIT
	gh_download_release "$repo" "$pattern" "$stage" || return 1
	assets=("$stage"/*)
	asset=${assets[0]}
	if [[ ${#assets[@]} != 1 || ! -f "$asset" ]]; then
		echo "$name: expected one release asset from $repo matching $pattern" >&2
		return 1
	fi
	if [[ -n "$rel_path" ]]; then
		extract_archive "$asset" "$stage" || return 1
		asset=$(compgen -G "$stage/$rel_path" | head -n 1)
	fi
	install_local_bin "$asset" "$name"
)
# }}}

# vim: set foldmethod=marker:
