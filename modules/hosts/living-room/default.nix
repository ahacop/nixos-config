{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.living-room = { config, pkgs, ... }: {
    imports = [
      nixos.common
      nixos.audiobookshelf
      nixos.auto-upgrade
      nixos.gaming
      nixos.boot-splash
      nixos.hoeg
      nixos.kvm-host
      nixos.nas
      nixos.ollama
      nixos.open-webui
      nixos.rex
      nixos.tailscale
      nixos.torrents
      inputs.disko.nixosModules.disko
    ];

    networking.hostName = "living-room";

    system.autoUpgrade.operation = "boot";

    nix.gc.options = "";

    systemd.services = {
      prune-generations = {
        description = "Keep the default system generation and two others";
        after = [ "nixos-upgrade.service" ];
        serviceConfig.Type = "oneshot";
        path = [ config.nix.package ];
        script = ''
          profile=/nix/var/nix/profiles/system
          default=$(readlink "$profile")
          default=''${default#system-}
          default=''${default%-link}
          booted=$(readlink -f /run/booted-system)

          keep=" $default "
          count=1
          generations=$(for link in "$profile"-*-link; do
            number=''${link#"$profile"-}
            echo "''${number%-link}"
          done | sort -rn)

          for number in $generations; do
            if [ "$(readlink -f "$profile-$number-link")" = "$booted" ]; then
              case "$keep" in
                *" $number "*) ;;
                *)
                  keep="$keep$number "
                  count=$((count + 1))
                  ;;
              esac
              break
            fi
          done

          old=""
          for number in $generations; do
            case "$keep" in *" $number "*) continue ;; esac
            if [ "$count" -lt 3 ]; then
              keep="$keep$number "
              count=$((count + 1))
            else
              old="$old $number"
            fi
          done

          [ -n "$old" ] || exit 0
          nix-env --profile "$profile" --delete-generations $old
          "$profile/bin/switch-to-configuration" boot
        '';
      };
      nixos-upgrade.onSuccess = [ "prune-generations.service" ];
      nix-gc = {
        after = [ "prune-generations.service" ];
        wants = [ "prune-generations.service" ];
      };
    };

    nixpkgs.hostPlatform = "x86_64-linux";

    bootSplash.image = pkgs.requireFile {
      name = "living-room-splash.png";
      hash = "sha256-SHJ5TmibLag8ZD6ZTI32jpghMoKytyvsoDnrtzuxt+g=";
      message = "Add the splash picture to the store: nix-store --add-fixed sha256 living-room-splash.png";
    };

    boot.initrd.kernelModules = [ "amdgpu" ];

    boot.initrd.availableKernelModules = [
      "nvme"
      "xhci_pci"
      "ahci"
      "usbhid"
      "usb_storage"
      "sd_mod"
    ];

    networking.networkmanager = {
      enable = true;
      unmanaged = [ "type:wifi" ];
    };

    users.users.${user}.extraGroups = [ "networkmanager" ];

    hardware = {
      enableRedistributableFirmware = true;
      cpu.amd.updateMicrocode = true;
    };

    disko.devices.disk = {
      system = {
        type = "disk";
        device = "/dev/disk/by-id/ata-CT240BX500SSD1_2105E4F101F9";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "1G";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = [
                  "fmask=0022"
                  "dmask=0022"
                ];
              };
            };
            swap = {
              size = "8G";
              content.type = "swap";
            };
            root = {
              size = "100%";
              content = {
                type = "filesystem";
                format = "ext4";
                mountpoint = "/";
              };
            };
          };
        };
      };

      games = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-Sabrent_Rocket_4.0_2TB_7FD407111BDA92229673";
        content = {
          type = "gpt";
          partitions.home = {
            size = "1000G";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/home";
            };
          };
        };
      };

      vms = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-Force_MP600_2046822900012855450C";
        content = {
          type = "gpt";
          partitions.vms = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/var/lib/kvm-vms";
              mountOptions = [ "nofail" ];
            };
          };
        };
      };
    };

    kvmHost.vms = {
      living-room-ahacop = {
        memory = 24;
        cores = 16;
        diskSize = 400;
        mac = "02:00:00:00:00:01";
      };
      living-room-client = {
        memory = 24;
        cores = 16;
        diskSize = 400;
        mac = "02:00:00:00:00:02";
      };
    };

    system.stateVersion = "27.05";

    home-manager.users.${user} = {
      imports = [ homeManager.common ];

      home.stateVersion = "27.05";
    };
  };

  flake.nixosConfigurations.living-room = inputs.nixpkgs.lib.nixosSystem {
    modules = [ nixos.living-room ];
  };
}
