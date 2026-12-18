{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.nixos.rex = {
    home-manager.sharedModules = [ homeManager.rex ];

    users.users.${user}.linger = true;
  };

  flake.modules.homeManager.rex = {
    imports = [ inputs.rex.homeManagerModules.default ];

    programs.rex = {
      enable = true;
      sshGuard = false;
    };

    services.rex.enable = true;
  };
}
