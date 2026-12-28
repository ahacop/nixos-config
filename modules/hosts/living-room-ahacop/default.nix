{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.living-room-ahacop = {
    imports = [
      nixos.ahacop
      nixos.auto-upgrade
      nixos.home-sync
      nixos.kvm-guest
      nixos.rex
      nixos.tailscale
    ];

    networking.hostName = "living-room-ahacop";

    homeSync.partner = "default";

    system.stateVersion = "27.05";

    home-manager.users.${user}.home.stateVersion = "27.05";
  };

  flake.nixosConfigurations.living-room-ahacop = inputs.nixpkgs.lib.nixosSystem {
    modules = [ nixos.living-room-ahacop ];
  };
}
