{
  flake.modules.nixos.tailscale =
    { config, lib, ... }:
    let
      cfg = config.services.tailscale;
    in
    {
      services.tailscale.enable = true;

      systemd.services.tailscale-serve = lib.mkIf cfg.serve.enable {
        serviceConfig.ExecStartPre = "${lib.getExe cfg.package} wait --timeout=60s";
      };
    };
}
