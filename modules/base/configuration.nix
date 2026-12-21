# What every host with a login session gets on top of core: the boot loader,
# the kernel, zsh as the login shell, and the features audio, cli-tools,
# containers and ssh. Settings for one host only go in that host's module in
# modules/hosts/.
{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.configuration =
    { pkgs, ... }:
    {
      imports = [
        nixos.core
        nixos.audio
        nixos.cli-tools
        nixos.containers
        nixos.ssh
      ];

      users.users.${user}.shell = pkgs.zsh;

      boot = {
        # From the nixpkgs-kernel input in flake.nix, which `just pin-kernel` can fix
        # to one nixpkgs rev.
        kernelPackages =
          inputs.nixpkgs-kernel.legacyPackages.${pkgs.stdenv.hostPlatform.system}.linuxPackages_latest;
        loader = {
          systemd-boot.enable = true;
          systemd-boot.configurationLimit = 10;
          efi.canTouchEfiVariables = true;
        };
      };

      environment.systemPackages = [ pkgs.chromium ];

      programs.zsh.enable = true;

      services.sysstat.enable = true;

      # The desktop modules turn speech-dispatcher on by default. Nothing here
      # uses it, and it pulls in espeak-ng and the mbrola voices, about 2.3G.
      services.speechd.enable = false;
    };
}
