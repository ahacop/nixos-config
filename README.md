## Setup (VM)

This configuration targets VMware Fusion VMs on an Apple Silicon Mac
(`aarch64-linux`). Each VM is a host with its own system in the flake:

- `default` — the personal VM.
- `client-vm` — the VM for client work.

A host's system is named after its hostname. Inside a VM the Makefile builds
the system named after the VM's hostname; set `NIXNAME` to build another one.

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
`make test` and `make switch`.

## Setup (living-room desktop)

`living-room` is an AMD desktop (`x86_64-linux`). It boots into Steam and runs
two work VMs under QEMU/KVM:

- `living-room-ahacop` — the personal work VM.
- `living-room-client` — the VM for client work.

Each work VM is a headless NixOS system with a Rex server. It has its own
disk and Nix store. The desktop uses Wi-Fi, so the VMs sit on a private
network behind it, and other machines reach them over Tailscale.

### Install the desktop

The install erases all three disks. Turn off Secure Boot in the firmware.

Boot the `x86_64` NixOS ISO from a USB stick and set the root password to
"root", as for a VM. Connect the installer to Wi-Fi:

```
sudo systemctl start wpa_supplicant
wpa_cli
> add_network
> set_network 0 ssid "<network name>"
> set_network 0 psk "<password>"
> enable_network 0
> quit
```

For a network that accepts only WPA3, also enter `set_network 0 key_mgmt SAE`
and `set_network 0 ieee80211w 2` before `enable_network 0`.

Run `ip -4 addr`. The address for `NIXADDR` is the number after `inet` on the
Wi-Fi interface, whose name starts with `wl`, without the `/24`.

Run `lsblk -d -o NAME,SIZE,MODEL` to find the disks. The 240 GB disk shows
about `223.6G` and a 1 TB disk about `931.5G`. A disk value is `/dev/` and
the name, such as `/dev/sda` or `/dev/nvme0n1`. The USB stick is in the
list too. From a
clone of this repository on another machine:

```
make vm/install NIXNAME=living-room NIXADDR=<address> \
  HDDEV=<240 GB disk> HOMEDEV=<1 TB disk> VMSDEV=<other 1 TB disk> \
  WIFI_SSID="<network name>"
```

With `WIFI_SSID` set, the install asks for the password of that network and
writes it to the new system, outside this repository and the Nix store. The
desktop then joins the network on its first boot. It uses WPA3 when the
installer is connected with WPA3, and WPA2 otherwise.

`HDDEV` gets the system. All of `HOMEDEV` becomes `/home`, which holds the
Steam library. All of `VMSDEV` holds the VM disks, mounted at
`/var/lib/kvm-vms`.

To keep a disk for now, leave `VMSDEV` out. The desktop boots without the VM
disk, and `vm-create` and `vm-up` refuse to run. To add the disk later, run
this on the desktop:

```
sudo parted <disk> -- mklabel gpt
sudo parted <disk> -- mkpart primary 1MB 100%
sudo mkfs.ext4 -L vms <first partition of the disk>
sudo mount /var/lib/kvm-vms
```

After the reboot, log in from the other machine with
`ssh ahacop@living-room.local` and the password `password`, and run:

```
passwd
sudo tailscale up
```

If the desktop does not join the network, press Ctrl+Alt+F2 at the desktop,
log in, and run `nmcli --ask device wifi connect "<network name>"`.

Clone this repository on the desktop, and use `make switch` there.

### Create and run the work VMs

On the desktop, in the clone of this repository:

```
vm-create living-room-ahacop
vm-up living-room-ahacop
```

`vm-create` builds a disk image from the VM's configuration and grows it to
the size set in `kvmHost.vms`. `vm-up` and `vm-down` start and stop a VM,
`vm-status` lists them, and `vm-console` opens the serial console. No VM
starts at boot. `vm-down` shuts the VM down, which ends its Rex sessions.

From the desktop, a new VM is reachable as `<name>.local`. Log in over SSH,
change the password, and run `sudo tailscale up` to add the VM to the
tailnet. Clone this repository in the VM. From then on, `make switch` inside
the VM updates it, as in a VM on the Mac.

Other machines on the tailnet reach the VM by its name. In the Rex app on
the Mac, add the host `ssh://ahacop@living-room-ahacop`.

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
and pulled back down with two Make targets:

```
make secrets/backup    # secrets.env  -> 1Password document
make secrets/restore   # 1Password document -> secrets.env (chmod 600)
```

Both require the [1Password CLI](https://developer.1password.com/docs/cli/)
(`op`), which ships in this configuration. They target a `op` account by its
local shorthand (`OP_ACCOUNT`, default `personal`). One-time setup, per
machine, before the first backup:

```
op account add --address my.1password.com --email you@example.com --shorthand personal
eval $(op signin --account personal)
```

Sign-in stores a session token in your shell environment, so run `op signin`
and the `make` target in the same shell.

The targets accept these overrides on the command line:

- `OP_ACCOUNT` — which signed-in `op` account to use (default `personal`).
- `SECRETS_FILE` — path to the local file (default `~/.config/secrets.env`).
- `OP_SECRETS_ITEM` — 1Password document title (default `vm-secrets.env`).
- `OP_VAULT` — restrict to a specific vault (default: account's default vault).

For example, to back up to the work account instead:

```
make secrets/backup OP_ACCOUNT=work
```
