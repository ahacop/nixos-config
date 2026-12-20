{
  flake.modules.nixos.ollama =
    { config, pkgs, ... }:
    let
      inherit (config.services.ollama) port;
    in
    {
      services.ollama = {
        enable = true;
        package = pkgs.ollama-rocm;
        host = "0.0.0.0";
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ port ];

      services.tailscale.serve = {
        enable = true;
        services.ollama.endpoints = {
          "tcp:443" = "http://localhost:${toString port}";
          "tcp:${toString port}" = "tcp://localhost:${toString port}";
        };
      };
    };
}
