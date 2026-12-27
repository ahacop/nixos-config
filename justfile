set shell := ["bash", "-c"]

nixuser := "ahacop"
desktop := nixuser + "@living-room.local"
deploy_hosts := "default client-vm living-room living-room-ahacop living-room-client pihole"

# The name of the nixosConfiguration in the flake. Each host's configuration
# is named after its hostname.
nixname := `hostname`

# Start the Nix evaluator with a large garbage-collector heap. Evaluating this
# configuration allocates about 2 GB; with the default (small) initial heap the
# collector runs many times on the way there and burns roughly a third of the
# CPU time. 4 GB lets it run rarely. Peak memory rises to about 4 GB.
nix_eval_env := "GC_INITIAL_HEAP_SIZE=4G"

# Stale threshold in days for cleanup recipes
stale_days := "30"

# Directories to scan for stale items
code_dirs := env("HOME") / "code"

# Re-downloadable tool caches safe to nuke. Listed explicitly so adding a new
# one is a deliberate review (don't add ~/.cache/mozilla without thinking).
# disk-status reports these; clean-caches deletes them.
safe_cache_dirs := "nix trivy ms-playwright puppeteer chrome-devtools-mcp pip deno bundix go-build .bun pnpm chromium informers"

# Re-downloadable package stores outside ~/.cache, relative to $HOME. Same
# rule as safe_cache_dirs: every entry is something a package manager fetches
# again on the next install. disk-status reports these; clean-stores deletes
# them.
safe_store_dirs := ".local/share/pnpm/store .local/share/gem .npm/_cacache .npm/_npx .cargo/registry go/pkg/mod"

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

# Docker is rootless, so its data root is in the user's home.
docker_data := env("XDG_DATA_HOME", env("HOME") / ".local/share") / "docker"
docker_df_format := 'table  {{.Type}}\t{{.Size}}\t{{.Reclaimable}}'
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

# docker prune --volumes only removes anonymous volumes. Named volumes
# (compose databases and the like) survive; see docker-volumes.
[doc("Clean old generations and garbage collect")]
[group("configuration")]
clean:
    sudo nix-env -p /nix/var/nix/profiles/system --delete-generations old
    nix-collect-garbage -d
    sudo env {{ nix_eval_env }} nixos-rebuild boot --flake ".#{{ nixname }}"
    -docker system prune -a --volumes -f

[doc("Optimize nix store")]
[group("configuration")]
optimize:
    nix-store --optimize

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
    ssh_opts=$(nix eval --json .#deploy.nodes --apply 'builtins.mapAttrs (_: node: node.sshOpts)')
    skipped=""
    for host in $hosts; do
      [ "$host" = "{{ nixname }}" ] && continue
      echo "== $host"
      opts=$(jq -r --arg host "$host" 'if has($host) then .[$host] | join(" ") else error("no deploy node named " + $host) end' <<< "$ssh_opts")
      if ! timeout --foreground 20 ssh -n -o BatchMode=yes -o ConnectTimeout=5 $opts "{{ nixuser }}@$host.local" true; then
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
    #!/usr/bin/env bash
    echo "=== Disk Usage Overview ==="
    echo ""
    echo "Filesystem:"
    df -h / | tail -1 | awk '{printf "  Used: %s / %s (%s)\n", $3, $2, $5}'
    echo ""
    echo "Nix store:"
    du -sh /nix/store 2>/dev/null | awk '{printf "  Size: %s\n", $1}'
    echo "  GC roots: $(ls /nix/var/nix/gcroots/auto/ 2>/dev/null | wc -l)"
    echo ""
    echo "Caches:"
    for name in {{ safe_cache_dirs }}; do
      if [ -d "$HOME/.cache/$name" ]; then
        size=$(du -sh "$HOME/.cache/$name" 2>/dev/null | cut -f1)
        printf "  ~/.cache/%-22s %s\n" "$name" "$size"
      fi
    done
    if [ -d "$HOME/.cache/mozilla" ]; then
      size=$(du -sh "$HOME/.cache/mozilla" 2>/dev/null | cut -f1)
      printf "  ~/.cache/%-22s %s (not cleaned by clean-caches)\n" "mozilla" "$size"
    fi
    echo ""
    echo "Package stores:"
    for rel in {{ safe_store_dirs }}; do
      if [ -d "$HOME/$rel" ]; then
        size=$(du -sh "$HOME/$rel" 2>/dev/null | cut -f1)
        printf "  ~/%-28s %s\n" "$rel" "$size"
      fi
    done
    echo ""
    echo "Docker:"
    if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
      docker system df --format '{{ docker_df_format }}' 2>/dev/null || echo "  (not running)"
      echo "  Named volumes are not reclaimable by clean; see docker-volumes."
    else
      echo "  (not running)"
    fi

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

[doc("Find result symlinks older than stale_days")]
[group("disk")]
stale-results:
    #!/usr/bin/env bash
    echo "=== Result symlinks older than {{ stale_days }} days ==="
    echo ""
    out=$(for dir in {{ code_dirs }} {{ justfile_directory() }}; do
      [ -d "$dir" ] || continue
      while IFS= read -r link; do
        mdate=$(stat -c %y "$link" 2>/dev/null | cut -d' ' -f1)
        printf "%s  %s\n" "$mdate" "$link"
      done < <(find "$dir" \( -name "result" -o -name "result-*" \) -type l -mtime +{{ stale_days }} 2>/dev/null)
    done | sort)
    if [ -n "$out" ]; then printf '%s\n' "$out"; else echo "(none found)"; fi

# stale-direnvs, clean-direnvs, stale-targets and clean-targets share one
# staleness test in scripts/stale-dirs.sh, which says when a project is stale.
[doc("Find .direnv in projects with no git activity in stale_days")]
[group("disk")]
stale-direnvs:
    @{{ justfile_directory() }}/scripts/stale-dirs.sh list direnv {{ stale_days }} {{ code_dirs }}

[doc("Find Rust target/ dirs in projects with no git activity in stale_days")]
[group("disk")]
stale-targets:
    @{{ justfile_directory() }}/scripts/stale-dirs.sh list target {{ stale_days }} {{ code_dirs }}

# nix-direnv names each profile flake-profile-<hash> with a matching .rc file
# and creates a new pair whenever the flake inputs change; old pairs pile up
# as GC roots. The newest pair backs the current environment.
[doc("Find .direnv with multiple flake profiles")]
[group("disk")]
bloated-direnvs:
    #!/usr/bin/env bash
    echo "=== .direnv folders with multiple profiles ==="
    echo ""
    out=$(for dir in {{ code_dirs }}; do
      [ -d "$dir" ] || continue
      while IFS= read -r denv; do
        count=$(ls -1 "$denv"/flake-profile-* 2>/dev/null | grep -cv '\.rc$')
        [ "$count" -gt 1 ] || continue
        newest=$(ls -1t "$denv"/flake-profile-* 2>/dev/null | grep -v '\.rc$' | head -1)
        size=$(du -sh "$denv" 2>/dev/null | cut -f1)
        printf "%-8s %2d profiles  %s  (newest: %s)\n" "$size" "$count" "$denv" "$(basename "$newest")"
      done < <(find "$dir" -name ".direnv" -type d 2>/dev/null)
    done)
    if [ -n "$out" ]; then printf '%s\n' "$out"; else echo "(none found)"; fi

# Keeps the newest flake-profile-<hash> pair per .direnv and deletes the rest.
# If the kept guess is ever wrong, direnv just rebuilds the environment on the
# next load — nothing breaks.
[doc("Remove old flake profiles, keeping the newest")]
[group("disk")]
clean-direnv-profiles:
    #!/usr/bin/env bash
    echo "Cleaning old flake profiles from .direnv folders..."
    for dir in {{ code_dirs }}; do
      [ -d "$dir" ] || continue
      while IFS= read -r denv; do
        keep=$(ls -1t "$denv"/flake-profile-* 2>/dev/null | grep -v '\.rc$' | head -1)
        [ -n "$keep" ] || continue
        for profile in "$denv"/flake-profile-*; do
          case "$profile" in *.rc) continue ;; esac
          [ "$profile" = "$keep" ] && continue
          echo "  Removing $(basename "$profile") from $denv"
          rm -f "$profile" "${profile}.rc"
        done
      done < <(find "$dir" -name ".direnv" -type d 2>/dev/null)
    done
    echo "Done."

[doc("Remove result symlinks older than stale_days")]
[group("disk")]
clean-results:
    #!/usr/bin/env bash
    echo "Removing result symlinks older than {{ stale_days }} days..."
    for dir in {{ code_dirs }} {{ justfile_directory() }}; do
      [ -d "$dir" ] || continue
      find "$dir" \( -name "result" -o -name "result-*" \) -type l -mtime +{{ stale_days }} -print -delete 2>/dev/null
    done
    echo "Done."

[doc("Remove .direnv from projects with no git activity in stale_days")]
[group("disk")]
clean-direnvs:
    @{{ justfile_directory() }}/scripts/stale-dirs.sh clean direnv {{ stale_days }} {{ code_dirs }}

[doc("Remove Rust target/ dirs from projects with no git activity in stale_days")]
[group("disk")]
clean-targets:
    @{{ justfile_directory() }}/scripts/stale-dirs.sh clean target {{ stale_days }} {{ code_dirs }}

# Tools run under sudo (trivy, for one) leave root-owned cache dirs that a
# plain rm cannot delete, so fall back to sudo when the dir is not writable.
[doc("Clean nix and other re-downloadable tool caches")]
[group("disk")]
clean-caches:
    #!/usr/bin/env bash
    echo "Cleaning caches..."
    for name in {{ safe_cache_dirs }}; do
      dir="$HOME/.cache/$name"
      if [ -d "$dir" ]; then
        size=$(sudo du -sh "$dir" 2>/dev/null | cut -f1)
        if [ -w "$dir" ]; then rm -rf "$dir"; else sudo rm -rf "$dir"; fi
        printf "  Removed ~/.cache/%-22s (%s)\n" "$name" "$size"
      fi
    done
    echo "Done."

# The go module cache is read-only on disk, so make it writable before rm.
[doc("Remove pnpm, gem, npm, cargo and go module stores (re-downloadable)")]
[group("disk")]
clean-stores:
    #!/usr/bin/env bash
    echo "Removing package stores..."
    for rel in {{ safe_store_dirs }}; do
      dir="$HOME/$rel"
      if [ -d "$dir" ]; then
        size=$(du -sh "$dir" 2>/dev/null | cut -f1)
        chmod -R u+w "$dir" 2>/dev/null
        rm -rf "$dir"
        printf "  Removed ~/%-28s (%s)\n" "$rel" "$size"
      fi
    done
    echo "Done."

# docker system prune leaves layer dirs behind in overlay2 that no image or
# container references. They can only be removed with the daemon stopped, so
# this refuses to run while any image or container exists. Files in the layers
# belong to subordinate UIDs, so find and rm run in a user namespace that
# maps those UIDs (unshare --map-auto) and not through sudo.
[doc("Remove orphaned overlay2 layers (only when docker holds no images or containers)")]
[group("disk")]
clean-docker-layers:
    #!/usr/bin/env bash
    if ! docker info >/dev/null 2>&1; then echo "docker not running"; exit 0; fi
    if [ -n "$(docker ps -aq)" ] || [ -n "$(docker images -q)" ]; then
      echo "docker still has images or containers; run just clean first"; exit 1
    fi
    before=$(unshare --map-root-user --map-auto du -sh "{{ docker_data }}/overlay2" 2>/dev/null | cut -f1)
    systemctl --user stop docker.service
    unshare --map-root-user --map-auto find "{{ docker_data }}/overlay2" "{{ docker_data }}/buildkit" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
    systemctl --user start docker.service
    echo "Removed orphaned docker layers ($before)"

[doc("Full cleanup (stale items + Rust targets + old profiles + caches + stores + gc + docker layers)")]
[group("disk")]
clean-all: clean-results clean-direnvs clean-targets clean-direnv-profiles clean-caches clean-stores clean clean-docker-layers
    @echo ""
    @echo "=== Full cleanup complete ==="
