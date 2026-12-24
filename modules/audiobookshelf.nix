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

      services.tailscale.serve = {
        enable = true;
        services.audiobookshelf.endpoints = {
          "tcp:80" = "http://localhost:${toString port}";
          "tcp:443" = "tls-terminated-tcp://localhost:${toString port}";
        };
      };

      systemd.services.audiobookshelf = {
        unitConfig.RequiresMountsFor = media;
        serviceConfig.ReadOnlyPaths = [ media ];
      };
    };
}
