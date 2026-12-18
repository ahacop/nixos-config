{ config, ... }:
let
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.vm = {
    imports = [
      nixos.common
      nixos.guest
      nixos.dictation
      nixos.niri
      nixos.printing
      nixos.networking
      nixos.mac-host
    ];
  };

  flake.modules.homeManager.vm = {
    imports = [
      homeManager.common
      homeManager.noctalia
      homeManager.firefox
      homeManager.ghostty
      homeManager.ebook-reading
    ];
  };
}
