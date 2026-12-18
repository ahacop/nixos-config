{ inputs, ... }:
{
  flake.modules.nixos.vm-disk =
    { config, lib, ... }:
    {
      imports = [ inputs.disko.nixosModules.disko ];

      options.guest.diskDevice = lib.mkOption {
        type = lib.types.str;
        example = "/dev/disk/by-id/nvme-VMware_Virtual_NVMe_Disk_VMware_NVME_0000";
        description = "The VM's one disk, which disko partitions and formats at install.";
      };

      config.disko.devices.disk.main = {
        type = "disk";
        device = config.guest.diskDevice;
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "512M";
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
    };
}
