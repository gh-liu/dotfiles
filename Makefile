.DEFAULT_GOAL := help

DOTFILES_DIR := $(CURDIR)
XDG_CONFIG_DIR := $(DOTFILES_DIR)/xdg_config
BREWFILE := $(XDG_CONFIG_DIR)/Brewfile
DEVLANGS := ./xdg_config/bin/devlangs

.PHONY: help zsh starship ghostty hammerspoon brew brewdump langs rex agent agents _agent-links _agent-skills _agy-config

help: ## Print available targets
	@echo "$$(grep -hE '^[[:alnum:]_%-]+:.*##' $(MAKEFILE_LIST) | sed -e 's/:.*##\s*/:/' -e 's/^\(.\+\):\(.*\)/\\033[36m\1\\033[m:\2/' | column -c2 -t -s :)"

zsh: starship ## Link zsh config entrypoint
	@ln -svf $(XDG_CONFIG_DIR)/zsh/.zshenv ~/.zshenv

starship: ## Install starship prompt
	@echo "========================================"
	@echo "Installing starship..."
	curl -fsSL https://starship.rs/install.sh | sh
	@echo "========================================"

ghostty: ## Link Ghostty config
	@ln -svf $(XDG_CONFIG_DIR)/ghostty ~/.config/ghostty

hammerspoon: ## Link Hammerspoon config
	@ln -svf $(XDG_CONFIG_DIR)/hammerspoon/init.lua ~/.hammerspoon/init.lua

rex: ## Link Rex config
	@mkdir -p ~/.config
	@ln -sfn $(XDG_CONFIG_DIR)/rex ~/.config/rex
	@rex config reload

agent: ## Set up all agent harnesses, prompts, and skills
	@$(MAKE) _agent-links _agent-skills _agy-config

# Compatibility target for the resource contract test; use `make agent` for setup.
agents: _agent-links

# Internal implementation targets. Use `make agent` for the complete setup.
_agent-links:
	@mkdir -p ~/.config ~/.codex $(XDG_CONFIG_DIR)/amp $(XDG_CONFIG_DIR)/pi/agent ~/.gemini/config
	@ln -svf $(XDG_CONFIG_DIR)/agents/AGENTS.md ~/.config/AGENT.md
	@# https://developers.openai.com/codex/guides/agents-md
	@ln -svf $(XDG_CONFIG_DIR)/agents/AGENTS.md ~/.codex/AGENTS.md
	@# https://ampcode.com/manual#AGENTS.md
	@ln -svf $(XDG_CONFIG_DIR)/agents/AGENTS.md $(XDG_CONFIG_DIR)/amp/AGENTS.md
	@# https://pi.dev/docs/latest/usage#context-files
	@ln -svf $(XDG_CONFIG_DIR)/agents/AGENTS.md $(XDG_CONFIG_DIR)/pi/agent/AGENTS.md
	@# https://antigravity.google/docs/rules
	@ln -svf $(XDG_CONFIG_DIR)/agents/AGENTS.md ~/.gemini/config/AGENTS.md

_agent-skills:
	@$(XDG_CONFIG_DIR)/bin/skillsu

_agy-config:
	@mkdir -p ~/.gemini/antigravity-cli
	@ln -svf $(XDG_CONFIG_DIR)/antigravity-cli/settings.json ~/.gemini/antigravity-cli/settings.json
	@ln -svf $(XDG_CONFIG_DIR)/antigravity-cli/keybindings.json ~/.gemini/antigravity-cli/keybindings.json
	@$(XDG_CONFIG_DIR)/bin/agyprompts

brew: ## Install packages from Brewfile
	@brew bundle install --file=$(BREWFILE)

brewdump: ## Dump current Homebrew bundle to Brewfile
	@brew bundle dump --force --file=$(BREWFILE)

langs: ## Install language runtimes and tooling
	@$(DEVLANGS) go
	@$(DEVLANGS) rust
	@$(DEVLANGS) zig
	@$(DEVLANGS) nodejs
	@$(DEVLANGS) uv
	@$(DEVLANGS) emmylua_ls
