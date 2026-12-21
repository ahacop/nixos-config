# Connectivity info for Linux VM
NIXADDR ?= unset
NIXPORT ?= 22
NIXUSER ?= ahacop
HDDEV ?= /dev/nvme0n1

# Get the path to this Makefile and directory
MAKEFILE_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

# The name of the nixosConfiguration in the flake. Each host's configuration
# is named after its hostname, so on a NixOS VM it defaults to the hostname.
# Elsewhere (the Mac) it defaults to default; vm/install requires it to be set.
NIXNAME ?= $(if $(wildcard /etc/NIXOS),$(shell hostname),default)

# Start the Nix evaluator with a large garbage-collector heap. Evaluating this
# configuration allocates about 2 GB; with the default (small) initial heap the
# collector runs many times on the way there and burns roughly a third of the
# CPU time. 4 GB lets it run rarely. Peak memory rises to about 4 GB.
NIX_EVAL_ENV := GC_INITIAL_HEAP_SIZE=4G

SHELL := bash

# SSH options that are used. These aren't meant to be overridden but are
# reused a lot so we just store them up here.
SSH_OPTIONS := -o PubkeyAuthentication=no -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no

# vm/secrets sends private keys, so it asks before it trusts the VM's host
# key. Compare the fingerprint SSH shows with the one the VM console prints
# for `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. Nothing remembers
# the answer, so each of its two rsync calls asks again.
SECRETS_SSH_OPTIONS := -o PubkeyAuthentication=no -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=ask

# Binary caches that vm/install hands to nixos-install. The installer knows
# only cache.nixos.org, and without these the LLM agent CLIs, epub-sync and
# the other ahacop flakes compile from source during the install. Keep them
# in step with nix.settings in modules/base/configuration.nix.
INSTALL_SUBSTITUTERS := https://nix-community.cachix.org https://cache.numtide.com https://ahacop.cachix.org
INSTALL_TRUSTED_KEYS := nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs= \
	niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g= \
	ahacop.cachix.org-1:DNW02GubEpEM6HsOgAwIPDj81nPOuGxmCp4dvKzJOq0=

.DEFAULT_GOAL := help

.PHONY: help pi/image vm/install vm/secrets vm/copy vm/switch

help: ## Show this help message
	@echo 'Usage: make [target]'
	@echo ''
	@grep -E '^[a-z/-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-12s %s\n", $$1, $$2}'
	@echo ''
	@echo 'Run just --list for the recipes that manage a running system.'

pi/image: ## Build the SD card image of the Pi-hole (on an aarch64-linux machine)
	$(NIX_EVAL_ENV) nix build ".#nixosConfigurations.pihole.config.system.build.sdImage" --out-link result-pihole
	@ls result-pihole/sd-image/*.img.zst

# Installs this flake on a new machine that runs the NixOS installer ISO, with
# root's password set to "root" in its console. It copies this repository to
# the installer and runs scripts/install-disks.sh there, then copies the
# repository to /mnt/nix-config (/nix-config once the machine boots), runs
# nixos-install on the flake and reboots.
#
# For a host with a disko layout, install-disks.sh erases and formats the
# disks that the layout names, and ignores HDDEV. For any other host it
# partitions HDDEV.
#
# The installer sets GC_INITIAL_HEAP_SIZE=1M, so nixos-install gets
# NIX_EVAL_ENV like the other targets. nixos-install keeps its temporary
# files under /mnt, not in the installer's RAM.
#
# It copies the Wi-Fi connections that NetworkManager saved on the installer
# to the new system, outside the Nix store, so a machine on Wi-Fi joins the
# same network on its first boot.
#
# It copies no private keys. Run vm/secrets after the reboot.
vm/install: ## Install a host (NIXNAME=<host>) on a new VM booted from the NixOS ISO
	@if [ "$(origin NIXNAME)" = file ]; then \
		echo "Set NIXNAME to the host to install, e.g. NIXNAME=default or NIXNAME=client-vm."; \
		exit 1; \
	fi
	rsync -a --delete -e 'ssh $(SSH_OPTIONS) -p$(NIXPORT)' \
		--exclude='.git/' \
		$(MAKEFILE_DIR)/ root@$(NIXADDR):/tmp/nix-config
	ssh $(SSH_OPTIONS) -p$(NIXPORT) root@$(NIXADDR) " \
		HDDEV='$(HDDEV)' $(NIX_EVAL_ENV) \
			bash /tmp/nix-config/scripts/install-disks.sh '$(NIXNAME)' \
	"
	ssh $(SSH_OPTIONS) -p$(NIXPORT) root@$(NIXADDR) " \
		set -e; \
		cp -a /tmp/nix-config /mnt/nix-config; \
		if ls /etc/NetworkManager/system-connections/*.nmconnection >/dev/null 2>&1; then \
			install -d -m 700 /mnt/etc/NetworkManager/system-connections; \
			cp -p /etc/NetworkManager/system-connections/*.nmconnection /mnt/etc/NetworkManager/system-connections/; \
		fi; \
		$(NIX_EVAL_ENV) nixos-install --flake '/mnt/nix-config#$(NIXNAME)' --no-root-passwd \
			--option extra-substituters '$(INSTALL_SUBSTITUTERS)' \
			--option extra-trusted-public-keys '$(INSTALL_TRUSTED_KEYS)' \
		&& reboot; \
	"

vm/secrets: ## Copy GPG and SSH secrets into the VM
	# GPG keyring
	rsync -av -e 'ssh $(SECRETS_SSH_OPTIONS) -p$(NIXPORT)' \
		--exclude='.#*' \
		--exclude='S.*' \
		--exclude='*.conf' \
		$(HOME)/.gnupg/ $(NIXUSER)@$(NIXADDR):~/.gnupg
	# SSH keys
	rsync -av -e 'ssh $(SECRETS_SSH_OPTIONS) -p$(NIXPORT)' \
		--exclude='environment' \
		$(HOME)/.ssh/ $(NIXUSER)@$(NIXADDR):~/.ssh

vm/copy: ## Copy Nix configurations into the VM
	rsync -av -e 'ssh $(SSH_OPTIONS) -p$(NIXPORT)' \
		--exclude='.git/' \
		--rsync-path="sudo rsync" \
		$(MAKEFILE_DIR)/ $(NIXUSER)@$(NIXADDR):/nix-config

vm/switch: ## Run nixos-rebuild switch in the VM (requires vm/copy first)
	ssh $(SSH_OPTIONS) -p$(NIXPORT) $(NIXUSER)@$(NIXADDR) " \
		sudo nixos-rebuild switch --flake \"/nix-config#${NIXNAME}\" \
	"
