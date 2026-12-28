{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.living-room-client = {
    imports = [
      nixos.client
      nixos.auto-upgrade
      nixos.home-sync
      nixos.kvm-guest
      nixos.rex
      nixos.tailscale
    ];

    networking.hostName = "living-room-client";

    homeSync.partner = "client-vm";

    system.stateVersion = "27.05";

    home-manager.users.${user}.home.stateVersion = "27.05";
  };

  flake.nixosConfigurations.living-room-client = inputs.nixpkgs.lib.nixosSystem {
    modules = [ nixos.living-room-client ];
  };
}
