#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

declare -A fixes=(
  [audiobookshelf-overlay.nix]="d9cebdec6a04"
  [devenv-overlay.nix]="71f7d8940d87"
  [open-webui-overlay.nix]="6c26ad9b8 b87c95eec 80d12c59f"
  [solaar-overlay.nix]="d3af01b570dc"
)

rev=$(jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked.rev' flake.lock)
echo "Checking the overlays against nixpkgs ${rev:0:12}"

failed=0
for path in modules/*-overlay.nix; do
  [ -e "$path" ] || continue
  commits=${fixes[${path##*/}]:-}
  if [ -z "$commits" ]; then
    echo "$path: no fix commit is listed in scripts/check-overlays.sh"
    failed=1
    continue
  fi

  missing=""
  unknown=""
  for commit in $commits; do
    status=$(gh api "repos/NixOS/nixpkgs/compare/$commit...$rev" --jq .status 2>/dev/null) || status=""
    case "$status" in
      ahead | identical) ;;
      behind | diverged) missing="$missing $commit" ;;
      *) unknown="$unknown $commit" ;;
    esac
  done

  if [ -n "$unknown" ]; then
    echo "$path: GitHub gave no answer for$unknown"
    failed=1
  elif [ -n "$missing" ]; then
    echo "$path: keep it, nixpkgs does not have$missing"
  else
    echo "$path: delete it, nixpkgs has the fix"
  fi
done

exit "$failed"
