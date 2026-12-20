{
  flake.modules.nixos.audiobookshelf =
    { config, ... }:
    let
      inherit (config.services.audiobookshelf) port;
      media = "/mnt/media";
    in
    {
      services.audiobookshelf = {
        enable = true;
        host = "0.0.0.0";
        port = 13378;
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ port ];

      systemd.services.audiobookshelf = {
        unitConfig.RequiresMountsFor = media;
        serviceConfig.BindReadOnlyPaths = [
          "${media}/Books/Audio\\x20Books:/audiobooks"
          "${media}/Podcasts:/podcasts"
          "${media}/Radio:/radio"
        ];
      };
    };
}
