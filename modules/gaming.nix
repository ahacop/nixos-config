{ config, ... }:
let
  inherit (config) user;
in
{
  flake.modules.nixos.gaming =
    { pkgs, ... }:
    let
      session = "${pkgs.systemd}/bin/systemd-cat --identifier=steam-gamescope steam-gamescope";
    in
    {
      programs.steam = {
        enable = true;
        gamescopeSession = {
          enable = true;
          args = [
            "-F"
            "fsr"
          ];
        };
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

      boot.extraModprobeConfig = ''
        options hid_xpadneo disable_shift_mode=1
      '';

      services.udev.packages = [
        (pkgs.writeTextDir "lib/udev/rules.d/72-xpadneo-disable-hidraw.rules" ''
          ACTION!="remove", DRIVERS=="xpadneo", SUBSYSTEM=="hidraw", MODE:="0000", TAG-="uaccess"
        '')
      ];

      hardware.logitech.wireless = {
        enable = true;
        enableGraphical = true;
      };

      services.greetd = {
        enable = true;
        settings = {
          initial_session = {
            command = session;
            inherit user;
          };
          default_session.command = "${pkgs.tuigreet}/bin/tuigreet --cmd '${session}'";
        };
      };
    };
}
