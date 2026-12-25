# ==============================================================================
# Native Zsh Vi Mode (replaces zsh-vi-mode; requires Zsh 5.0.8+)
# ==============================================================================
# Keybindings:
#   Insert mode (viins):
#     jk         Switch to normal mode (KEYTIMEOUT=15 -> 150ms window)
#     Ctrl-A/E   Beginning / end of line
#     Alt-B/F    Backward / forward word
#     Ctrl-W     Delete previous word (stops at '.' and '/' via WORDCHARS)
#     Ctrl-U/K   Delete to beginning / end of line
#     Ctrl-P/N   Previous / next history entry
#
#   Normal mode (vicmd):
#     v / V      Visual char / visual line mode
#     vv         Open current command line in $EDITOR (nvim)
#     ci" / ci(  Text objects for quotes & brackets (a/i + ' " ` ( ) [ ] { } < >)
#     cs / ds / ys   Surround (e.g. cs"', ds", ysiw"; S" in visual mode)
# ==============================================================================

# Disable inside Neovim terminal buffers so jk/Esc do not fight terminal mode.
# Explicitly use `bindkey -e` because EDITOR=nvim makes Zsh default to viins.
if [[ -n "${NVIM:-}" ]]; then
	bindkey -e
	return 0
fi

## 1. Enable vi keymap & timeout
bindkey -v
export KEYTIMEOUT=15

## 2. Cursor shape per mode (blinking beam in insert, blinking block in normal)
# Registered BEFORE `starship init zsh` so Starship wraps zle-keymap-select cleanly.
_vi_cursor_beam()  { print -n '\e[5 q'; }
_vi_cursor_block() { print -n '\e[1 q'; }

_vi_zle_keymap_select() {
	if [[ "$KEYMAP" == vicmd || "${1:-}" == block ]]; then
		_vi_cursor_block
	else
		_vi_cursor_beam
	fi
}
_vi_zle_line_init() { _vi_cursor_beam; }

zle -N zle-keymap-select _vi_zle_keymap_select
zle -N zle-line-init _vi_zle_line_init

## 3. Insert mode: jk escape & ergonomic cmdline editing maps
bindkey -M viins 'jk' vi-cmd-mode

# Allow deleting past the point where insert mode started
bindkey -M viins '^?' backward-delete-char
bindkey -M viins '^H' backward-delete-char
bindkey -M viins '^W' backward-kill-word
bindkey -M viins '^U' backward-kill-line
bindkey -M viins '^K' kill-line

# Familiar readline / cmdline navigation while staying in insert mode
# (use non-dot widgets so zsh-autosuggestions can wrap them for accept / partial-accept)
bindkey -M viins '^A'  beginning-of-line
bindkey -M viins '^E'  end-of-line
bindkey -M viins '^F'  forward-char
bindkey -M viins '^[b' vi-backward-word
bindkey -M viins '^[f' vi-forward-word
bindkey -M viins '^P'  up-line-or-history
bindkey -M viins '^N'  down-line-or-history

## 4. Normal & visual mode: edit in $EDITOR (vv), text objects, surround
autoload -Uz edit-command-line select-bracketed select-quoted surround

zle -N edit-command-line
_vi_edit_command_line() {
	REGION_ACTIVE=0
	zle edit-command-line
}
zle -N _vi_edit_command_line
# edit-command-line prefers $VISUAL; pin both widgets to $EDITOR.
if [[ -n "${EDITOR:-}" ]]; then
	zstyle ':zle:edit-command-line' editor "$EDITOR"
	zstyle ':zle:_vi_edit_command_line' editor "$EDITOR"
fi
# `v` enters visual mode (native); pressing `v` again (`vv`) opens $EDITOR
bindkey -M visual 'v' _vi_edit_command_line
bindkey -M vicmd  '^X^E' edit-command-line

# Built-in text objects: ci", ca', di(, yi{, vi[, da<, ...
zle -N select-bracketed
zle -N select-quoted
for _vi_km in viopp visual; do
	bindkey -M $_vi_km -- '-' vi-up-line-or-history
	for _vi_c in {a,i}${(s..)^:-'()[]{}<>bB'}; do
		bindkey -M $_vi_km $_vi_c select-bracketed
	done
	for _vi_c in {a,i}${(s..)^:-\'\"\`}; do
		bindkey -M $_vi_km $_vi_c select-quoted
	done
done
unset _vi_km _vi_c

# Built-in surround: cs"', ds", ysiw" (normal), S" (visual)
zle -N change-surround surround
zle -N delete-surround surround
zle -N add-surround surround
bindkey -M vicmd  cs change-surround
bindkey -M vicmd  ds delete-surround
bindkey -M vicmd  ys add-surround
bindkey -M visual S  add-surround
