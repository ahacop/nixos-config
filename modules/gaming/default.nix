{ config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) homeManager;

  retroarchFor =
    pkgs:
    pkgs.retroarch-bare.wrapper {
      settings.input_joypad_driver = "sdl2";
      cores = with pkgs.libretro; [
        atari800
        beetle-ngp
        beetle-pce
        beetle-supergrafx
        beetle-vb
        beetle-wswan
        bluemsx
        cap32
        dosbox-pure
        fbneo
        flycast
        freeintv
        fuse
        gambatte
        gearcoleco
        genesis-plus-gx
        handy
        mame
        mame2016
        mesen
        mgba
        mupen64plus
        picodrive
        prosystem
        scummvm
        snes9x
        stella
        swanstation
        vecx
        virtualjaguar
      ];
    };
in
{
  flake.modules.nixos.gaming =
    { pkgs, ... }:
    let
      launcherArt =
        pkgs.runCommand "steam-launcher-art"
          {
            nativeBuildInputs = [ pkgs.imagemagick ];
            esDe = "${pkgs.es-de}/share/icons/hicolor/scalable/apps/org.es_de.frontend.svg";
            heroic = "${pkgs.heroic-unwrapped}/share/icons/hicolor/scalable/apps/com.heroicgameslauncher.hgl.svg";
          }
          ''
            render() {
              mkdir -p $out/$1
              magick -background none -density 600 $2 -resize 512x512 $out/$1/logo.png
              magick -size 600x900 gradient:'#1b2838-#0b0f14' \( $out/$1/logo.png -resize 360x360 \) -gravity center -composite $out/$1/cover.png
              magick -size 920x430 gradient:'#1b2838-#0b0f14' \( $out/$1/logo.png -resize 300x300 \) -gravity center -composite $out/$1/wide.png
              magick -size 1920x620 gradient:'#1b2838-#0b0f14' $out/$1/hero.png
            }
            render es-de $esDe
            render heroic $heroic
          '';
      steamShortcuts = pkgs.writers.writePython3 "steam-shortcuts" {
        libraries = [ pkgs.python3Packages.vdf ];
      } (builtins.readFile ./steam-shortcuts.py);
      scrapeArtwork = pkgs.writeText "skyscraper-artwork.xml" ''
        <?xml version="1.0" encoding="UTF-8"?>
        <artwork>
          <output type="cover" resource="cover"/>
          <output type="screenshot" resource="screenshot"/>
          <output type="marquee" resource="wheel"/>
          <output type="texture" resource="texture"/>
        </artwork>
      '';
      scrapeRoms = pkgs.writeShellApplication {
        name = "scrape-roms";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.findutils
          pkgs.skyscraper
        ];
        text = ''
          ARTWORK=${scrapeArtwork}
        ''
        + builtins.readFile ./scrape-roms.sh;
      };
      steamSession = pkgs.writeShellScript "steam-session" ''
        ${steamShortcuts} ${launcherArt} || true
        exec steam-gamescope
      '';
      session = "${pkgs.systemd}/bin/systemd-cat --identifier=steam-gamescope ${steamSession}";
    in
    {
      home-manager.sharedModules = [ homeManager.gaming ];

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

      environment.systemPackages = [
        pkgs.es-de
        pkgs.heroic
        pkgs.mednafen
        (retroarchFor pkgs)
        scrapeRoms
      ];

      systemd.user.services.scrape-roms = {
        unitConfig.ConditionPathIsDirectory = "%h/ROMs";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${scrapeRoms}/bin/scrape-roms";
          Nice = 10;
          TimeoutStartSec = "infinity";
        };
      };

      systemd.user.timers.scrape-roms = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "04:00";
          Persistent = true;
        };
      };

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

      services.udev.extraRules = ''
        SUBSYSTEM=="input", ATTRS{idVendor}=="3434", ENV{ID_INPUT_JOYSTICK}=""
      '';

      boot.extraModprobeConfig = ''
        options hid_xpadneo disable_shift_mode=1
      '';

      services.udev.packages = [
        (pkgs.writeTextDir "lib/udev/rules.d/72-xpadneo-disable-hidraw.rules" ''
          ACTION!="remove", DRIVERS=="xpadneo", SUBSYSTEM=="hidraw", MODE:="0000", TAG-="uaccess"
        '')
      ];

      hardware.logitech.wireless.enable = true;

      programs.solaar.enable = true;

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

  flake.modules.homeManager.gaming =
    { pkgs, ... }:
    let
      retroarch = retroarchFor pkgs;
    in
    {
      home.file.".config/retroarch/cores".source =
        "${retroarch}${(builtins.head retroarch.cores).libretroCore}";
    };
}
