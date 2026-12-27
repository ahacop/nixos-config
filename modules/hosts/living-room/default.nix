{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.living-room = { pkgs, ... }: {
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
