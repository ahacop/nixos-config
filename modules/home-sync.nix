{ config, ... }:
let
  inherit (config) user;
in
{
  flake.modules.nixos.home-sync = {
    services.syncthing = {
      enable = true;
      inherit user;
      group = "users";
      dataDir = "/home/${user}";

      settings.options = {
        globalAnnounceEnabled = false;
        localAnnounceEnabled = false;
        relaysEnabled = false;
        natEnabled = false;
        urAccepted = -1;
      };
    };
  };
}
