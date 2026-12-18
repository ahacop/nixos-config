# The client-work profile: common plus nix-ld and the client git
# signing key. Any machine for client work imports it.
{ config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.tryhackme = {
    imports = [
      nixos.common
      nixos.nix-ld
    ];

    home-manager.users.${user}.imports = [ homeManager.tryhackme ];
  };

  flake.modules.homeManager.tryhackme = {
    imports = [ homeManager.common ];

    git.signingKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHGZFrPt/m+IiEpwHAp/qpWmyPJVE5NcVlGpK3euexyx"
    ];
  };
}
