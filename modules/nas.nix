{ config, ... }:
let
  inherit (config) user;
in
{
  flake.modules.nixos.nas =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.cifs-utils ];

      fileSystems."/mnt/media" = {
        device = "//kiss-a-pug.local/Media";
        fsType = "cifs";
        options = [
          "credentials=/etc/kiss-a-pug.credentials"
          "uid=${user}"
          "gid=users"
          "noauto"
          "nofail"
          "x-systemd.automount"
          "x-systemd.idle-timeout=600"
          "x-systemd.mount-timeout=15"
        ];
      };
    };
}
