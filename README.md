## Setup (VM)

This configuration targets VMware Fusion VMs on an Apple Silicon Mac
(`aarch64-linux`). Each VM is a host with its own system in the flake:

- `default` — the personal VM.
- `client-vm` — the VM for client work.

A host's system is named after its hostname. Inside a VM `just switch`
builds the system named after the VM's hostname.

Download the `aarch64` NixOS ISO from the
[official NixOS download page](https://nixos.org/download.html#nixos-iso).

Create a VMware Fusion VM with these settings:

- ISO: NixOS 24.05 or later.
- Disk: NVMe, 150 GB+. For a VMware host, `make vm/install` erases the disk
  that the disko layout in `modules/vm-disk.nix` names. For a UTM host it
  partitions `/dev/nvme0n1`; set `HDDEV` if the disk shows up under another
  name.
- CPU/Memory: at least half the cores and half the RAM.
- Graphics: Full acceleration, full resolution, maximum graphics RAM.
- Network: Bridged, so the VM gets its own address on the local network.
- Remove the sound card, video camera and printer.
- Profile: Disable almost all keybindings.
- Boot Mode: UEFI.

Boot the VM. In the graphical console, set the root password to "root":

```
$ sudo su
$ passwd
```

Take a snapshot here if you want an easy retry.

Run `ip addr` and note the VM's address. In a terminal on the Mac, inside a
clone of this repository:

```
export NIXADDR=<VM ip address>
make vm/install NIXNAME=<host>
```

`NIXNAME` is required here and names the host to install, for example
`default` or `client-vm`. That partitions the disk, copies the repository to
`/nix-config` in the VM, installs that host with `nixos-install`, and reboots.

After the reboot, run `ip addr` in the VM console again, since the address can
change. For the personal VM, copy the SSH and GPG keys over from the Mac. Skip
this for a client VM and make a new SSH key in the VM instead
(`ssh-keygen`, then `gh auth login`):

```
make vm/secrets NIXADDR=<VM ip address>
```

Do this on a network you trust. SSH shows the VM's host key fingerprint and
asks before it connects, once for each of the two copies. Compare the
fingerprint with the one the VM console prints:

```
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

The password for `ahacop` is `password` until you change it.

From here on, work inside the VM. Clone this repository there and use
`just test` and `just switch`. The Makefile holds only the install targets, which run on a
machine that may not have `just`. `just --list` shows the rest.

Each VM runs a Rex server and Tailscale. Run `sudo tailscale up` once in the
VM to add it to the tailnet. In the Rex app on the Mac, add the host
`ssh://ahacop@<hostname>`, for example `ssh://ahacop@client-vm`.

`just deploy client-vm` updates another running VM on the Mac from this
one. The VM that receives the deploy builds its own system. Both VMs must be on the same network,
because the deploy reaches the target as `<hostname>.local`. The deploy reaches
`living-room` and its work VMs by their tailnet names, so it works from any
network. SSH must know the host key of a target: log in to it once with `ssh`
before the first deploy.

To upgrade every machine, run these in one VM on the Mac:

```
just upgrade-all
just test
just switch
git push
just deploy-all
```

`just deploy-all` deploys to every host in `deploy_hosts` except the VM it
runs in. It skips a host that SSH cannot reach and lists the skipped hosts at
the end. It stops at the first deploy that fails. It deploys `pihole` last
and then checks that the Pi-hole answers DNS. To leave a host out, name the
rest: `just deploy-all living-room pihole`.

`living-room`, `living-room-ahacop`, `living-room-client` and `client-vm` also
update themselves. Each checks `main` on GitHub every hour, and soon after it
boots if it was off, and builds the newest commit when there is a new one. The
work VMs and `client-vm` switch to it at once. `living-room` starts it at the
next reboot. A push to `main` is therefore a deploy to these hosts. On one of
them, `journalctl -u nixos-upgrade` shows what happened, and
`sudo systemctl start nixos-upgrade` checks now.

## Setup (living-room desktop)

`living-room` is an AMD desktop (`x86_64-linux`). It boots into Steam and runs
two work VMs under QEMU/KVM:

- `living-room-ahacop` — the personal work VM.
- `living-room-client` — the VM for client work.

Each work VM is a headless NixOS system with a Rex server. It has its own
disk and Nix store. The VMs sit on a private network behind the desktop, and
other machines reach them over Tailscale.

### Install the desktop

The install erases the three disks that the disko layout in
`modules/hosts/living-room/default.nix` names: the 240 GB SSD for the system,
the 2 TB NVMe disk, where the first 1000 GB become `/home` and the
remaining space stays empty, and the 1 TB NVMe disk, which holds the disk
images of the work VMs at `/var/lib/kvm-vms`. Turn off Secure Boot in the firmware, and turn on SVM
for the work VMs.

Boot the `x86_64` NixOS ISO from a USB stick and set the root password to
"root", as for a VM. Connect the desktop to the router with an Ethernet cable.
The installed system does not use Wi-Fi.

Run `ip -4 addr`. The address for `NIXADDR` is the number after `inet` on the
Ethernet interface, whose name starts with `en`, without the `/24`. From a clone
of this repository on another machine:

```
make vm/install NIXNAME=living-room NIXADDR=<address>
```

After the reboot, log in from the other machine with
`ssh ahacop@living-room.local` and the password `password`, and run:

```
passwd
sudo tailscale up
```

If the desktop does not join the network, check the cable. Then press
Ctrl+Alt+F2 at the desktop, log in, and run `nmcli device`.

Clone this repository on the desktop, and use `just switch` there.

### Create and run the work VMs

From a clone of this repository on another machine:

```
just vm-create living-room-ahacop
just vm-up living-room-ahacop
```

`just vm-create` evaluates the VM here and sends the derivation of its disk
image to the desktop. `vm-create` builds the image there and grows it to the
size set in `kvmHost.vms`. `just vm-up`, `just vm-down` and `just vm-status`
run `vm-up`, `vm-down` and `vm-status` on the desktop over SSH: they start a
VM, shut it down, and list the VMs. `vm-console` opens the serial console on
the desktop. No VM starts at boot. `vm-down` shuts the VM down, which ends its Rex sessions.

From the desktop, a new VM is reachable as `<name>.local`. Log in over SSH,
change the password, and run `sudo tailscale up` to add the VM to the
tailnet. From then on, `just deploy living-room-ahacop` updates the
VM while it runs. `just deploy living-room` updates the desktop.

Other machines on the tailnet reach the VM by its name. In the Rex app on
the Mac, add the host `ssh://ahacop@living-room-ahacop`.

## Setup (Pi-hole)

`pihole` is a Raspberry Pi 4 (`aarch64-linux`) on Ethernet that runs Pi-hole.
`modules/pihole.nix` holds the blocklists and the upstream DNS servers.
Pi-hole sends its lookups through unbound on the Pi, which encrypts them with
TLS on the way to Cloudflare and Quad9. The
Pi-hole settings are read-only on the Pi, so change them in that file and
deploy.

### Write the SD card

The install erases the SD card. On a VM on the Mac, which is `aarch64-linux`:

```
make pi/image
cp result-pihole/sd-image/*.img.zst /host/ahacop/Downloads/
```

On the Mac, write the image to the card. Find the card with `diskutil list`,
and replace `diskN` with it:

```
diskutil unmountDisk /dev/diskN
zstd -dc ~/Downloads/nixos-image-sd-card-*.img.zst | sudo dd of=/dev/rdiskN bs=4m
```

### First boot

Put the card in the Pi and connect Ethernet and power. The first boot grows
the root partition to the size of the card. Log in with
`ssh ahacop@pihole.local` and the password `password`, and run:

```
passwd
sudo tailscale up --accept-dns=false
echo 'FTLCONF_webserver_api_password=<web password>' | sudo tee /etc/pihole-web.env
sudo chmod 600 /etc/pihole-web.env
sudo systemctl restart pihole-ftl
```

The web interface at `http://pihole.local/` has no password until that
file exists.

In the router, reserve the Pi's address for its MAC address, and set that
address as the DNS server that DHCP hands out. For ad blocking away from
home, open the DNS page of the Tailscale admin console, add the Pi's tailnet
address as a global nameserver, and turn on "Override DNS servers".

From then on, `just deploy pihole` updates the Pi while it runs.

### When the Pi is off

The FRITZ!Box hands out the Pi as the only DNS server, so name lookups stop
for the whole network when the Pi is off. First unplug the Pi's power and plug
it in again, and check that the lights on its Ethernet port are on. A Pi that
boots serves DNS again after about a minute.

To get one device online at once, set its DNS server by hand:

- Mac: `networksetup -setdnsservers Wi-Fi 1.1.1.1`. Undo it with
  `networksetup -setdnsservers Wi-Fi empty`.
- iPhone or iPad: Settings > Wi-Fi > the (i) next to the network > Configure
  DNS > Manual, and add `1.1.1.1`. Undo it with Automatic.

A VM from this repository needs nothing. It uses `1.1.1.1` when the servers
of the network do not answer.

To get the whole network online:

1. Open `http://192.168.178.1` and log in. The name `fritz.box` does not
   resolve while DNS is down.
2. Go to Home Network > Network > Network Settings > Change Advanced Network
   Settings > IPv4.
3. Set "Local DNS server" to `192.168.178.1` and click Apply.
4. Press a button on the FRITZ!Box when its LEDs flash.
5. Turn Wi-Fi off and on again on each device, so that it gets the new server.

Devices still try the Pi's IPv6 address first, which delays some lookups. To
stop that, click Reset next to "Local DNSv6 server" on the IPv6 tab.

When the Pi is back, enter its addresses in both fields again. The FRITZ!Box
lists them under Home Network > Network, in the details of `pihole`: the IPv4
address, and the IPv6 address that starts with `fd` and is not marked
temporary.

## Dev Shells (devflakes)

The `devflakes/` directory holds language-specific Nix dev shells that are also
exposed as flake `templates`. Use them to get a reproducible, project-local
toolchain without polluting your system configuration.

Available templates:

- `ruby` — pinned Ruby + bundler/gem build deps
- `rails` — Ruby + postgres, node, vips, flyctl, etc.
- `rust` — stable toolchain + clippy/rustfmt/rust-analyzer
- `prolog` — SWI-Prolog + GUI, `prolog_ls` (wired into Nixvim via the `swipl` on
  PATH), `just`
- `lean` — Lean 4 (`lean` + `lake`) at the version this flake pins, `just`;
  Nixvim's lean.nvim plugin runs `lake serve` from this shell and opens the
  goal-state infoview

For a Standard Ebooks book, run `se-new --author "…" --title "…"` instead. It
runs `se-ext new` from the
[standardebooks-nix](https://github.com/ahacop/standardebooks-nix) flake, which
creates the book and adds an `.envrc` for that flake. `se-init` adds the same
files to a book that already exists.

### Initialize a new project

In an empty (or existing) project directory, use the `mkdevenv` shell helper
(defined in `config/functions`):

```
mkdevenv ruby
```

This runs `nix flake init -t ~/nixos-config#ruby` to copy the template's
`flake.nix` into the current directory, and writes an `.envrc` containing
`use flake` if one doesn't already exist. Swap `ruby` for `rails`, `rust`,
`prolog`, or `lean`. Run `mkdevenv` with no arguments (or `-h`) to list
the available templates.

### Enter the shell

With [direnv](https://direnv.net/) + nix-direnv (both enabled in this config),
the environment activates automatically once you allow the `.envrc` `mkdevenv`
wrote:

```
direnv allow
```

Without direnv, drop into the shell manually:

```
nix develop
```

### Use without initializing (one-off shell)

You can enter any of these shells ad hoc, straight from this config, without
copying files into your project:

```
nix develop ~/nixos-config/devflakes/ruby
```

## Secrets

Machine-local secrets that shouldn't live in the Nix store or in git (a
`~/.config/secrets.env` file by default) are archived to a 1Password document
and pulled back down with two just recipes:

```
just secrets-backup    # secrets.env  -> 1Password document
just secrets-restore   # 1Password document -> secrets.env (chmod 600)
```

Both require the [1Password CLI](https://developer.1password.com/docs/cli/)
(`op`), which ships in this configuration. They target a `op` account by its
local shorthand (`op_account`, default `personal`). One-time setup, per
machine, before the first backup:

```
op account add --address my.1password.com --email you@example.com --shorthand personal
eval $(op signin --account personal)
```

Sign-in stores a session token in your shell environment, so run `op signin`
and the `just` recipe in the same shell.

The recipes read these variables, which you set before the recipe name:

- `op_account` — which signed-in `op` account to use (default `personal`).
- `secrets_file` — path to the local file (default `~/.config/secrets.env`).
- `op_secrets_item` — 1Password document title (default `vm-secrets.env`).
- `op_vault` — restrict to a specific vault (default: account's default vault).

For example, to back up to the work account instead:

```
just op_account=work secrets-backup
```
