# AGENTS.md

This repo is a flake-based NixOS config for VMs on an Apple Silicon Mac (`aarch64-linux`), run under VMware Fusion or UTM, and for the `living-room` desktop (`x86_64-linux`) with its two work VMs, and for the `pihole` Raspberry Pi 4 (`aarch64-linux`). Each machine is a host with one system named after its hostname.

## Checking a change

The user builds and switches the system. Check a change by evaluating it, which builds nothing:

```
GC_INITIAL_HEAP_SIZE=4G nix eval .#nixosConfigurations.default.config.system.build.toplevel.drvPath
```

Evaluate every host the change can reach. The `x86_64-linux` hosts evaluate on a VM on the Mac, but they do not build there.

Evaluation does not run `noctalia config validate` or `niri validate`. Only the build (`make test`) runs them, so tell the user when a change touches the Noctalia or niri config. Format Nix with `nix fmt`.

Commit a change before the user switches to try it, even an experiment. The user does not switch from a dirty tree. If the change does not work, drop or revert the commit.

## Where things are

- `flake.nix` holds only the inputs. import-tree loads every `.nix` file under `modules/` as a flake-parts module, except paths that contain `/_`.
- A feature file in `modules/` puts its NixOS part in `flake.modules.nixos.<name>` and its home-manager part in `flake.modules.homeManager.<name>`. A feature with both parts adds its home-manager part to `home-manager.sharedModules` from its NixOS part.
- Configuration is layered: common, then profile, then host. A host that is a VM on the Mac also imports mac-vm.
  - `modules/profiles/common.nix` defines `flake.modules.nixos.common` and `flake.modules.homeManager.common`: the base, the home-manager wiring, and the features every machine gets, which need no desktop session and no Mac.
  - A profile, `modules/profiles/<profile>.nix` (`ahacop` or `client`), imports common and adds what the work on that machine needs: its extra features and its git signing key. A profile does not depend on a VM, a desktop session or the CPU architecture.
  - `modules/profiles/mac-vm.nix` defines `flake.modules.nixos.mac-vm` and `flake.modules.homeManager.mac-vm`: what every VM on the Mac gets on top of a profile. It holds the guest feature, the niri desktop, the features that reach the Mac or its network, and `rex` and `tailscale`, so that the Rex app reaches the VM by its tailnet name. Its NixOS part adds its home-manager part to `home-manager.sharedModules`.
  - A host, `modules/hosts/<host>/default.nix`, imports one profile, mac-vm and one guest feature (`vmware-guest` or `utm-guest`). It sets its hostName and its two stateVersions, and builds `nixosConfigurations.<host>` from `nixos.<host>` alone. `default` (ahacop) and `client-vm` (client) run under VMware; `ahacop-utm` and `client-utm` run under UTM.
  - Anything that depends on the emulator, such as the network interface name, goes in its guest feature.
  - `living-room` imports common, `gaming`, `boot-splash`, `kvm-host`, `tailscale` and `torrents`, and no profile. It holds its own hardware settings and sets the size of each work VM in `kvmHost.vms`. `living-room-ahacop` and `living-room-client` import a profile, `kvm-guest`, `rex` and `tailscale`.
  - `pihole` is a Raspberry Pi 4 (`aarch64-linux`) that runs Pi-hole. It imports `core`, `ssh-server`, `raspberry-pi`, `pihole` and `tailscale`. It imports no profile, no common and no home-manager, and the login shell is bash. Its NixOS module is `nixos.pihole-host`, because `nixos.pihole` is the feature.
  - Each feature is imported once along the way: the NixOS part if there is one, or else the home-manager part. The hostName must equal `<host>`, because the Makefile builds the system named after the hostname.
- A setting every host gets goes in the base. A capability only some hosts want goes in its own feature, which only those hosts import. A setting for one host only goes in that host's module. Hosts only add: to keep something off one host, move it out of the base into a feature or a host module, and do not use `mkForce` or disable options.
- A local evaluation reads only the files that git tracks. `make vm/install` and `make vm/copy` copy the tree without `.git`, so the VM build reads every file under `modules/`. Do not leave an untracked `.nix` file in `modules/`.
- Each feature has one file or directory in `modules/` with its name: audio, boot-splash, cli-tools, containers, dictation, dictionary, ebook-collecting, ebook-production, ebook-reading, firefox, gaming, ghostty, git, guest, kvm-guest, kvm-host, llm-agents, mac-host, networking, niri, nix-ld, nixvim, noctalia, notes, pihole, printing, raspberry-pi, rex, ssh, tailscale, theme, tmux, torrents, usb-drives, utm-guest, vm-disk, vmware-guest, writing and zsh. A feature holds one concern: everything for a purpose, such as `cli-tools` for the everyday admin tools, not one file per app and not a grab-bag.
- `modules/base/core.nix` is `flake.modules.nixos.core`: the user, nix, time, sudo and logging. Every host gets it, the headless `pihole` included. It sets no boot loader, no kernel and no login shell.
- `modules/base/configuration.nix` and `modules/base/home.nix` are the base: `flake.modules.nixos.configuration` and `flake.modules.homeManager.home`, the system and user settings that every machine with a login session gets and that belong to no feature. Nothing in the base depends on the CPU architecture or on a VM. `configuration.nix` imports core and adds the boot loader, the kernel, zsh as the login shell, and the features audio, cli-tools, containers and ssh. `home.nix` has small shell tools such as starship and direnv, and the session variables.
- `ssh.nix` defines two NixOS parts. `ssh-server` is the daemon and the two keys that may log in: `ahacop`, which the machines of this repo use, and `ahacop-mac`, which the Mac and its Rex app use. `ssh` imports `ssh-server` and adds the agent and the client config, which need home-manager.
- `raspberry-pi` imports the SD card image module of nixpkgs, which sets the boot loader, the filesystems and `system.build.sdImage`. `make pi/image` builds that image, and only an `aarch64-linux` machine can build it. `pihole` declares Pi-hole with `services.pihole-ftl`. Pi-hole forwards to unbound on port 5335 of the Pi, and unbound forwards to Cloudflare and Quad9 over TLS. The Pi resolves its own names with fixed public servers, so a deploy still downloads when Pi-hole is broken. The settings are read-only on the Pi, so a change in the web interface does not persist: edit `modules/pihole.nix`. The web password is in `/etc/pihole-web.env` on the Pi, outside this repo.
- `modules/guest/_hardware-configuration.nix` is the file that `nixos-generate-config` wrote, without its `fileSystems`. It fits any of these VMs, and the guest feature imports it. `nix fmt` does not format it.
- `vm-disk` is the disko layout of a VM with one disk: boot, swap and root. `vmware-guest` imports it and names the disk in `guest.diskDevice`. Disko mounts by partition name, such as `disk-main-root`. `utm-guest` still mounts by the filesystem labels `nixos` and `boot`.
- `make vm/install` runs `scripts/install-disks.sh` on the installer. For a host with a disko layout, the script erases and formats the disks that the layout names. For any other host, it partitions `HDDEV` with `parted`. The install also copies the Wi-Fi connections that NetworkManager saved on the installer to the new system.
- `living-room` has its disko layout in its host module: the system on the 240 GB SSD, and `/home` on the first 1000 GB of the 2 TB NVMe disk. The 1 TB NVMe disk holds the disk images of the work VMs at `/var/lib/kvm-vms`, mounted with `nofail`. An install of `living-room` erases all three disks, the VM disk images included.
- `boot-splash` shows one picture while the system boots. `living-room` names its picture with `requireFile`, by hash, so the picture is not in this repo. Add it to the store of the machine that builds: `nix-store --add-fixed sha256 living-room-splash.png`. A copy is in `~/Pictures` on the desktop.
- No module gets `specialArgs`. A flake-parts module reads the flake inputs as `inputs` and the user name as `config.user`, from `modules/user.nix`. A NixOS or home-manager part uses them from the enclosing flake-parts module.
- To add or remove an LLM CLI, edit `llmAgentNames` in `modules/llm-agents.nix`. The home-manager part in that file and `make check-versions` both read that list.
- The global gitignore ignores `.envrc`. An `.envrc` in a `devflakes/` template needs `git add -f`.

## Desktop

Niri is the compositor. Noctalia is the whole shell: bar, launcher, notifications, clipboard history, OSDs and lock screen. Niri starts Noctalia with `spawn-at-startup`, not systemd. Ghostty is the terminal.

The Mac home directory is mounted at `/host` over HGFS. Never run a search or glob that starts at `/`, because it walks into the Mac files. Name paths explicitly.

## History rewrites

`make upgrade-all` replaces the `Update flake` and `Update agents` commits at the tip of the branch. A branch that is already pushed then needs `git push --force-with-lease`.

## The living-room desktop

`gaming` boots the desktop into Steam's gamescope session through greetd. It installs ES-DE and RetroArch with the cores in `retroarchFor`. ES-DE looks for the cores in `~/.config/retroarch/cores`, so the home-manager part links that directory to the cores in the store. Before Steam starts, the session runs `modules/gaming/add-steam-shortcut.py`, which adds ES-DE to the `shortcuts.vdf` of each Steam user when it is not there yet. `kvm-host` makes the private network `10.0.100.0/24` on the bridge `br0`, with DHCP and NAT from systemd-networkd. The work VMs get the bridge address `10.0.100.1` as their DNS server, where systemd-resolved of the desktop answers, so they use the same DNS servers as the desktop. The network is private because the desktop uses Wi-Fi and a Wi-Fi interface cannot join a bridge. NetworkManager runs the Wi-Fi. Other machines reach the desktop and the VMs over Tailscale. `kvm-host` defines one `kvm-vm-<name>` systemd service for each entry in `kvmHost.vms`, and installs `vm-create`, `vm-up`, `vm-down`, `vm-status` and `vm-console`. A switch on the desktop does not restart a running VM.

`torrents` runs Transmission in the network namespace `torrents`, which has two interfaces: `lo` and the WireGuard interface `pia`. Transmission has no network when `pia` is missing, so no firewall rule keeps its traffic off the home line. `torrents-netns.service` makes the namespace and turns IPv6 off in it. `torrents-vpn.service` runs `modules/torrents/pia-vpn.sh`, which follows the scripts in `pia-foss/manual-connections`: it logs in to Private Internet Access, registers a new WireGuard key with a server of the region in `PIA_REGION`, and moves `pia` into the namespace. Then it asks for a forwarded port, renews the port every 15 minutes and sets it as the peer port of Transmission. The script exits when a renewal fails or the last handshake is older than 180 seconds, and systemd starts it again after 30 seconds. The PIA user name and password are in `/etc/pia.env` on the desktop, outside this repo, as `PIA_USER` and `PIA_PASS`. The tunnel stays off until that file exists. Transmission reads its DNS server from `/etc/netns/torrents/resolv.conf`, which the script writes, and cannot reach nscd. Transmission answers RPC only inside the namespace. `torrents-rpc.socket` listens on port 9091 of the desktop and passes connections into the namespace, and the firewall opens that port on `tailscale0` only. `rustmission` is the TUI. `torrents-status` prints the public address of the desktop and of the namespace and fails when they are equal. Downloads are in `~/Torrents`.

`kvm-guest` defines `system.build.kvmImage`, the disk image that `vm-create` builds. `make vm/create` sends the derivation of that image to the desktop, so the desktop needs no clone of this repo. After that, `make deploy HOST=<host>` updates the desktop or a running work VM with deploy-rs, which builds on the target. The same target updates `pihole` and a running VM on the Mac, which deploy-rs reaches as `<host>.local`. In the VM where the clone is, `make switch` does the same without SSH. `make deploy-all` deploys to every host in `DEPLOY_HOSTS` except the one it runs on, with `pihole` last, and then runs `make pihole/check`. A work VM is reached through the desktop as an SSH jump host. `rex` runs the Rex server as a user service and turns on lingering for the user.
