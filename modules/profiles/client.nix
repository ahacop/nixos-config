# The client-work profile: common plus clean-disk, nix-ld and the client git
# signing key. Any machine for client work imports it.
{ config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.client = {
    imports = [
      nixos.common
      nixos.clean-disk
      nixos.nix-ld
    ];

    home-manager.users.${user}.imports = [ homeManager.client ];
  };

  flake.modules.homeManager.client = {
    imports = [ homeManager.common ];

    git.signingKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHGZFrPt/m+IiEpwHAp/qpWmyPJVE5NcVlGpK3euexyx"
    ];
  };
}
