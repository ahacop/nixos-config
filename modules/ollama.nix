{
  flake.modules.nixos.ollama =
    { config, pkgs, ... }:
    {
      services.ollama = {
        enable = true;
        package = pkgs.ollama-rocm;
        host = "0.0.0.0";
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ config.services.ollama.port ];
    };
}
