.DEFAULT_GOAL := help

DOTFILES_DIR := $(CURDIR)
XDG_CONFIG_DIR := $(DOTFILES_DIR)/xdg_config
BREWFILE := $(XDG_CONFIG_DIR)/Brewfile
DEVLANGS := ./xdg_config/bin/devlangs

.PHONY: help zsh starship ghostty hammerspoon brew brewdump langs rex agents skills agy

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

agents: ## Link shared AGENTS.md across harnesses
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

skills: ## Sync self-maintained skills to ~/.agents/skills (Pi, Amp, Antigravity CLI)
	@$(XDG_CONFIG_DIR)/bin/skillsu antigravity-cli

agy: agents ## Link Antigravity CLI config, sync Pi prompts, and install skills
	@mkdir -p ~/.gemini/antigravity-cli
	@ln -svf $(XDG_CONFIG_DIR)/antigravity-cli/settings.json ~/.gemini/antigravity-cli/settings.json
	@ln -svf $(XDG_CONFIG_DIR)/antigravity-cli/keybindings.json ~/.gemini/antigravity-cli/keybindings.json
	@$(XDG_CONFIG_DIR)/bin/agyprompts
	@$(XDG_CONFIG_DIR)/bin/skillsu antigravity-cli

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
