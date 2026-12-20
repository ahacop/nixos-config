{
  flake.modules.nixos.pihole = {
    services.pihole-ftl = {
      enable = true;
      openFirewallDNS = true;
      openFirewallWebserver = true;
      queryLogDeleter.enable = true;
      lists = [
        {
          url = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts";
          description = "Steven Black's unified hosts list";
        }
      ];
      settings.dns = {
        upstreams = [
          "1.1.1.1"
          "9.9.9.9"
        ];
        listeningMode = "ALL";
      };
    };

    services.pihole-web = {
      enable = true;
      ports = [ 80 ];
    };

    systemd.services.pihole-ftl.serviceConfig.EnvironmentFile = "-/etc/pihole-web.env";
  };
}
