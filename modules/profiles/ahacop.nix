# The personal profile: common plus clean-disk, the ebook production tools,
# the Transmission MCP server and the personal git signing key. Any machine for
# personal work imports it.
{ config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.ahacop = {
    imports = [
      nixos.common
      nixos.clean-disk
    ];

    home-manager.users.${user}.imports = [ homeManager.ahacop ];
  };

  flake.modules.homeManager.ahacop = {
    imports = [
      homeManager.common
      homeManager.ebook-production
      homeManager.transmission-mcp
    ];

    git.signingKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBV/HHQ0w3gMEOnwVvGUCnFJa8qlUCCAuLn26sNzRzk8"
    ];
  };
}
