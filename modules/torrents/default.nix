{ config, ... }:
let
  inherit (config) user;
in
{
  flake.modules.nixos.torrents =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      netns = "torrents";
      iface = "pia";
      rpcPort = 9091;
      prowlarrPort = 9696;
      envFile = "/etc/pia.env";
      resolvConf = "/etc/netns/${netns}/resolv.conf";
      torrentsDir = "/home/${user}/Torrents";
      netnsUnit = "torrents-netns.service";

      piaCa = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/pia-foss/manual-connections/645377e87238a52596c004f760d238e3faea68d1/ca.rsa.4096.crt";
        sha256 = "1av6dilvm696h7pb5xn91ibw0mrziqsnwk51y8a7da9y8g8v3s9j";
      };

      scriptEnv = ''
        export NETNS=${netns}
        export IFACE=${iface}
        export RPC_PORT=${toString rpcPort}
      '';

      vpn = pkgs.writeShellApplication {
        name = "torrents-vpn";
        runtimeInputs = with pkgs; [
          coreutils
          curl
          gawk
          iproute2
          jq
          transmission_4
          wireguard-tools
        ];
        text = scriptEnv + builtins.readFile ./pia-vpn.sh;
      };

      status = pkgs.writeShellApplication {
        name = "torrents-status";
        runtimeInputs = with pkgs; [
          coreutils
          curl
          gawk
          gnugrep
          iproute2
          transmission_4
          util-linux
          wireguard-tools
        ];
        text = scriptEnv + builtins.readFile ./status.sh;
      };

      mkProxySocket = port: {
        wantedBy = [ "sockets.target" ];
        listenStreams = [ (toString port) ];
      };

      mkProxyService = target: port: {
        after = [
          netnsUnit
          target
        ];
        bindsTo = [ netnsUnit ];
        serviceConfig = {
          ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd 127.0.0.1:${toString port}";
          NetworkNamespacePath = "/run/netns/${netns}";
          DynamicUser = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          NoNewPrivileges = true;
        };
      };
    in
    {
      boot.kernelModules = [ "wireguard" ];

      environment.systemPackages = [
        pkgs.rustmission
        status
      ];

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
        rpcPort
        prowlarrPort
      ];

      services.tailscale.serve = {
        enable = true;
        services.transmission.endpoints = {
          "tcp:80" = "http://localhost:${toString rpcPort}";
          "tcp:443" = "tls-terminated-tcp://localhost:${toString rpcPort}";
        };
        services.prowlarr.endpoints = {
          "tcp:80" = "http://localhost:${toString prowlarrPort}";
          "tcp:443" = "tls-terminated-tcp://localhost:${toString prowlarrPort}";
        };
      };

      systemd.tmpfiles.rules = [ "d ${torrentsDir} 0755 ${user} users -" ];

      systemd.services.torrents-netns = {
        wantedBy = [ "multi-user.target" ];
        before = [
          "transmission.service"
          "prowlarr.service"
        ];
        path = [
          pkgs.iproute2
          pkgs.procps
        ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStop = "${pkgs.iproute2}/bin/ip netns del ${netns}";
        };
        script = ''
          ip netns del ${netns} 2>/dev/null || true
          ip netns add ${netns}
          ip -n ${netns} link set lo up
          ip netns exec ${netns} sysctl -qw net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1
          mkdir -p ${dirOf resolvConf}
          : >${resolvConf}
        '';
      };

      systemd.services.torrents-vpn = {
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [
          "network-online.target"
          netnsUnit
        ];
        bindsTo = [ netnsUnit ];
        unitConfig.ConditionPathExists = envFile;
        environment = {
          PIA_REGION = "swiss";
          PIA_CA = piaCa;
        };
        serviceConfig = {
          Type = "exec";
          EnvironmentFile = envFile;
          ExecStart = "${vpn}/bin/torrents-vpn";
          ExecStopPost = "-${pkgs.iproute2}/bin/ip -n ${netns} link del ${iface}";
          Restart = "always";
          RestartSec = 30;
          RestartSteps = 5;
          RestartMaxDelaySec = 900;
          RestartPreventExitStatus = 78;
        };
      };

      services.transmission = {
        enable = true;
        package = pkgs.transmission_4;
        inherit user;
        group = "users";
        downloadDirPermissions = "755";
        settings = {
          download-dir = "${torrentsDir}/complete";
          incomplete-dir = "${torrentsDir}/incomplete";
          incomplete-dir-enabled = true;
          watch-dir = "${torrentsDir}/watch";
          watch-dir-enabled = true;
          trash-original-torrent-files = true;

          rpc-bind-address = "127.0.0.1";
          rpc-port = rpcPort;
          rpc-host-whitelist = "${config.networking.hostName},${config.networking.hostName}.*,transmission.*";

          peer-port-random-on-start = false;
          port-forwarding-enabled = false;

          ratio-limit = 2;
          ratio-limit-enabled = true;

          speed-limit-up = 1000;
          speed-limit-up-enabled = true;
          alt-speed-up = 625;
          alt-speed-down = 6250;
        };
      };

      systemd.services.transmission = {
        after = [ netnsUnit ];
        bindsTo = [ netnsUnit ];
        serviceConfig = {
          NetworkNamespacePath = "/run/netns/${netns}";
          BindPaths = lib.mkForce [
            "${config.services.transmission.home}/.config/transmission-daemon"
            "${torrentsDir}/complete"
            "${torrentsDir}/incomplete"
            "${torrentsDir}/watch"
          ];
          BindReadOnlyPaths = [ "${resolvConf}:/etc/resolv.conf:norbind" ];
        };
      };

      services.prowlarr = {
        enable = true;
        settings.server = {
          port = prowlarrPort;
          bindaddress = "127.0.0.1";
        };
      };

      systemd.services.prowlarr = {
        after = [ netnsUnit ];
        bindsTo = [ netnsUnit ];
        serviceConfig = {
          NetworkNamespacePath = "/run/netns/${netns}";
          TemporaryFileSystem = "/run:ro";
          BindReadOnlyPaths = [ "${resolvConf}:/run/systemd/resolve/stub-resolv.conf" ];
        };
      };

      systemd.sockets = {
        torrents-rpc = mkProxySocket rpcPort;
        prowlarr-web = mkProxySocket prowlarrPort;
      };

      systemd.services.torrents-rpc = mkProxyService "transmission.service" rpcPort;
      systemd.services.prowlarr-web = mkProxyService "prowlarr.service" prowlarrPort;
    };
}
