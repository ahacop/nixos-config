{ inputs, config, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.pihole-host = {
    imports = [
      nixos.core
      nixos.ssh-server
      nixos.raspberry-pi
      nixos.pihole
      nixos.tailscale
    ];

    networking.hostName = "pihole";

    services.avahi = {
      enable = true;
      nssmdns4 = true;
      settings.publish = {
        disable-publishing = false;
        publish-addresses = true;
      };
    };

    system.stateVersion = "27.05";
  };

  flake.nixosConfigurations.pihole = inputs.nixpkgs.lib.nixosSystem {
    modules = [ nixos.pihole-host ];
  };
}
