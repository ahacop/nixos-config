{
  flake.modules.nixos.kvm-guest =
    {
      config,
      lib,
      pkgs,
      modulesPath,
      ...
    }:
    {
      imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

      nixpkgs.hostPlatform = "x86_64-linux";

      boot = {
        growPartition = true;
        kernelParams = [ "console=ttyS0,115200" ];
      };

      fileSystems = {
        "/" = {
          device = "/dev/disk/by-label/nixos";
          fsType = "ext4";
          autoResize = true;
        };

        "/boot" = {
          device = "/dev/disk/by-label/ESP";
          fsType = "vfat";
          options = [
            "fmask=0022"
            "dmask=0022"
          ];
        };
      };

      services.fstrim.enable = true;

      networking.firewall.enable = false;

      services.avahi = {
        enable = true;
        nssmdns4 = true;
        settings.publish = {
          disable-publishing = false;
          publish-addresses = true;
        };
      };

      system.build.kvmImage = import (modulesPath + "/../lib/make-disk-image.nix") {
        inherit lib config pkgs;
        format = "raw";
        partitionTableType = "efi";
        bootSize = "1G";
        diskSize = "auto";
      };
    };
}
