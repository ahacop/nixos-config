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
        environmentVariables = {
          OLLAMA_CONTEXT_LENGTH = "65536";
          OLLAMA_KEEP_ALIVE = "2h";
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ port ];

      services.tailscale.serve = {
        enable = true;
        services.ollama.endpoints = {
          "tcp:80" = "http://localhost:${toString port}";
          "tcp:443" = "tls-terminated-tcp://localhost:${toString port}";
          "tcp:${toString port}" = "tcp://localhost:${toString port}";
        };
      };
    };
}
