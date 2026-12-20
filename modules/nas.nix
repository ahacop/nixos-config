{
  flake.modules.nixos.nas = {
    fileSystems."/mnt/media" = {
      device = "kiss-a-pug.local:/volume1/Media";
      fsType = "nfs";
      options = [
        "nfsvers=4.1"
        "noauto"
        "nofail"
        "x-systemd.automount"
        "x-systemd.idle-timeout=600"
        "x-systemd.mount-timeout=15"
      ];
    };
  };
}
