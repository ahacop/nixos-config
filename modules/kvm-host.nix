{
  flake.modules.nixos.kvm-host =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.kvmHost;
      stateDir = "/var/lib/kvm-vms";
      runDir = "/run/kvm-vms";
      names = lib.attrNames cfg.vms;
      namePattern = lib.concatStringsSep "|" names;

      checkName = ''
        if [ $# -lt 1 ]; then
          echo "usage: $(basename "$0") <${namePattern}>" >&2
          exit 1
        fi
        name=$1
        case "$name" in
          ${namePattern}) ;;
          *)
            echo "unknown VM: $name. The VMs are: ${lib.concatStringsSep ", " names}" >&2
            exit 1
            ;;
        esac
      '';

      startScript =
        index: name: vm:
        pkgs.writeShellScript "kvm-vm-${name}-start" ''
          set -eu
          dir=${stateDir}/${name}
          if [ ! -e "$dir/disk.raw" ]; then
            echo "${name} has no disk. Run: vm-create ${name}" >&2
            exit 1
          fi
          if [ ! -e "$dir/OVMF_VARS.fd" ]; then
            install -m 600 ${pkgs.OVMF.variables} "$dir/OVMF_VARS.fd"
          fi
          exec qemu-system-x86_64 \
            -name ${name} \
            -nodefaults \
            -machine q35,accel=kvm \
            -cpu host \
            -smp ${toString vm.cores} \
            -m ${toString vm.memory}G \
            -drive if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.firmware} \
            -drive if=pflash,format=raw,unit=1,file="$dir/OVMF_VARS.fd" \
            -drive if=none,id=disk0,format=raw,file="$dir/disk.raw",cache=none,aio=native,discard=unmap \
            -device virtio-blk-pci,drive=disk0 \
            -netdev tap,id=net0,ifname=vmtap${toString index},script=no,downscript=no \
            -device virtio-net-pci,netdev=net0,mac=${vm.mac} \
            -device virtio-rng-pci \
            -display none \
            -serial unix:${runDir}/${name}/serial.sock,server=on,wait=off \
            -monitor unix:${runDir}/${name}/monitor.sock,server=on,wait=off
        '';

      stopScript =
        name:
        pkgs.writeShellScript "kvm-vm-${name}-stop" ''
          echo system_powerdown | socat - UNIX-CONNECT:${runDir}/${name}/monitor.sock || true
          tail --pid="$MAINPID" -f /dev/null
        '';

      diskSizeCase = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: vm: "${name}) size=${toString vm.diskSize}G ;;") cfg.vms
      );
    in
    {
      options.kvmHost.vms = lib.mkOption {
        default = { };
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              memory = lib.mkOption { type = lib.types.ints.positive; };
              cores = lib.mkOption { type = lib.types.ints.positive; };
              diskSize = lib.mkOption { type = lib.types.ints.positive; };
              mac = lib.mkOption { type = lib.types.str; };
            };
          }
        );
      };

      config = {
        boot.kernelModules = [ "kvm-amd" ];

        networking = {
          useNetworkd = true;
          useDHCP = false;
          networkmanager.unmanaged = [
            "interface-name:br0"
            "interface-name:vmtap*"
          ];
          firewall.interfaces.br0 = {
            allowedUDPPorts = [
              53
              67
            ];
            allowedTCPPorts = [ 53 ];
          };
        };

        boot.kernel.sysctl."net.ipv4.ip_forward" = 1;

        services.resolved.settings.Resolve.DNSStubListenerExtra = "10.0.100.1";

        systemd.network = {
          wait-online.enable = false;
          netdevs."10-br0".netdevConfig = {
            Name = "br0";
            Kind = "bridge";
          };
          networks = {
            "20-vmtap" = {
              matchConfig.Name = "vmtap*";
              networkConfig.Bridge = "br0";
            };
            "30-br0" = {
              matchConfig.Name = "br0";
              address = [ "10.0.100.1/24" ];
              networkConfig = {
                ConfigureWithoutCarrier = true;
                DHCPServer = true;
                IPMasquerade = "ipv4";
              };
              dhcpServerConfig = {
                PoolOffset = 100;
                PoolSize = 100;
                DNS = [ "10.0.100.1" ];
              };
            };
          };
        };

        services.avahi = {
          enable = true;
          nssmdns4 = true;
          settings.publish = {
            disable-publishing = false;
            publish-addresses = true;
          };
        };

        systemd.targets = {
          sleep.enable = false;
          suspend.enable = false;
          hibernate.enable = false;
          hybrid-sleep.enable = false;
        };

        systemd.services = lib.listToAttrs (
          lib.imap0 (
            index: name:
            lib.nameValuePair "kvm-vm-${name}" {
              description = "KVM virtual machine ${name}";
              after = [ "network.target" ];
              restartIfChanged = false;
              unitConfig.RequiresMountsFor = stateDir;
              path = [
                pkgs.qemu_kvm
                pkgs.socat
                pkgs.coreutils
              ];
              serviceConfig = {
                RuntimeDirectory = "kvm-vms/${name}";
                ExecStart = startScript index name cfg.vms.${name};
                ExecStop = stopScript name;
                TimeoutStopSec = 180;
                CPUWeight = 50;
              };
            }
          ) names
        );

        environment.systemPackages = [
          (pkgs.writeShellApplication {
            name = "vm-up";
            text = ''
              ${checkName}
              sudo systemctl start "kvm-vm-$name"
            '';
          })
          (pkgs.writeShellApplication {
            name = "vm-down";
            text = ''
              ${checkName}
              sudo systemctl stop "kvm-vm-$name"
            '';
          })
          (pkgs.writeShellApplication {
            name = "vm-status";
            text = ''
              for name in ${lib.concatStringsSep " " names}; do
                printf '%s %s\n' "$name" "$(systemctl is-active "kvm-vm-$name" || true)"
              done
            '';
          })
          (pkgs.writeShellApplication {
            name = "vm-console";
            runtimeInputs = [ pkgs.socat ];
            text = ''
              ${checkName}
              echo "Press Ctrl+] to leave the console." >&2
              sudo socat -,rawer,escape=0x1d "UNIX-CONNECT:${runDir}/$name/serial.sock"
            '';
          })
          (pkgs.writeShellApplication {
            name = "vm-create";
            runtimeInputs = [
              pkgs.qemu_kvm
              pkgs.util-linux
            ];
            text = ''
              ${checkName}
              source=''${2:-.}
              case "$source" in
                *.drv) installable="$source^*" ;;
                *) installable="$source#nixosConfigurations.$name.config.system.build.kvmImage" ;;
              esac
              if ! mountpoint -q ${stateDir}; then
                echo "${stateDir} is not mounted. Set up the VM disk first." >&2
                exit 1
              fi
              dir=${stateDir}/$name
              case "$name" in
                ${diskSizeCase}
              esac
              if sudo test -e "$dir/disk.raw"; then
                echo "$dir/disk.raw exists. Delete it first to make a new disk." >&2
                exit 1
              fi
              image=$(nix build --no-link --print-out-paths "$installable")
              sudo install -d -m 700 "$dir"
              sudo cp --sparse=always "$image/nixos.img" "$dir/disk.raw"
              sudo chmod 600 "$dir/disk.raw"
              sudo "$(command -v qemu-img)" resize -f raw "$dir/disk.raw" "$size"
              echo "Created $dir/disk.raw. Start the VM with: vm-up $name"
            '';
          })
        ];
      };
    };
}
