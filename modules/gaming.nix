{ config, ... }:
let
  inherit (config) user;
in
{
  flake.modules.nixos.gaming =
    { pkgs, ... }:
    {
      programs.steam = {
        enable = true;
        gamescopeSession.enable = true;
      };

      programs.gamemode.enable = true;

      environment.systemPackages = [ pkgs.heroic ];

      hardware.graphics = {
        enable = true;
        enable32Bit = true;
      };

      services.pipewire.alsa.support32Bit = true;

      hardware.bluetooth = {
        enable = true;
        powerOnBoot = true;
      };

      hardware.xpadneo.enable = true;

      hardware.logitech.wireless = {
        enable = true;
        enableGraphical = true;
      };

      services.greetd = {
        enable = true;
        settings = {
          initial_session = {
            command = "steam-gamescope";
            inherit user;
          };
          default_session.command = "${pkgs.tuigreet}/bin/tuigreet --cmd steam-gamescope";
        };
      };
    };
}
