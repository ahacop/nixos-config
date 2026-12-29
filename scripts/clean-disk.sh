#!/usr/bin/env bash

set -u

self=$(readlink -f "$0")
stale_dirs=$(dirname "$self")/stale-dirs.sh
stale_days=30
code_dir="$HOME/code"
result_dirs=("$code_dir" "$HOME/nixos-config")
docker_data="${XDG_DATA_HOME:-$HOME/.local/share}/docker"

safe_cache_dirs=(nix trivy ms-playwright puppeteer chrome-devtools-mcp pip deno bundix go-build .bun pnpm chromium informers)
safe_store_dirs=(.local/share/pnpm/store .local/share/gem .npm/_cacache .npm/_npx .cargo/registry go/pkg/mod)

all_steps=(results direnvs targets direnv-profiles caches stores generations docker-layers)

usage() {
  cat <<EOF
usage: clean-disk [STEP...]

With no STEP, clean-disk runs all and then optimize.

Steps that delete:
  all              every step in this group, in this order
  results          result symlinks older than $stale_days days
  direnvs          .direnv in projects with no git activity in $stale_days days
  targets          Rust target/ in projects with no git activity in $stale_days days
  direnv-profiles  old flake profiles in .direnv, except the newest
  caches           re-downloadable tool caches
  stores           pnpm, gem, npm, cargo and go module stores
  generations      old generations, unused store paths and unused docker data
  docker-layers    orphaned docker layers, when docker holds no images or containers

Step that links equal files in the Nix store:
  optimize

Steps that only report:
  status  stale-results  stale-direnvs  stale-targets  bloated-direnvs
EOF
}

find_results() {
  local dir
  for dir in "${result_dirs[@]}"; do
    [ -d "$dir" ] || continue
    find "$dir" \( -name "result" -o -name "result-*" \) -type l -mtime +"$stale_days" "$@" 2>/dev/null
  done
  return 0
}

find_direnvs() {
  [ -d "$code_dir" ] || return 0
  find "$code_dir" -name ".direnv" -type d 2>/dev/null
}

flake_profiles() {
  ls -1td "$1"/flake-profile-* 2>/dev/null | grep -v '\.rc$'
}

print_or_none() {
  if [ -n "$1" ]; then printf '%s\n' "$1"; else echo "(none found)"; fi
}

clean_results() {
  echo "Removing result symlinks older than $stale_days days..."
  find_results -print -delete
  echo "Done."
}

clean_direnv_profiles() {
  local denv keep profile
  echo "Cleaning old flake profiles from .direnv folders..."
  while IFS= read -r denv; do
    keep=$(flake_profiles "$denv" | head -1)
    [ -n "$keep" ] || continue
    while IFS= read -r profile; do
      [ "$profile" = "$keep" ] && continue
      echo "  Removing $(basename "$profile") from $denv"
      rm -f "$profile" "$profile.rc"
    done < <(flake_profiles "$denv")
  done < <(find_direnvs)
  echo "Done."
}

clean_caches() {
  local name dir size
  echo "Cleaning caches..."
  for name in "${safe_cache_dirs[@]}"; do
    dir="$HOME/.cache/$name"
    [ -d "$dir" ] || continue
    size=$(sudo du -sh "$dir" 2>/dev/null | cut -f1)
    if [ -w "$dir" ]; then rm -rf "$dir"; else sudo rm -rf "$dir"; fi
    printf "  Removed ~/.cache/%-22s (%s)\n" "$name" "$size"
  done
  echo "Done."
}

clean_stores() {
  local rel dir size
  echo "Removing package stores..."
  for rel in "${safe_store_dirs[@]}"; do
    dir="$HOME/$rel"
    [ -d "$dir" ] || continue
    size=$(du -sh "$dir" 2>/dev/null | cut -f1)
    chmod -R u+w "$dir" 2>/dev/null
    rm -rf "$dir"
    printf "  Removed ~/%-28s (%s)\n" "$rel" "$size"
  done
  echo "Done."
}

clean_generations() {
  sudo nix-env -p /nix/var/nix/profiles/system --delete-generations old &&
    nix-collect-garbage -d &&
    sudo /nix/var/nix/profiles/system/bin/switch-to-configuration boot || return 1
  docker system prune -a --volumes -f || true
}

clean_docker_layers() {
  local before
  if ! docker info >/dev/null 2>&1; then
    echo "docker not running"
    return 0
  fi
  if [ -n "$(docker ps -aq)" ] || [ -n "$(docker images -q)" ]; then
    echo "docker still has images or containers, so its layers stay"
    return 0
  fi
  before=$(unshare --map-root-user --map-auto du -sh "$docker_data/overlay2" 2>/dev/null | cut -f1)
  systemctl --user stop docker.service || return 1
  unshare --map-root-user --map-auto find "$docker_data/overlay2" "$docker_data/buildkit" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  systemctl --user start docker.service || return 1
  echo "Removed orphaned docker layers ($before)"
}

show_status() {
  local name rel size
  echo "=== Disk Usage Overview ==="
  echo ""
  echo "Filesystem:"
  df -h / | tail -1 | awk '{printf "  Used: %s / %s (%s)\n", $3, $2, $5}'
  echo ""
  echo "Nix store:"
  du -sh /nix/store 2>/dev/null | awk '{printf "  Size: %s\n", $1}'
  echo "  GC roots: $(find /nix/var/nix/gcroots/auto -mindepth 1 2>/dev/null | wc -l)"
  echo ""
  echo "Caches:"
  for name in "${safe_cache_dirs[@]}"; do
    [ -d "$HOME/.cache/$name" ] || continue
    size=$(du -sh "$HOME/.cache/$name" 2>/dev/null | cut -f1)
    printf "  ~/.cache/%-22s %s\n" "$name" "$size"
  done
  if [ -d "$HOME/.cache/mozilla" ]; then
    size=$(du -sh "$HOME/.cache/mozilla" 2>/dev/null | cut -f1)
    printf "  ~/.cache/%-22s %s (not cleaned)\n" "mozilla" "$size"
  fi
  echo ""
  echo "Package stores:"
  for rel in "${safe_store_dirs[@]}"; do
    [ -d "$HOME/$rel" ] || continue
    size=$(du -sh "$HOME/$rel" 2>/dev/null | cut -f1)
    printf "  ~/%-28s %s\n" "$rel" "$size"
  done
  echo ""
  echo "Docker:"
  if docker info >/dev/null 2>&1; then
    docker system df --format 'table  {{.Type}}\t{{.Size}}\t{{.Reclaimable}}'
    echo "  clean-disk does not remove named volumes. List them with: docker volume ls"
  else
    echo "  (not running)"
  fi
}

stale_results() {
  local out
  echo "=== Result symlinks older than $stale_days days ==="
  echo ""
  out=$(find_results -printf '%TY-%Tm-%Td  %p\n' | sort)
  print_or_none "$out"
}

bloated_direnvs() {
  local out denv count newest size
  echo "=== .direnv folders with multiple profiles ==="
  echo ""
  out=$(while IFS= read -r denv; do
    count=$(flake_profiles "$denv" | wc -l)
    [ "$count" -gt 1 ] || continue
    newest=$(flake_profiles "$denv" | head -1)
    size=$(du -sh "$denv" 2>/dev/null | cut -f1)
    printf "%-8s %2d profiles  %s  (newest: %s)\n" "$size" "$count" "$denv" "$(basename "$newest")"
  done < <(find_direnvs))
  print_or_none "$out"
}

run_step() {
  case "$1" in
    all) run_steps "${all_steps[@]}" ;;
    results) clean_results ;;
    direnvs) "$stale_dirs" clean direnv "$stale_days" "$code_dir" ;;
    targets) "$stale_dirs" clean target "$stale_days" "$code_dir" ;;
    direnv-profiles) clean_direnv_profiles ;;
    caches) clean_caches ;;
    stores) clean_stores ;;
    generations) clean_generations ;;
    docker-layers) clean_docker_layers ;;
    optimize) nix-store --optimize ;;
    status) show_status ;;
    stale-results) stale_results ;;
    stale-direnvs) "$stale_dirs" list direnv "$stale_days" "$code_dir" ;;
    stale-targets) "$stale_dirs" list target "$stale_days" "$code_dir" ;;
    bloated-direnvs) bloated_direnvs ;;
  esac
}

run_steps() {
  local step failed=0
  for step in "$@"; do
    run_step "$step" || {
      echo "clean-disk: $step failed" >&2
      failed=1
    }
  done
  return "$failed"
}

for step in "$@"; do
  case "$step" in
    all | results | direnvs | targets | direnv-profiles | caches | stores | generations | docker-layers) ;;
    optimize | status | stale-results | stale-direnvs | stale-targets | bloated-direnvs) ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "clean-disk: unknown step: $step" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [ $# -eq 0 ]; then
  run_steps all optimize
  status=$?
  df -h /
  exit "$status"
fi

run_steps "$@"
