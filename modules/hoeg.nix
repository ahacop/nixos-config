{ config, ... }:
let
  inherit (config) user;
in
{
  flake.modules.nixos.hoeg =
    { lib, pkgs, ... }:
    let
      drives = [
        "hoeg-1"
        "hoeg-2"
      ];
      pool = "/mnt/hoeg";
      backup = "/mnt/hoeg-backup";

      cryptsetup = lib.getExe pkgs.cryptsetup;
      smartctl = lib.getExe' pkgs.smartmontools "smartctl";
      btrfs = lib.getExe' pkgs.btrfs-progs "btrfs";

      mountOf = device: {
        device = "/dev/mapper/${device}";
        fsType = "btrfs";
        options = [
          "noauto"
          "nofail"
          "noatime"
          "x-systemd.device-timeout=30"
        ];
      };

      snapshots = {
        timestamp_format = "long";
        snapshot_dir = "snapshots";
        snapshot_preserve_min = "latest";
        snapshot_preserve = "14d 6m";
      };

      unlockDrives = names: ''
        names=(${lib.concatStringsSep " " names})
        for name in "''${names[@]}"; do
          if [ ! -e "/dev/disk/by-label/$name" ] && [ ! -e "/dev/mapper/$name" ]; then
            echo "The drive $name is not connected." >&2
            exit 1
          fi
        done
        read -rsp "Passphrase: " passphrase
        echo
        for name in "''${names[@]}"; do
          if [ ! -e "/dev/mapper/$name" ]; then
            printf '%s' "$passphrase" | sudo ${cryptsetup} open --key-file - "/dev/disk/by-label/$name" "$name"
          fi
        done
        unset passphrase
        sudo udevadm settle
      '';

      closeBackup = pkgs.writeShellScript "hoeg-backup-close" ''
        ${pkgs.util-linux}/bin/umount ${backup} && ${cryptsetup} close hoeg-backup
      '';
    in
    {
      fileSystems = {
        ${pool} = mountOf (lib.head drives);
        ${backup} = mountOf "hoeg-backup";
      };

      services = {
        btrfs.autoScrub = {
          enable = true;
          fileSystems = [ pool ];
        };

        btrbk.instances = {
          hoeg.settings = snapshots // {
            volume.${pool}.subvolume.files = { };
          };
          hoeg-backup = {
            onCalendar = null;
            settings = snapshots // {
              target_preserve_min = "latest";
              target_preserve = "14d 12m";
              volume.${pool} = {
                target = backup;
                subvolume.files = { };
              };
            };
          };
        };

        smartd = {
          enable = true;
          defaults.monitored = "-a -s (S/../../7/02|L/../01/./03)";
        };

        samba = {
          enable = true;
          nmbd.enable = false;
          winbindd.enable = false;
          settings = {
            global = {
              "server min protocol" = "SMB3";
              "smb ports" = "445";
              "map to guest" = "never";
              "load printers" = "no";
              "vfs objects" = "catia fruit streams_xattr";
              "fruit:metadata" = "stream";
              "fruit:posix_rename" = "yes";
              "fruit:wipe_intentionally_left_blank_rfork" = "yes";
              "fruit:delete_empty_adfiles" = "yes";
            };
            hoeg = {
              path = "${pool}/files";
              "valid users" = user;
              "read only" = "no";
              "create mask" = "0644";
              "directory mask" = "0755";
            };
          };
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 445 ];

      systemd.services = {
        btrbk-hoeg.unitConfig.ConditionPathIsMountPoint = pool;
        btrbk-hoeg-backup = {
          restartIfChanged = false;
          unitConfig.ConditionPathIsMountPoint = [
            pool
            backup
          ];
          serviceConfig.ExecStopPost = "+${closeBackup}";
        };
      };

      environment.systemPackages = [
        pkgs.cryptsetup
        pkgs.smartmontools
        (pkgs.writeShellApplication {
          name = "hoeg-unlock";
          text = ''
            if ! mountpoint -q ${pool}; then
              ${unlockDrives drives}
              sudo systemctl start "$(systemd-escape --path --suffix=mount ${pool})"
            fi
            sudo chown ${user}:users ${pool}/files
            sudo systemctl restart smartd
            df -h ${pool}
          '';
        })
        (pkgs.writeShellApplication {
          name = "hoeg-lock";
          text = ''
            sudo systemctl stop samba-smbd
            trap 'sudo systemctl start samba-smbd' EXIT
            if mountpoint -q ${pool}; then
              sudo systemctl stop "$(systemd-escape --path --suffix=mount ${pool})"
            fi
            for name in ${lib.concatStringsSep " " drives}; do
              if [ -e "/dev/mapper/$name" ]; then
                sudo ${cryptsetup} close "$name"
              fi
            done
            echo "The pool is locked."
          '';
        })
        (pkgs.writeShellApplication {
          name = "hoeg-status";
          text = ''
            if mountpoint -q ${pool}; then
              df -h ${pool}
              sudo ${btrfs} device stats ${pool}
              sudo ${btrfs} scrub status ${pool}
            else
              echo "${pool} is locked. Run: hoeg-unlock"
            fi
            for name in ${lib.concatStringsSep " " drives}; do
              echo
              echo "$name"
              if [ -e "/dev/disk/by-label/$name" ]; then
                sudo ${smartctl} -d sat -H -A -l selftest "/dev/disk/by-label/$name" |
                  grep -E "overall-health|Reallocated_Sector|Current_Pending|Offline_Uncorrectable|Temperature_Celsius|^# *[1-3] " || true
              else
                echo "not connected"
              fi
            done
          '';
        })
        (pkgs.writeShellApplication {
          name = "hoeg-backup";
          text = ''
            if ! mountpoint -q ${pool}; then
              echo "${pool} is locked. Run: hoeg-unlock" >&2
              exit 1
            fi
            if [ "$(systemctl is-active btrbk-hoeg-backup)" = activating ]; then
              echo "A backup is already running." >&2
              exit 1
            fi
            if ! mountpoint -q ${backup}; then
              ${unlockDrives [ "hoeg-backup" ]}
              sudo systemctl start "$(systemd-escape --path --suffix=mount ${backup})"
            fi
            sudo systemctl start --no-block btrbk-hoeg-backup
            echo "The backup runs in the background and locks the drive when it ends."
            echo "Follow it with: journalctl -fu btrbk-hoeg-backup"
          '';
        })
      ];
    };
}
