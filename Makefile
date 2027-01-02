# Every command of this repository. `make` lists them.
#
# The profile depends on the system: slim|core on Linux, core|full on macOS.
HOST_OS := $(shell uname -s)
PROFILE_OS := $(if $(filter vps-switch vps-nix-switch vps-build,$(MAKECMDGOALS)),Linux,$(if $(filter darwin-bootstrap darwin-switch darwin-nix-switch darwin-build,$(MAKECMDGOALS)),Darwin,$(HOST_OS)))
DOTFILES_PROFILE ?= $(if $(filter Darwin,$(PROFILE_OS)),core,slim)
# Not exported: install.sh shows its menu only when the user chose no profile.
SUPPORTED_PROFILES := $(if $(filter Darwin,$(PROFILE_OS)),core full,slim core)
ifeq ($(filter $(DOTFILES_PROFILE),$(SUPPORTED_PROFILES)),)
$(error $(PROFILE_OS) supports only DOTFILES_PROFILE: $(SUPPORTED_PROFILES))
endif
PROFILE_SUFFIX := $(if $(filter core,$(DOTFILES_PROFILE)),,-$(DOTFILES_PROFILE))

NIX := nix --extra-experimental-features "nix-command flakes"
# The flake's own locked nixpkgs, so tools match the configuration.
PINNED := --inputs-from "path:$(CURDIR)/nix"

.PHONY: help
help: ## List the commands
	@awk -F ':.*## ' '/^## / { print "\n" substr($$0, 4) } /^[a-z-]+:.*## / { printf "  %-22s %s\n", $$1, $$2 }' Makefile

## This machine
.PHONY: install bootstrap nix-install dotfiles-apply plugins-install nvim-plugins-install update
install: ## Menu for this machine or a remote NixOS server
	./install.sh

bootstrap: ## The same without questions, with the default profile
	./install.sh --yes

# Fresh machines use `install.sh --nix-only` instead.
nix-install: $(if $(filter Darwin,$(HOST_OS)),darwin-nix-switch,vps-nix-switch) ## Switch Nix only, on the current system

dotfiles-apply: ## Apply the config files only
	./scripts/apply-dotfiles.sh

plugins-install: ## Install zsh and tmux plugins at their fixed commits
	./scripts/install-plugins.sh

nvim-plugins-install: ## Install Neovim plugins before its first launch
	nvim --headless '+Lazy! install' +qa

update: ## Raise the versions in flake.lock and install-plugins.sh; applies nothing
	$(NIX) flake update --flake "path:$(CURDIR)/nix"
	bash scripts/install-plugins.sh --update
	@echo 'Review git diff, run make check, then apply: darwin-switch, vps-switch or deploy, and plugins-install.'

## macOS
.PHONY: darwin-bootstrap darwin-switch darwin-nix-switch darwin-build
darwin-bootstrap: ## First switch; needs Nix
	bash scripts/setup-homebrew.sh
	$(MAKE) darwin-nix-switch
	./scripts/apply-dotfiles.sh

darwin-switch: darwin-nix-switch ## Apply Nix, Homebrew and config files
	./scripts/apply-dotfiles.sh

darwin-nix-switch: ## Apply Nix and Homebrew only
	sudo -H $(shell command -v nix) run $(PINNED) nix-darwin -- switch --flake "path:$(CURDIR)/nix#mac$(PROFILE_SUFFIX)" --impure

darwin-build: ## Build without activation
	$(NIX) build --impure "path:$(CURDIR)/nix#darwinConfigurations.mac$(PROFILE_SUFFIX).system" --no-link

## Ubuntu/Debian (run on that machine)
.PHONY: vps-switch vps-nix-switch vps-build
# arm64 is macOS's name for aarch64.
UNAME_M := $(shell uname -m)
VPS_ARCH := $(if $(filter x86_64,$(UNAME_M)),x86_64,$(if $(filter aarch64 arm64,$(UNAME_M)),aarch64,unknown))
VPS_TARGET := vps@$(VPS_ARCH)-linux$(PROFILE_SUFFIX)

vps-switch: vps-nix-switch ## Apply Nix and config files
	./scripts/apply-dotfiles.sh

# --impure: the flake reads $USER and $HOME.
vps-nix-switch: ## Apply Nix only
	$(NIX) run $(PINNED) home-manager -- switch --flake "./nix#$(VPS_TARGET)" --impure

vps-build: ## Build without activation
	$(NIX) build --impure './nix#homeConfigurations."$(VPS_TARGET)".activationPackage' --no-link

## NixOS servers: HOST=name [TARGET=user@address] [BUILDER=user@address]
.PHONY: deploy rollback secrets
# TARGET is the SSH address, HOST by default. The server builds its own system,
# so this works from macOS too.
TARGET ?= $(HOST)
# Another Linux machine with Nix can build for a server with little memory.
BUILDER ?= $(TARGET)
# Hosts, public keys and encrypted secrets, outside this public repository.
DOTFILES_PRIVATE ?= $(HOME)/.config/dotfiles-private
export DOTFILES_PRIVATE
REBUILD := $(NIX) run $(PINNED) nixpkgs\#nixos-rebuild-ng -- switch --no-reexec --impure
require-host = $(if $(HOST),,$(error Pass HOST=<name of a file in $(DOTFILES_PRIVATE)/hosts>))

deploy: ## Build and switch a server
	$(require-host)$(REBUILD) --flake "$(CURDIR)/nix#$(HOST)" --target-host "$(TARGET)" --build-host "$(BUILDER)" --elevate sudo

rollback: ## Return a server to its previous generation
	$(require-host)$(REBUILD) --rollback --target-host "$(TARGET)" --elevate sudo

secrets: ## Create or edit a server's encrypted secrets
	$(require-host)./scripts/secrets.sh "$(HOST)" "$(TARGET)"

## Homebrew
.PHONY: brew-install brew-bundle brew-check
brew-install: ## Install Homebrew only
	bash scripts/setup-homebrew.sh

brew-bundle: ## Install the Linux Brewfile
	bash scripts/setup-homebrew.sh bundle

brew-check: ## Report missing Brewfile packages
	bash scripts/setup-homebrew.sh check

## Sandbox
.PHONY: secure-nix
secure-nix: ## Slim profile in a git secure-clone sandbox: NAME=demo
	bash scripts/secure-nix.sh "$(NAME)"

## Checks (they change nothing on this machine)
CHECKS := lint check-shell check-homebrew check-install check-profiles check-hosts check-plugins check-public check-secure-repo
.PHONY: check fmt check-nixos check-nvim check-mac-packages $(CHECKS)
check: ## All fast checks in parallel; run before every commit
	@$(MAKE) --no-print-directory -j4 $(CHECKS)
	@echo 'all checks passed'

fmt: ## Format Nix and Lua files
	bash scripts/lint.sh --fix

lint: ## Formatting, shellcheck, dead Nix code, workflows
	bash scripts/lint.sh

check-shell: ## zsh, Git and tmux with and without optional tools
	bash scripts/check-shell.sh

check-homebrew: ## setup-homebrew.sh against a fake brew
	bash scripts/check-homebrew.sh

check-install: ## install.sh through a pseudo-terminal with fake nix and ssh
	python3 scripts/check-install.py

check-profiles: ## Profile selection in make and install.sh
	bash scripts/check-profiles.sh

check-hosts: ## Mistakes in a NixOS host file fail its evaluation
	bash scripts/check-hosts.sh

check-plugins: ## install-plugins.sh against a local repository
	bash scripts/check-plugins.sh

check-public: ## No private files or credentials in the tree or history
	bash scripts/check-public.sh

check-secure-repo: ## Sandbox commands against a fake sbx
	bash scripts/check-secure-repo.sh

check-nvim: ## The applied Neovim config, with its plugins installed
	nvim --headless -n -i NONE '+luafile home/dot_config/nvim/tests/completion.lua' +qa!
	nvim --headless -n -i NONE '+luafile home/dot_config/nvim/tests/package_hover.lua' +qa!

check-mac-packages: ## Every Homebrew package of the Mac still exists; needs brew
	bash scripts/check-mac-packages.sh

check-nixos: ## Boot the server configuration in a VM; needs Linux
	$(NIX) build -L --no-link "$(CURDIR)/nix#checks.$(VPS_ARCH)-linux.server"
