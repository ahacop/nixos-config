{ config, ... }:
let
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.mac-vm = {
    imports = [
      nixos.guest
      nixos.dictation
      nixos.niri
      nixos.printing
      nixos.networking
      nixos.mac-host
      nixos.rex
      nixos.tailscale
    ];

    home-manager.sharedModules = [ homeManager.mac-vm ];
  };

  flake.modules.homeManager.mac-vm = {
    imports = [
      homeManager.noctalia
      homeManager.firefox
      homeManager.ghostty
      homeManager.ebook-reading
    ];
  };
}
