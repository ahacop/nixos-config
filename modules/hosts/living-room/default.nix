{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.living-room = {
    imports = [
      nixos.common
      nixos.gaming
      nixos.kvm-host
      nixos.tailscale
    ];

    networking.hostName = "living-room";

    nixpkgs.hostPlatform = "x86_64-linux";

    boot.initrd.availableKernelModules = [
      "nvme"
      "xhci_pci"
      "ahci"
      "usbhid"
      "usb_storage"
      "sd_mod"
    ];

    networking.networkmanager.enable = true;

    users.users.${user}.extraGroups = [ "networkmanager" ];

    hardware = {
      enableRedistributableFirmware = true;
      cpu.amd.updateMicrocode = true;
    };

    fileSystems = {
      "/" = {
        device = "/dev/disk/by-label/nixos";
        fsType = "ext4";
      };

      "/boot" = {
        device = "/dev/disk/by-label/boot";
        fsType = "vfat";
        options = [
          "fmask=0022"
          "dmask=0022"
        ];
      };

      "/home" = {
        device = "/dev/disk/by-label/home";
        fsType = "ext4";
      };

      "/var/lib/kvm-vms" = {
        device = "/dev/disk/by-label/vms";
        fsType = "ext4";
        options = [ "nofail" ];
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
