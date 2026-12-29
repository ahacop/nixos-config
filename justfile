set shell := ["bash", "-c"]

nixuser := "ahacop"
desktop := nixuser + "@living-room"
deploy_hosts := "default client-vm living-room living-room-ahacop living-room-client pihole"

# The name of the nixosConfiguration in the flake. Each host's configuration
# is named after its hostname.
nixname := `hostname`

# Start the Nix evaluator with a large garbage-collector heap. Evaluating this
# configuration allocates about 2 GB; with the default (small) initial heap the
# collector runs many times on the way there and burns roughly a third of the
# CPU time. 4 GB lets it run rarely. Peak memory rises to about 4 GB.
nix_eval_env := "GC_INITIAL_HEAP_SIZE=4G"

clean_disk := justfile_directory() / "scripts/clean-disk.sh"

# Machine-local secrets file (untracked, outside the Nix store) and the
# 1Password document it is backed up to/restored from. op_vault is optional.
# op_account selects which signed-in 1Password account to use. Override on the
# command line to target another one.
secrets_file := env("HOME") / ".config/secrets.env"
op_secrets_item := "vm-secrets.env"
op_account := "personal"
op_vault := ""
op_account_flag := if op_account == "" { "" } else { "--account " + op_account }
op_vault_flag := if op_vault == "" { "" } else { "--vault " + op_vault }

# LLM agent CLIs come from the numtide llm-agents flake input. The list of
# tools lives once in modules/llm-agents.nix (llmAgentNames), exposed as the
# llmAgents output (package name -> binary name), so check-versions derives
# it rather than duplicating it.
llm_agents_repo := "numtide/llm-agents.nix"
llm_agents_system := "aarch64-linux"

docker_volumes_format := '{{range .Volumes}}{{.Size}}{{"\t"}}{{.Name}}{{println}}{{end}}'

kernel_line := '^    nixpkgs-kernel\.\(follows\|url\) = .*'

[private]
default:
    @{{ just_executable() }} --list --unsorted

[doc("Apply configuration changes (rebuilds and switches)")]
[group("configuration")]
switch:
    sudo env {{ nix_eval_env }} nixos-rebuild switch --flake ".#{{ nixname }}"

# Builds the system closure and leaves a ./result link (gitignored) without
# activating anything. `nixos-rebuild test` would activate the running system.
#
# Runs as root, like switch, for two reasons. Root reads and writes the store
# directly instead of through nix-daemon, which halves evaluation time here.
# And root keeps its own evaluation cache under /root/.cache, so a switch that
# follows a test of the same tree skips evaluation entirely. The result link is
# root-owned; deleting it only needs write access to this directory.
[doc("Build the configuration without activating it")]
[group("configuration")]
test:
    sudo env {{ nix_eval_env }} nixos-rebuild build --flake ".#{{ nixname }}"

[doc("Clean old generations and garbage collect")]
[group("configuration")]
clean:
    @{{ clean_disk }} generations

[doc("Optimize nix store")]
[group("configuration")]
optimize:
    @{{ clean_disk }} optimize

[doc("Reload the Noctalia shell config without restarting it")]
[group("configuration")]
reload-shell:
    noctalia msg config-reload

# A config reload registers plugin panels and starts plugin services only when
# the [plugins] section changed, so a plugin whose directory appeared after the
# reload stays loaded but dead. A restart picks it up. The pattern matches the
# process name, which is the Nix wrapper `.noctalia-wrapp`, not `noctalia`.
[doc("Restart the Noctalia shell (needed after adding a plugin)")]
[group("configuration")]
restart-shell:
    -@pkill '^\.?noctalia'
    @sleep 2; setsid noctalia -d >/dev/null 2>&1 </dev/null & sleep 3; \
      pgrep '^\.?noctalia' >/dev/null \
        && echo "noctalia restarted" \
        || { echo "noctalia did not come back up" >&2; exit 1; }

[doc("Build and activate a host on that host (living-room, pihole, client-vm, ...)")]
[group("deploy")]
deploy host="living-room":
    {{ nix_eval_env }} nix run --inputs-from . nixpkgs#deploy-rs -- --skip-checks ".#{{ host }}"

[doc("Deploy the named hosts, or every host in deploy_hosts, except this one and any that SSH cannot reach")]
[group("deploy")]
deploy-all *hosts:
    #!/usr/bin/env bash
    set -e
    hosts="{{ if hosts == "" { deploy_hosts } else { hosts } }}"
    addresses=$(nix eval --json .#deploy.nodes --apply 'builtins.mapAttrs (_: node: node.hostname)')
    skipped=""
    for host in $hosts; do
      [ "$host" = "{{ nixname }}" ] && continue
      echo "== $host"
      address=$(jq -r --arg host "$host" '.[$host] // error("no deploy node named " + $host)' <<< "$addresses")
      if ! timeout --foreground 20 ssh -n -o BatchMode=yes -o ConnectTimeout=5 "{{ nixuser }}@$address" true; then
        echo "SSH cannot reach $host. Skipping it."
        skipped="$skipped $host"
        continue
      fi
      "{{ just_executable() }}" deploy "$host"
      if [ "$host" = pihole ]; then "{{ just_executable() }}" pihole-check; fi
    done
    if [ -n "$skipped" ]; then echo "Skipped:$skipped"; fi

[doc("Check that the Pi-hole answers DNS")]
[group("deploy")]
pihole-check:
    #!/usr/bin/env bash
    addr=$(getent ahostsv4 pihole.local | awk 'NR==1 {print $1}')
    [ -n "$addr" ] || { echo "pihole.local does not resolve." >&2; exit 1; }
    if [ -n "$(dig +short +time=3 +tries=2 @$addr example.com)" ]; then
      echo "The Pi-hole at $addr answers DNS."
    else
      echo "The Pi-hole at $addr does not answer DNS. See 'When the Pi is off' in README.md." >&2; exit 1
    fi

[doc("Build the first disk of a living-room work VM on the desktop")]
[group("work VMs")]
vm-create name:
    drv=$({{ nix_eval_env }} nix eval --raw ".#nixosConfigurations.{{ name }}.config.system.build.kvmImage.drvPath") && \
    nix copy --derivation --to "ssh-ng://{{ desktop }}" "$drv" && \
    ssh -t "{{ desktop }}" vm-create "{{ name }}" "$drv"

[doc("Start a living-room work VM on the desktop")]
[group("work VMs")]
vm-up name:
    ssh "{{ desktop }}" vm-up "{{ name }}"

[doc("Shut down a living-room work VM on the desktop")]
[group("work VMs")]
vm-down name:
    ssh "{{ desktop }}" vm-down "{{ name }}"

[doc("List the living-room work VMs and whether each runs")]
[group("work VMs")]
vm-status:
    @ssh "{{ desktop }}" vm-status

[doc("Compare installed LLM agent CLI versions with the latest the llm-agents flake ships")]
[group("updates")]
check-versions:
    #!/usr/bin/env bash
    MAP=$(nix eval --json .#llmAgents 2>/dev/null)
    LATEST=$(nix eval --impure --json --expr "let f = builtins.getFlake \"github:{{ llm_agents_repo }}\"; p = f.packages.{{ llm_agents_system }}; names = builtins.attrNames (builtins.fromJSON ''$MAP''); in builtins.listToAttrs (map (n: { name = n; value = p.\${n}.version or \"?\"; }) names)" 2>/dev/null)
    printf '%-12s %-26s %s\n' TOOL INSTALLED 'LATEST (flake)'
    for n in $(printf '%s' "$MAP" | jq -r 'keys[]'); do
      bin=$(printf '%s' "$MAP" | jq -r --arg n "$n" '.[$n]')
      latest=$(printf '%s' "$LATEST" | jq -r --arg n "$n" '.[$n]')
      if command -v $bin >/dev/null 2>&1; then
        inst=$($bin --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+[0-9a-zA-Z.+_-]*' | head -n1)
        [ -z "$inst" ] && inst='?'
        if [ "$inst" = "$latest" ]; then mark=''; else mark='  <- update'; fi
      else
        inst='(not on PATH)'; mark=''
      fi
      printf '%-12s %-26s %s%s\n' "$bin" "$inst" "$latest" "$mark"
    done
    PINNED=$(nix flake metadata --json 2>/dev/null | jq -r '.locks.nodes["llm-agents"].locked.rev')
    DATE=$(nix flake metadata --json 2>/dev/null | jq -r '.locks.nodes["llm-agents"].locked.lastModified | todate')
    UPSTREAM=$(curl -sf 'https://api.github.com/repos/{{ llm_agents_repo }}/commits/main' | jq -r '.sha // empty')
    printf '\n%-12s pinned %s (%s)\n' llm-agents "$(printf '%s' "$PINNED" | cut -c1-12)" "$DATE"
    if [ -n "$UPSTREAM" ] && [ "$PINNED" != "$UPSTREAM" ]; then
      printf '%-12s upstream %s available — run: just upgrade-agents\n' '' "$(printf '%s' "$UPSTREAM" | cut -c1-12)"
    elif [ -n "$UPSTREAM" ]; then
      printf '%-12s pin is current with upstream main\n' ''
    fi

[doc("Update the llm-agents flake input (every CLI in llmAgentNames in modules/llm-agents.nix)")]
[group("updates")]
upgrade-agents:
    nix flake update llm-agents

# Rewrites the tip of the branch into an "Update flake" commit and an
# "Update agents" commit. See scripts/upgrade-all.sh for what it rewrites and
# when it refuses to run.
[doc('Update all flake inputs and rebuild the "Update flake" and "Update agents" commits at the tip')]
[group("updates")]
upgrade-all:
    @{{ justfile_directory() }}/scripts/upgrade-all.sh

[doc("Show which modules/*-overlay.nix files can be deleted because nixpkgs has the fix")]
[group("updates")]
check-overlays:
    @{{ justfile_directory() }}/scripts/check-overlays.sh

# pin-kernel and unpin-kernel rewrite the nixpkgs-kernel line in flake.nix,
# relock that input and print the kernel version the config now builds. Run
# just switch and reboot afterwards. rev is the nixpkgs rev to pin to; the
# default rev ships Linux 7.2.6, which runs well in this VM.
[doc("Pin the kernel to a nixpkgs rev (default: Linux 7.2.6)")]
[group("kernel")]
pin-kernel rev="2e032a04454b525daa6c6651264aaa5d3e98cf54":
    sed -i 's,{{ kernel_line }},    nixpkgs-kernel.url = "github:nixos/nixpkgs/{{ rev }}";,' flake.nix
    nix flake lock
    @echo "Kernel: $(env {{ nix_eval_env }} nix eval --raw .#nixosConfigurations.{{ nixname }}.config.boot.kernelPackages.kernel.version)"

[doc("Use the newest kernel in nixos-unstable again")]
[group("kernel")]
unpin-kernel:
    sed -i 's,{{ kernel_line }},    nixpkgs-kernel.follows = "nixpkgs";,' flake.nix
    nix flake lock
    @echo "Kernel: $(env {{ nix_eval_env }} nix eval --raw .#nixosConfigurations.{{ nixname }}.config.boot.kernelPackages.kernel.version)"

# Writes one snapshot file per run to ~/kernel-checks. See
# scripts/kernel-check.sh for what it records.
[doc("Save a load, interrupt and log-spam snapshot to ~/kernel-checks")]
[group("kernel")]
kernel-check:
    @{{ justfile_directory() }}/scripts/kernel-check.sh

[doc("Back up local secrets.env to 1Password")]
[group("secrets")]
secrets-backup:
    #!/usr/bin/env bash
    command -v op >/dev/null 2>&1 || { echo "op (1Password CLI) not found. Try: nix-shell -p _1password-cli"; exit 1; }
    if [ ! -f "{{ secrets_file }}" ]; then echo "No secrets file at {{ secrets_file }}"; exit 1; fi
    if op document get "{{ op_secrets_item }}" {{ op_account_flag }} {{ op_vault_flag }} >/dev/null 2>&1; then
      echo "Updating 1Password document '{{ op_secrets_item }}'..."
      op document edit "{{ op_secrets_item }}" "{{ secrets_file }}" {{ op_account_flag }} {{ op_vault_flag }} || exit 1
    else
      echo "Creating 1Password document '{{ op_secrets_item }}'..."
      op document create "{{ secrets_file }}" --title "{{ op_secrets_item }}" {{ op_account_flag }} {{ op_vault_flag }} || exit 1
    fi
    echo "Done."

[doc("Restore local secrets.env from 1Password")]
[group("secrets")]
secrets-restore:
    @command -v op >/dev/null 2>&1 || { echo "op (1Password CLI) not found. Try: nix-shell -p _1password-cli"; exit 1; }
    @mkdir -p "$(dirname "{{ secrets_file }}")"
    @echo "Fetching 1Password document '{{ op_secrets_item }}' -> {{ secrets_file }}..."
    @op document get "{{ op_secrets_item }}" {{ op_account_flag }} {{ op_vault_flag }} --out-file "{{ secrets_file }}"
    @chmod 600 "{{ secrets_file }}"
    @echo "Done. Run 'source {{ secrets_file }}' or open a new shell to load it."

[doc("Show disk usage overview (nix store, caches, docker)")]
[group("disk")]
disk-status:
    @{{ clean_disk }} status

[doc("List all GC roots with status")]
[group("disk")]
gc-roots:
    #!/usr/bin/env bash
    echo "=== GC Roots ==="
    echo ""
    for link in /nix/var/nix/gcroots/auto/*; do
      target=$(readlink "$link" 2>/dev/null)
      if [ -e "$target" ]; then
        status="OK"
      else
        status="BROKEN"
      fi
      printf "%-7s %s\n" "$status" "$target"
    done | sort -k2
    echo ""
    echo "=== Profile roots ==="
    echo ""
    echo "Home Manager runs as part of the system build, so a home-manager"
    echo "profile here is a leftover from the standalone setup and holds"
    echo "old packages alive. Remove its links and run just clean."
    echo ""
    for link in /nix/var/nix/profiles/*-link "$HOME"/.local/state/nix/profiles/*-link; do
      [ -L "$link" ] || continue
      printf "%-60s -> %s\n" "$link" "$(readlink "$link")"
    done

[doc("List named docker volumes with their on-disk size")]
[group("disk")]
docker-volumes:
    #!/usr/bin/env bash
    echo "=== Docker named volumes ==="
    echo ""
    echo "clean does not remove these. Drop one with: docker volume rm <name>"
    echo ""
    if ! docker info >/dev/null 2>&1; then echo "  (docker not running)"; exit 0; fi
    docker system df -v --format '{{ docker_volumes_format }}' |
    while IFS="$(printf '\t')" read -r size name; do
      printf "  %-8s %s\n" "$size" "$name"
    done | sort -rh

[doc("Find result symlinks older than 30 days")]
[group("disk")]
stale-results:
    @{{ clean_disk }} stale-results

[doc("Find .direnv in projects with no git activity in 30 days")]
[group("disk")]
stale-direnvs:
    @{{ clean_disk }} stale-direnvs

[doc("Find Rust target/ dirs in projects with no git activity in 30 days")]
[group("disk")]
stale-targets:
    @{{ clean_disk }} stale-targets

[doc("Find .direnv with multiple flake profiles")]
[group("disk")]
bloated-direnvs:
    @{{ clean_disk }} bloated-direnvs

[doc("Remove old flake profiles, keeping the newest")]
[group("disk")]
clean-direnv-profiles:
    @{{ clean_disk }} direnv-profiles

[doc("Remove result symlinks older than 30 days")]
[group("disk")]
clean-results:
    @{{ clean_disk }} results

[doc("Remove .direnv from projects with no git activity in 30 days")]
[group("disk")]
clean-direnvs:
    @{{ clean_disk }} direnvs

[doc("Remove Rust target/ dirs from projects with no git activity in 30 days")]
[group("disk")]
clean-targets:
    @{{ clean_disk }} targets

[doc("Clean nix and other re-downloadable tool caches")]
[group("disk")]
clean-caches:
    @{{ clean_disk }} caches

[doc("Remove pnpm, gem, npm, cargo and go module stores (re-downloadable)")]
[group("disk")]
clean-stores:
    @{{ clean_disk }} stores

[doc("Remove orphaned overlay2 layers (only when docker holds no images or containers)")]
[group("disk")]
clean-docker-layers:
    @{{ clean_disk }} docker-layers

[doc("Full cleanup (stale items + Rust targets + old profiles + caches + stores + gc + docker layers)")]
[group("disk")]
clean-all:
    @{{ clean_disk }} all
