{
  flake.modules.nixos.open-webui =
    { config, ... }:
    let
      inherit (config.services.open-webui) port;
    in
    {
      services.open-webui = {
        enable = true;
        host = "0.0.0.0";
        port = 8080;
        environment = {
          OLLAMA_BASE_URL = "http://127.0.0.1:${toString config.services.ollama.port}";
          ANONYMIZED_TELEMETRY = "False";
          DO_NOT_TRACK = "True";
          SCARF_NO_ANALYTICS = "True";
          ENABLE_PERSISTENT_CONFIG = "False";
          ENABLE_SIGNUP = "False";
          ENABLE_TITLE_GENERATION = "False";
          ENABLE_TAGS_GENERATION = "False";
          ENABLE_FOLLOW_UP_GENERATION = "False";
          DEFAULT_MODEL_PARAMS = builtins.toJSON { think = "low"; };
        };
      };

      services.ollama.loadModels = [
        "gpt-oss:20b"
        "qwen3.5:9b"
      ];

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ port ];

      services.tailscale.serve = {
        enable = true;
        services.open-webui.endpoints = {
          "tcp:80" = "http://localhost:${toString port}";
          "tcp:443" = "tls-terminated-tcp://localhost:${toString port}";
        };
      };
    };
}
