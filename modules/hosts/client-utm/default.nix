# The client-work VM under UTM: the client profile and the Mac
# VM desktop on utm-guest.
{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.client-utm = {
    imports = [
      nixos.client
      nixos.mac-vm
      nixos.utm-guest
    ];

    # `just switch` builds the configuration with this host's name, so the
    # hostname and the name of the nixosConfiguration must match.
    networking.hostName = "client-utm";

    # The NixOS release this machine was first installed with. It sets the
    # defaults for stateful data such as database formats. Do not change it on
    # upgrades.
    system.stateVersion = "26.11";

    home-manager.users.${user} = {
      # The release home-manager was first used with on this machine. Do not
      # change it on upgrades.
      home.stateVersion = "26.11";
    };
  };

  flake.nixosConfigurations.client-utm = inputs.nixpkgs.lib.nixosSystem {
    modules = [ nixos.client-utm ];
  };
}
