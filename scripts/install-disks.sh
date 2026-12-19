#!/usr/bin/env bash
set -euo pipefail

name=$1
flake=$(dirname "$(dirname "$(readlink -f "$0")")")
nix=(nix --extra-experimental-features "nix-command flakes")

partition() {
  case $1 in
    *[0-9]) echo "${1}p$2" ;;
    *) echo "$1$2" ;;
  esac
}

has_disko=$("${nix[@]}" eval "$flake#nixosConfigurations.$name.options" --apply 'o: o ? disko')

if [ "$has_disko" = true ]; then
  script=$("${nix[@]}" build --no-link --print-out-paths \
    "$flake#nixosConfigurations.$name.config.system.build.destroyFormatMount")
  "$script/bin/disko-destroy-format-mount" --yes-wipe-all-disks
else
  parted "$HDDEV" -- mklabel gpt
  parted "$HDDEV" -- mkpart primary 512MB -8GB
  parted "$HDDEV" -- mkpart primary linux-swap -8GB 100%
  parted "$HDDEV" -- mkpart ESP fat32 1MB 512MB
  parted "$HDDEV" -- set 3 esp on
  sleep 1
  mkfs.ext4 -L nixos "$(partition "$HDDEV" 1)"
  mkswap -L swap "$(partition "$HDDEV" 2)"
  mkfs.fat -F 32 -n boot "$(partition "$HDDEV" 3)"
  sleep 1
  mount /dev/disk/by-label/nixos /mnt
  mkdir -p /mnt/boot
  mount /dev/disk/by-label/boot /mnt/boot
fi
