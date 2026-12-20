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
        upstreams = [ "127.0.0.1#5335" ];
        listeningMode = "ALL";
      };
    };

    services.pihole-web = {
      enable = true;
      ports = [ 80 ];
    };

    systemd.services.pihole-ftl.serviceConfig.EnvironmentFile = "-/etc/pihole-web.env";

    services.unbound = {
      enable = true;
      resolveLocalQueries = false;
      settings = {
        server = {
          interface = [ "127.0.0.1" ];
          port = 5335;
        };
        forward-zone = [
          {
            name = ".";
            forward-tls-upstream = true;
            forward-addr = [
              "1.1.1.1@853#cloudflare-dns.com"
              "1.0.0.1@853#cloudflare-dns.com"
              "9.9.9.9@853#dns.quad9.net"
              "149.112.112.112@853#dns.quad9.net"
            ];
          }
        ];
      };
    };

    networking = {
      nameservers = [
        "1.1.1.1"
        "9.9.9.9"
      ];
      dhcpcd.extraConfig = "nohook resolv.conf";
    };
  };
}
