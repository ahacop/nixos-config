# What every machine gets: the base, the features that do not depend on a
# desktop session or on the Mac, and the home-manager wiring. A profile
# imports this. The mac-vm profile adds what a VM on the Mac gets.
{ inputs, config, ... }:
let
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.common = {
    imports = [
      nixos.configuration
      inputs.home-manager.nixosModules.default

      # Features with a NixOS part. A feature that also has a home-manager
      # part adds it to home-manager.sharedModules itself.
      nixos.dictionary
      nixos.theme
      nixos.writing
      nixos.notes
    ];

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
    };
  };

  flake.modules.homeManager.common = {
    imports = [
      homeManager.home

      # Features with only a home-manager part.
      homeManager.nixvim
      homeManager.zsh
      homeManager.git
      homeManager.tmux
      homeManager.llm-agents
    ];
  };
}
