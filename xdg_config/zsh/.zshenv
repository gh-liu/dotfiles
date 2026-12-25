# ==============================================================================
# Zsh Environment (.zshenv) — sourced by ALL zsh shells (interactive & scripts)
# ==============================================================================
# Keep minimal: platform detection, XDG/base paths, locale, and Linux's
# skip_global_compinit (which must be set before /etc/zsh/zshrc runs).
# Toolchains, tool configs, and PATH live together in .zshrc.
# ==============================================================================

# Platform detection (zero-fork via zsh builtins)
if [[ -z "${OS:-}" ]]; then
	case "$OSTYPE" in
	darwin*) export OS=darwin ;;
	linux*) export OS=linux ;;
	*) export OS="${$(uname -s):l}" ;;
	esac
fi
[[ -z "${ARCH:-}" ]] && export ARCH="${CPUTYPE:l}"

# XDG & Zsh base paths
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CONFIG_HOME="$HOME/tools/dotfiles/xdg_config"
export ZDOTDIR="$XDG_CONFIG_HOME/zsh"
export USERPLUGINSHOME="$HOME/.zsh-plugins"

# Disable Ubuntu/Debian's global compinit from /etc/zsh/zshrc so
# completion.zsh builds .zcompdump after custom fpath entries are added.
[[ "$OS" == linux ]] && export skip_global_compinit=1

# Workspace & locale defaults
export LIU_ENV="$HOME/env"
export LIU_DEV="$HOME/dev"
export LIU_TOOLS="$HOME/tools"

# Default the locale only when the caller did not set one. Never override LC_ALL.
[[ -z "${LANG:-}" ]] && export LANG=en_US.UTF-8
