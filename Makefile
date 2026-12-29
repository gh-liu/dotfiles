.DEFAULT_GOAL := help

DOTFILES_DIR := $(CURDIR)
XDG_CONFIG_DIR := $(DOTFILES_DIR)/xdg_config
BREWFILE := $(XDG_CONFIG_DIR)/Brewfile
DEVLANGS := ./xdg_config/bin/devlangs

.PHONY: help zsh starship ghostty hammerspoon brew brewdump langs rex agent agent-rules agent-skills local-skills agy-settings agy-prompts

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

agent: agent-rules agent-skills agy-settings agy-prompts ## Set up all agent harnesses, prompts, and skills

agent-rules: ## Link shared AGENTS.md across harnesses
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

agent-skills: ## Sync local and third-party shared Skills
	@$(XDG_CONFIG_DIR)/bin/skillsu

local-skills: ## Sync repository-owned Skills without network access
	@$(XDG_CONFIG_DIR)/bin/skillsu --local-only

agy-settings: ## Sync Antigravity CLI settings and keybindings
	@mkdir -p ~/.gemini/antigravity-cli
	@ln -svf $(XDG_CONFIG_DIR)/antigravity-cli/settings.json ~/.gemini/antigravity-cli/settings.json
	@ln -svf $(XDG_CONFIG_DIR)/antigravity-cli/keybindings.json ~/.gemini/antigravity-cli/keybindings.json

agy-prompts: ## Sync Pi prompts as Antigravity CLI commands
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
