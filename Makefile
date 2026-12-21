# Connectivity info for Linux VM
NIXADDR ?= unset
NIXPORT ?= 22
NIXUSER ?= ahacop
HOST ?= living-room
DEPLOY_HOSTS ?= default client-vm living-room living-room-ahacop living-room-client pihole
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

# Recipes use bash features (process substitution), not plain POSIX sh.
SHELL := bash

# Stale threshold in days for cleanup targets
STALE_DAYS ?= 30

# Directories to scan for stale items
CODE_DIRS ?= $(HOME)/code

# Re-downloadable tool caches safe to nuke. Listed explicitly so adding a new
# one is a deliberate review (don't add ~/.cache/mozilla without thinking).
# disk-status reports these; clean-caches deletes them.
SAFE_CACHE_DIRS := nix trivy ms-playwright puppeteer chrome-devtools-mcp \
	pip deno bundix go-build .bun pnpm chromium informers

# Re-downloadable package stores outside ~/.cache, relative to $HOME. Same
# rule as SAFE_CACHE_DIRS: every entry is something a package manager fetches
# again on the next install. disk-status reports these; clean-stores deletes
# them.
SAFE_STORE_DIRS := .local/share/pnpm/store .local/share/gem .npm/_cacache \
	.npm/_npx .cargo/registry go/pkg/mod

# Machine-local secrets file (untracked, outside the Nix store) and the
# 1Password document it is backed up to/restored from. OP_VAULT is optional.
# OP_ACCOUNT selects which signed-in 1Password account to use. Override on the
# command line to target another one.
SECRETS_FILE ?= $(HOME)/.config/secrets.env
OP_SECRETS_ITEM ?= vm-secrets.env
OP_ACCOUNT ?= personal
OP_VAULT ?=
OP_ACCOUNT_FLAG := $(if $(OP_ACCOUNT),--account $(OP_ACCOUNT),)
OP_VAULT_FLAG := $(if $(OP_VAULT),--vault $(OP_VAULT),)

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

# LLM agent CLIs come from the numtide llm-agents flake input. The list of
# tools lives once in modules/llm-agents.nix (llmAgentNames), exposed as the
# llmAgents output (package name -> binary name), so check-versions derives
# it rather than duplicating it.
LLM_AGENTS_REPO := numtide/llm-agents.nix
LLM_AGENTS_SYSTEM := aarch64-linux

# Default target
.DEFAULT_GOAL := help

# Phony targets
.PHONY: deploy deploy-all pihole/check vm/create vm/up vm/down vm/status pi/image
.PHONY: help clean optimize check-versions upgrade-agents upgrade-all reload-shell restart-shell switch test vm/install vm/secrets vm/copy vm/switch
.PHONY: disk-status gc-roots docker-volumes stale-results stale-direnvs stale-targets bloated-direnvs clean-results clean-direnvs clean-targets clean-direnv-profiles clean-caches clean-stores clean-docker-layers clean-all
.PHONY: secrets/backup secrets/restore
.PHONY: pin-kernel unpin-kernel kernel-check

# Help target
help: ## Show this help message
	@echo 'Usage: make [target]'
	@echo ''
	@echo 'Configuration Management:'
	@grep -E '^(switch|test|optimize|clean|reload-shell|restart-shell):.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-20s %s\n", $$1, $$2}'
	@echo ''
	@echo 'Disk Cleanup (use STALE_DAYS=N to adjust threshold, default 30):'
	@grep -E '^(disk-status|gc-roots|docker-volumes|stale-[a-z]+|bloated-[a-z]+|clean-[a-z-]+):.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-20s %s\n", $$1, $$2}'
	@echo ''
	@echo 'Package Updates:'
	@grep -E '^upgrade-.*:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-20s %s\n", $$1, $$2}'
	@echo ''
	@echo 'System Info:'
	@grep -E '^check-.*:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-20s %s\n", $$1, $$2}'
	@echo ''
	@echo 'Kernel:'
	@grep -E '^((pin|unpin)-kernel|kernel-check):.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-20s %s\n", $$1, $$2}'
	@echo ''
	@echo 'Secrets:'
	@grep -E '^secrets/.*:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-20s %s\n", $$1, $$2}'
	@echo ''
	@echo 'VM Management:'
	@grep -E '^vm/.*:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-20s %s\n", $$1, $$2}'

# docker prune --volumes only removes anonymous volumes. Named volumes
# (compose databases and the like) survive; see docker-volumes.
clean: ## Clean old generations and garbage collect
	sudo nix-env -p /nix/var/nix/profiles/system --delete-generations old
	nix-collect-garbage -d
	sudo env $(NIX_EVAL_ENV) nixos-rebuild boot --flake ".#${NIXNAME}"
	-docker system prune -a --volumes -f

optimize: ## Optimize nix store
	nix-store --optimize

# =============================================================================
# Disk Status & Cleanup Targets
# =============================================================================

disk-status: ## Show disk usage overview (nix store, caches, docker)
	@echo "=== Disk Usage Overview ==="
	@echo ""
	@echo "Filesystem:"
	@df -h / | tail -1 | awk '{printf "  Used: %s / %s (%s)\n", $$3, $$2, $$5}'
	@echo ""
	@echo "Nix store:"
	@du -sh /nix/store 2>/dev/null | awk '{printf "  Size: %s\n", $$1}'
	@echo "  GC roots: $$(ls /nix/var/nix/gcroots/auto/ 2>/dev/null | wc -l)"
	@echo ""
	@echo "Caches:"
	@for name in $(SAFE_CACHE_DIRS); do \
		if [ -d "$(HOME)/.cache/$$name" ]; then \
			size=$$(du -sh "$(HOME)/.cache/$$name" 2>/dev/null | cut -f1); \
			printf "  ~/.cache/%-22s %s\n" "$$name" "$$size"; \
		fi; \
	done
	@if [ -d "$(HOME)/.cache/mozilla" ]; then \
		size=$$(du -sh "$(HOME)/.cache/mozilla" 2>/dev/null | cut -f1); \
		printf "  ~/.cache/%-22s %s (not cleaned by clean-caches)\n" "mozilla" "$$size"; \
	fi
	@echo ""
	@echo "Package stores:"
	@for rel in $(SAFE_STORE_DIRS); do \
		if [ -d "$(HOME)/$$rel" ]; then \
			size=$$(du -sh "$(HOME)/$$rel" 2>/dev/null | cut -f1); \
			printf "  ~/%-28s %s\n" "$$rel" "$$size"; \
		fi; \
	done
	@echo ""
	@echo "Docker:"
	@if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then \
		docker system df --format 'table  {{.Type}}\t{{.Size}}\t{{.Reclaimable}}' 2>/dev/null || echo "  (not running)"; \
		echo "  Named volumes are not reclaimable by clean; see docker-volumes."; \
	else \
		echo "  (not running)"; \
	fi

gc-roots: ## List all GC roots with status
	@echo "=== GC Roots ==="
	@echo ""
	@for link in /nix/var/nix/gcroots/auto/*; do \
		target=$$(readlink "$$link" 2>/dev/null); \
		if [ -e "$$target" ]; then \
			status="OK"; \
		else \
			status="BROKEN"; \
		fi; \
		printf "%-7s %s\n" "$$status" "$$target"; \
	done | sort -k2
	@echo ""
	@echo "=== Profile roots ==="
	@echo ""
	@echo "Home Manager runs as part of the system build, so a home-manager"
	@echo "profile here is a leftover from the standalone setup and holds"
	@echo "old packages alive. Remove its links and run make clean."
	@echo ""
	@for link in /nix/var/nix/profiles/*-link $(HOME)/.local/state/nix/profiles/*-link; do \
		[ -L "$$link" ] || continue; \
		printf "%-60s -> %s\n" "$$link" "$$(readlink "$$link")"; \
	done

docker-volumes: ## List named docker volumes with their on-disk size
	@echo "=== Docker named volumes ==="
	@echo ""
	@echo "clean does not remove these. Drop one with: docker volume rm <name>"
	@echo ""
	@if ! docker info >/dev/null 2>&1; then echo "  (docker not running)"; exit 0; fi; \
	docker system df -v --format '{{range .Volumes}}{{.Size}}{{"\t"}}{{.Name}}{{println}}{{end}}' | \
	while IFS="$$(printf '\t')" read -r size name; do \
		printf "  %-8s %s\n" "$$size" "$$name"; \
	done | sort -rh

stale-results: ## Find result symlinks older than STALE_DAYS
	@echo "=== Result symlinks older than $(STALE_DAYS) days ==="
	@echo ""
	@out=$$(for dir in $(CODE_DIRS) $(MAKEFILE_DIR); do \
		[ -d "$$dir" ] || continue; \
		while IFS= read -r link; do \
			mdate=$$(stat -c %y "$$link" 2>/dev/null | cut -d' ' -f1); \
			printf "%s  %s\n" "$$mdate" "$$link"; \
		done < <(find "$$dir" \( -name "result" -o -name "result-*" \) -type l -mtime +$(STALE_DAYS) 2>/dev/null); \
	done | sort); \
	if [ -n "$$out" ]; then printf '%s\n' "$$out"; else echo "(none found)"; fi

# stale-direnvs, clean-direnvs, stale-targets and clean-targets share one
# staleness test in scripts/stale-dirs.sh, which says when a project is stale.
stale-direnvs: ## Find .direnv in projects with no git activity in STALE_DAYS
	@$(MAKEFILE_DIR)/scripts/stale-dirs.sh list direnv $(STALE_DAYS) $(CODE_DIRS)

# nix-direnv names each profile flake-profile-<hash> with a matching .rc file
# and creates a new pair whenever the flake inputs change; old pairs pile up
# as GC roots. The newest pair backs the current environment.
bloated-direnvs: ## Find .direnv with multiple flake profiles
	@echo "=== .direnv folders with multiple profiles ==="
	@echo ""
	@out=$$(for dir in $(CODE_DIRS); do \
		[ -d "$$dir" ] || continue; \
		while IFS= read -r denv; do \
			count=$$(ls -1 "$$denv"/flake-profile-* 2>/dev/null | grep -cv '\.rc$$'); \
			[ "$$count" -gt 1 ] || continue; \
			newest=$$(ls -1t "$$denv"/flake-profile-* 2>/dev/null | grep -v '\.rc$$' | head -1); \
			size=$$(du -sh "$$denv" 2>/dev/null | cut -f1); \
			printf "%-8s %2d profiles  %s  (newest: %s)\n" "$$size" "$$count" "$$denv" "$$(basename "$$newest")"; \
		done < <(find "$$dir" -name ".direnv" -type d 2>/dev/null); \
	done); \
	if [ -n "$$out" ]; then printf '%s\n' "$$out"; else echo "(none found)"; fi

# Keeps the newest flake-profile-<hash> pair per .direnv and deletes the rest.
# If the kept guess is ever wrong, direnv just rebuilds the environment on the
# next load — nothing breaks.
clean-direnv-profiles: ## Remove old flake profiles, keeping the newest
	@echo "Cleaning old flake profiles from .direnv folders..."
	@for dir in $(CODE_DIRS); do \
		[ -d "$$dir" ] || continue; \
		while IFS= read -r denv; do \
			keep=$$(ls -1t "$$denv"/flake-profile-* 2>/dev/null | grep -v '\.rc$$' | head -1); \
			[ -n "$$keep" ] || continue; \
			for profile in "$$denv"/flake-profile-*; do \
				case "$$profile" in *.rc) continue ;; esac; \
				[ "$$profile" = "$$keep" ] && continue; \
				echo "  Removing $$(basename "$$profile") from $$denv"; \
				rm -f "$$profile" "$${profile}.rc"; \
			done; \
		done < <(find "$$dir" -name ".direnv" -type d 2>/dev/null); \
	done
	@echo "Done."

clean-results: ## Remove result symlinks older than STALE_DAYS
	@echo "Removing result symlinks older than $(STALE_DAYS) days..."
	@for dir in $(CODE_DIRS) $(MAKEFILE_DIR); do \
		[ -d "$$dir" ] || continue; \
		find "$$dir" \( -name "result" -o -name "result-*" \) -type l -mtime +$(STALE_DAYS) -print -delete 2>/dev/null; \
	done
	@echo "Done."

clean-direnvs: ## Remove .direnv from projects with no git activity in STALE_DAYS
	@$(MAKEFILE_DIR)/scripts/stale-dirs.sh clean direnv $(STALE_DAYS) $(CODE_DIRS)

stale-targets: ## Find Rust target/ dirs in projects with no git activity in STALE_DAYS
	@$(MAKEFILE_DIR)/scripts/stale-dirs.sh list target $(STALE_DAYS) $(CODE_DIRS)

clean-targets: ## Remove Rust target/ dirs from projects with no git activity in STALE_DAYS
	@$(MAKEFILE_DIR)/scripts/stale-dirs.sh clean target $(STALE_DAYS) $(CODE_DIRS)

# Tools run under sudo (trivy, for one) leave root-owned cache dirs that a
# plain rm cannot delete, so fall back to sudo when the dir is not writable.
clean-caches: ## Clean nix and other re-downloadable tool caches
	@echo "Cleaning caches..."
	@for name in $(SAFE_CACHE_DIRS); do \
		dir="$(HOME)/.cache/$$name"; \
		if [ -d "$$dir" ]; then \
			size=$$(sudo du -sh "$$dir" 2>/dev/null | cut -f1); \
			if [ -w "$$dir" ]; then rm -rf "$$dir"; else sudo rm -rf "$$dir"; fi; \
			printf "  Removed ~/.cache/%-22s (%s)\n" "$$name" "$$size"; \
		fi; \
	done
	@echo "Done."

# The go module cache is read-only on disk, so make it writable before rm.
clean-stores: ## Remove pnpm, gem, npm, cargo and go module stores (re-downloadable)
	@echo "Removing package stores..."
	@for rel in $(SAFE_STORE_DIRS); do \
		dir="$(HOME)/$$rel"; \
		if [ -d "$$dir" ]; then \
			size=$$(du -sh "$$dir" 2>/dev/null | cut -f1); \
			chmod -R u+w "$$dir" 2>/dev/null; \
			rm -rf "$$dir"; \
			printf "  Removed ~/%-28s (%s)\n" "$$rel" "$$size"; \
		fi; \
	done
	@echo "Done."

# docker system prune leaves layer dirs behind in overlay2 that no image or
# container references. They can only be removed with the daemon stopped, so
# this refuses to run while any image or container exists. Docker is
# rootless, so its data root is in the user's home. Files in the layers
# belong to subordinate UIDs, so find and rm run in a user namespace that
# maps those UIDs (unshare --map-auto) and not through sudo.
DOCKER_DATA := $(or $(XDG_DATA_HOME),$(HOME)/.local/share)/docker

clean-docker-layers: ## Remove orphaned overlay2 layers (only when docker holds no images or containers)
	@if ! docker info >/dev/null 2>&1; then echo "docker not running"; exit 0; fi; \
	if [ -n "$$(docker ps -aq)" ] || [ -n "$$(docker images -q)" ]; then \
		echo "docker still has images or containers; run make clean first"; exit 1; \
	fi; \
	before=$$(unshare --map-root-user --map-auto du -sh "$(DOCKER_DATA)/overlay2" 2>/dev/null | cut -f1); \
	systemctl --user stop docker.service; \
	unshare --map-root-user --map-auto find "$(DOCKER_DATA)/overlay2" "$(DOCKER_DATA)/buildkit" -mindepth 1 -maxdepth 1 -exec rm -rf {} +; \
	systemctl --user start docker.service; \
	echo "Removed orphaned docker layers ($$before)"

clean-all: clean-results clean-direnvs clean-targets clean-direnv-profiles clean-caches clean-stores clean clean-docker-layers ## Full cleanup (stale items + Rust targets + old profiles + caches + stores + gc + docker layers)
	@echo ""
	@echo "=== Full cleanup complete ==="

check-versions: ## Compare installed LLM agent CLI versions with the latest the llm-agents flake ships
	@MAP=$$(nix eval --json .#llmAgents 2>/dev/null); \
	LATEST=$$(nix eval --impure --json --expr "let f = builtins.getFlake \"github:$(LLM_AGENTS_REPO)\"; p = f.packages.$(LLM_AGENTS_SYSTEM); names = builtins.attrNames (builtins.fromJSON ''$$MAP''); in builtins.listToAttrs (map (n: { name = n; value = p.\$${n}.version or \"?\"; }) names)" 2>/dev/null); \
	printf '%-12s %-26s %s\n' TOOL INSTALLED 'LATEST (flake)'; \
	for n in $$(printf '%s' "$$MAP" | jq -r 'keys[]'); do \
		bin=$$(printf '%s' "$$MAP" | jq -r --arg n "$$n" '.[$$n]'); \
		latest=$$(printf '%s' "$$LATEST" | jq -r --arg n "$$n" '.[$$n]'); \
		if command -v $$bin >/dev/null 2>&1; then \
			inst=$$($$bin --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+[0-9a-zA-Z.+_-]*' | head -n1); \
			[ -z "$$inst" ] && inst='?'; \
			if [ "$$inst" = "$$latest" ]; then mark=''; else mark='  <- update'; fi; \
		else \
			inst='(not on PATH)'; mark=''; \
		fi; \
		printf '%-12s %-26s %s%s\n' "$$bin" "$$inst" "$$latest" "$$mark"; \
	done
	@PINNED=$$(nix flake metadata --json 2>/dev/null | jq -r '.locks.nodes["llm-agents"].locked.rev'); \
	DATE=$$(nix flake metadata --json 2>/dev/null | jq -r '.locks.nodes["llm-agents"].locked.lastModified | todate'); \
	UPSTREAM=$$(curl -sf 'https://api.github.com/repos/$(LLM_AGENTS_REPO)/commits/main' | jq -r '.sha // empty'); \
	printf '\n%-12s pinned %s (%s)\n' llm-agents "$$(printf '%s' "$$PINNED" | cut -c1-12)" "$$DATE"; \
	if [ -n "$$UPSTREAM" ] && [ "$$PINNED" != "$$UPSTREAM" ]; then \
		printf '%-12s upstream %s available — run: make upgrade-agents\n' '' "$$(printf '%s' "$$UPSTREAM" | cut -c1-12)"; \
	elif [ -n "$$UPSTREAM" ]; then \
		printf '%-12s pin is current with upstream main\n' ''; \
	fi

upgrade-agents: ## Update the llm-agents flake input (every CLI in llmAgentNames in modules/llm-agents.nix)
	nix flake update llm-agents

# Rewrites the tip of the branch into an "Update flake" commit and an
# "Update agents" commit. See scripts/upgrade-all.sh for what it rewrites and
# when it refuses to run.
upgrade-all: ## Update all flake inputs and rebuild the "Update flake" and "Update agents" commits at the tip
	@$(MAKEFILE_DIR)/scripts/upgrade-all.sh

# =============================================================================
# Kernel
# =============================================================================

# pin-kernel and unpin-kernel rewrite the nixpkgs-kernel line in flake.nix,
# relock that input and print the kernel version the config now builds. Run
# make switch and reboot afterwards. KERNEL_REV is the nixpkgs rev to pin to;
# the default rev ships Linux 7.2.6, which runs well in this VM. Override it on
# the command line to pin to another kernel.
KERNEL_REV ?= 2e032a04454b525daa6c6651264aaa5d3e98cf54
KERNEL_LINE := ^    nixpkgs-kernel\.\(follows\|url\) = .*

pin-kernel: ## Pin the kernel to the nixpkgs rev in KERNEL_REV (default: Linux 7.2.6)
	sed -i 's,$(KERNEL_LINE),    nixpkgs-kernel.url = "github:nixos/nixpkgs/$(KERNEL_REV)";,' flake.nix
	nix flake lock
	@echo "Kernel: $$(env $(NIX_EVAL_ENV) nix eval --raw .#nixosConfigurations.$(NIXNAME).config.boot.kernelPackages.kernel.version)"

unpin-kernel: ## Use the newest kernel in nixos-unstable again
	sed -i 's,$(KERNEL_LINE),    nixpkgs-kernel.follows = "nixpkgs";,' flake.nix
	nix flake lock
	@echo "Kernel: $$(env $(NIX_EVAL_ENV) nix eval --raw .#nixosConfigurations.$(NIXNAME).config.boot.kernelPackages.kernel.version)"

# Writes one snapshot file per run to ~/kernel-checks. See
# scripts/kernel-check.sh for what it records.
kernel-check: ## Save a load, interrupt and log-spam snapshot to ~/kernel-checks
	@$(MAKEFILE_DIR)/scripts/kernel-check.sh

reload-shell: ## Reload the Noctalia shell config without restarting it
	noctalia msg config-reload

# A config reload registers plugin panels and starts plugin services only when
# the [plugins] section changed, so a plugin whose directory appeared after the
# reload stays loaded but dead. A restart picks it up. The pattern matches the
# process name, which is the Nix wrapper `.noctalia-wrapp`, not `noctalia`.
restart-shell: ## Restart the Noctalia shell (needed after adding a plugin)
	-@pkill '^\.?noctalia'
	@sleep 2; setsid noctalia -d >/dev/null 2>&1 </dev/null & sleep 3; \
	  pgrep '^\.?noctalia' >/dev/null \
	    && echo "noctalia restarted" \
	    || { echo "noctalia did not come back up" >&2; exit 1; }

deploy: ## Build and activate a host on that host (HOST=living-room, pihole, client-vm, ...)
	$(NIX_EVAL_ENV) nix run --inputs-from . nixpkgs#deploy-rs -- --skip-checks ".#$(HOST)"

deploy-all: ## Deploy every host in DEPLOY_HOSTS except this one, in order, then check the Pi-hole's DNS
	@set -e; for host in $(filter-out $(NIXNAME),$(DEPLOY_HOSTS)); do \
	  echo "== $$host"; \
	  $(MAKE) --no-print-directory deploy HOST=$$host; \
	done
	$(if $(filter pihole,$(DEPLOY_HOSTS)),@$(MAKE) --no-print-directory pihole/check)

pihole/check: ## Check that the Pi-hole answers DNS
	@addr=$$(getent ahostsv4 pihole.local | awk 'NR==1 {print $$1}'); \
	[ -n "$$addr" ] || { echo "pihole.local does not resolve." >&2; exit 1; }; \
	if [ -n "$$(dig +short +time=3 +tries=2 @$$addr example.com)" ]; then \
	  echo "The Pi-hole at $$addr answers DNS."; \
	else \
	  echo "The Pi-hole at $$addr does not answer DNS. See 'When the Pi is off' in README.md." >&2; exit 1; \
	fi

vm/create: ## Build the first disk of a living-room work VM on the desktop (HOST=living-room-ahacop)
	drv=$$($(NIX_EVAL_ENV) nix eval --raw ".#nixosConfigurations.$(HOST).config.system.build.kvmImage.drvPath") && \
	nix copy --derivation --to "ssh-ng://$(NIXUSER)@living-room.local" "$$drv" && \
	ssh -t "$(NIXUSER)@living-room.local" vm-create "$(HOST)" "$$drv"

vm/up: ## Start a living-room work VM on the desktop (HOST=living-room-ahacop)
	ssh "$(NIXUSER)@living-room.local" vm-up "$(HOST)"

vm/down: ## Shut down a living-room work VM on the desktop (HOST=living-room-ahacop)
	ssh "$(NIXUSER)@living-room.local" vm-down "$(HOST)"

vm/status: ## List the living-room work VMs and whether each runs
	@ssh "$(NIXUSER)@living-room.local" vm-status

pi/image: ## Build the SD card image of the Pi-hole (on an aarch64-linux machine)
	$(NIX_EVAL_ENV) nix build ".#nixosConfigurations.pihole.config.system.build.sdImage" --out-link result-pihole
	@ls result-pihole/sd-image/*.img.zst

switch: ## Apply configuration changes (rebuilds and switches)
	sudo env $(NIX_EVAL_ENV) nixos-rebuild switch --flake ".#${NIXNAME}"

# Builds the system closure and leaves a ./result link (gitignored) without
# activating anything. `nixos-rebuild test` would activate the running system.
#
# Runs as root, like switch, for two reasons. Root reads and writes the store
# directly instead of through nix-daemon, which halves evaluation time here.
# And root keeps its own evaluation cache under /root/.cache, so a switch that
# follows a test of the same tree skips evaluation entirely. The result link is
# root-owned; deleting it only needs write access to this directory.
test: ## Build the configuration without activating it
	sudo env $(NIX_EVAL_ENV) nixos-rebuild build --flake ".#$(NIXNAME)"

# =============================================================================
# Secrets (machine-local env file, archived in 1Password — never committed)
# =============================================================================

secrets/backup: ## Back up local secrets.env to 1Password
	@command -v op >/dev/null 2>&1 || { echo "op (1Password CLI) not found. Try: nix-shell -p _1password-cli"; exit 1; }
	@if [ ! -f "$(SECRETS_FILE)" ]; then echo "No secrets file at $(SECRETS_FILE)"; exit 1; fi
	@if op document get "$(OP_SECRETS_ITEM)" $(OP_ACCOUNT_FLAG) $(OP_VAULT_FLAG) >/dev/null 2>&1; then \
		echo "Updating 1Password document '$(OP_SECRETS_ITEM)'..."; \
		op document edit "$(OP_SECRETS_ITEM)" "$(SECRETS_FILE)" $(OP_ACCOUNT_FLAG) $(OP_VAULT_FLAG); \
	else \
		echo "Creating 1Password document '$(OP_SECRETS_ITEM)'..."; \
		op document create "$(SECRETS_FILE)" --title "$(OP_SECRETS_ITEM)" $(OP_ACCOUNT_FLAG) $(OP_VAULT_FLAG); \
	fi
	@echo "Done."

secrets/restore: ## Restore local secrets.env from 1Password
	@command -v op >/dev/null 2>&1 || { echo "op (1Password CLI) not found. Try: nix-shell -p _1password-cli"; exit 1; }
	@mkdir -p "$$(dirname "$(SECRETS_FILE)")"
	@echo "Fetching 1Password document '$(OP_SECRETS_ITEM)' -> $(SECRETS_FILE)..."
	@op document get "$(OP_SECRETS_ITEM)" $(OP_ACCOUNT_FLAG) $(OP_VAULT_FLAG) --out-file "$(SECRETS_FILE)"
	@chmod 600 "$(SECRETS_FILE)"
	@echo "Done. Run 'source $(SECRETS_FILE)' or open a new shell to load it."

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
