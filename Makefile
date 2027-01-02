HOST_OS := $(shell uname -s)
PROFILE_OS := $(if $(filter vps-switch vps-nix-switch vps-build,$(MAKECMDGOALS)),Linux,$(if $(filter darwin-bootstrap darwin-switch darwin-nix-switch darwin-build,$(MAKECMDGOALS)),Darwin,$(HOST_OS)))
DOTFILES_PROFILE ?= $(if $(filter Darwin,$(PROFILE_OS)),core,slim)
export DOTFILES_PROFILE
SUPPORTED_PROFILES := $(if $(filter Darwin,$(PROFILE_OS)),core full,slim core)
ifeq ($(filter $(DOTFILES_PROFILE),$(SUPPORTED_PROFILES)),)
$(error $(PROFILE_OS) supports only DOTFILES_PROFILE: $(SUPPORTED_PROFILES))
endif
PROFILE_SUFFIX := $(if $(filter core,$(DOTFILES_PROFILE)),,-$(DOTFILES_PROFILE))

.PHONY: install secure-nix bootstrap deploy rollback secrets check-nixos nix-install nvim-plugins-install plugins-install check-shell check-homebrew check-install check-profiles brew-install brew-bundle brew-check darwin-bootstrap darwin-switch darwin-nix-switch darwin-build vps-switch vps-nix-switch vps-build dotfiles-apply

# Menu for this machine or a remote NixOS server; see install.sh.
install:
	./install.sh

# The same without questions, using the platform's default profile.
bootstrap:
	./install.sh --yes

# NixOS servers from nix/hosts. TARGET is the SSH address, HOST by default.
# The server builds its own system, so this works from macOS too.
TARGET ?= $(HOST)
NIX := nix --extra-experimental-features "nix-command flakes"
REBUILD := $(NIX) run --inputs-from "path:$(CURDIR)/nix" nixpkgs\#nixos-rebuild-ng --
require-host = $(if $(HOST),,$(error Pass HOST=<name of a file in nix/hosts>))

deploy:
	$(require-host)$(REBUILD) switch --flake "$(CURDIR)/nix#$(HOST)" --target-host "$(TARGET)" --build-host "$(TARGET)" --elevate sudo

# Return to the previous generation.
rollback:
	$(require-host)$(REBUILD) switch --rollback --target-host "$(TARGET)" --elevate sudo

secrets:
	$(require-host)./scripts/secrets.sh "$(HOST)" "$(TARGET)"

# Boots the server configuration in a VM; needs Linux.
check-nixos:
	$(NIX) build -L --no-link "$(CURDIR)/nix#checks.$(VPS_ARCH)-linux.server"

# One-time: installs nix-darwin itself and activates this config. Requires
# Nix to already be installed (see nix/README.md).
darwin-bootstrap:
	bash scripts/setup-homebrew.sh
	$(MAKE) darwin-nix-switch
	./scripts/apply-dotfiles.sh

# Every update after the first: rebuild and activate.
darwin-switch: darwin-nix-switch
	./scripts/apply-dotfiles.sh

darwin-nix-switch:
	sudo -H $(shell command -v nix) run --inputs-from "path:$(CURDIR)/nix" nix-darwin -- switch --flake "path:$(CURDIR)/nix#danylo-mbp$(PROFILE_SUFFIX)"

dotfiles-apply:
	./scripts/apply-dotfiles.sh

# Build only, no activation - useful to sanity check a change.
darwin-build:
	nix build --impure "path:$(CURDIR)/nix#darwinConfigurations.danylo-mbp$(PROFILE_SUFFIX).system" --no-link

# uname -m -> the arch half of home-manager's "vps@<arch>-linux" target.
# (Written with Make's own $(if)/$(filter) rather than a shell case: a shell
# case's closing ")" after each pattern would confuse Make's $(shell ...)
# paren-matching.)
UNAME_M := $(shell uname -m)
VPS_ARCH := $(if $(filter x86_64,$(UNAME_M)),x86_64,$(if $(filter aarch64 arm64,$(UNAME_M)),aarch64,unknown))

# Existing Nix installation; bootstrap --nix-only handles fresh machines.
nix-install: $(if $(filter Darwin,$(shell uname -s)),darwin-nix-switch,vps-nix-switch)

# Standalone home-manager switch for a Linux/VPS box (any user, see
# nix/README.md). --impure is required: the flake reads $USER/$HOME. Run
# these ON the target Linux box (or a devcontainer/VM) — from macOS,
# building the Linux target needs a configured remote/linux builder.
vps-switch: vps-nix-switch
	./scripts/apply-dotfiles.sh

vps-nix-switch:
	nix run --extra-experimental-features "nix-command flakes" \
		--inputs-from "path:$(CURDIR)/nix" home-manager -- switch --flake ./nix#vps@$(VPS_ARCH)-linux$(PROFILE_SUFFIX) --impure

# Build only, no activation.
vps-build:
	nix build --extra-experimental-features "nix-command flakes" --impure \
		./nix#homeConfigurations."vps@$(VPS_ARCH)-linux$(PROFILE_SUFFIX)".activationPackage --no-link

# Explicit installation for new machines; regular switches only apply config.
plugins-install:
	./scripts/install-plugins.sh

nvim-plugins-install:
	nvim --headless '+Lazy! install' +qa

# Slim Nix profile and dotfiles inside a git secure-clone sandbox.
secure-nix:
	bash scripts/secure-nix.sh "$(NAME)"

check-shell:
	bash scripts/check-shell.sh

check-homebrew:
	bash scripts/check-homebrew.sh

check-install:
	python3 scripts/check-install.py

check-profiles:
	bash scripts/check-profiles.sh

brew-install:
	bash scripts/setup-homebrew.sh

brew-bundle:
	bash scripts/setup-homebrew.sh bundle

brew-check:
	bash scripts/setup-homebrew.sh check
