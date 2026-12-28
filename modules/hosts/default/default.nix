# The personal VM under VMware Fusion: the ahacop profile and the Mac VM
# desktop on vmware-guest, plus the Kobo tools.
{ inputs, config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.default = {
    imports = [
      nixos.ahacop
      nixos.mac-vm
      nixos.home-sync
      nixos.vmware-guest
      nixos.usb-drives
    ];

    # `just switch` builds the configuration with this host's name, so the
    # hostname and the name of the nixosConfiguration must match.
    networking.hostName = "default";

    homeSync.partner = "living-room-ahacop";

    # The NixOS release this machine was first installed with. It sets the
    # defaults for stateful data such as database formats. Do not change it on
    # upgrades.
    system.stateVersion = "24.05";

    home-manager.users.${user} = {
      imports = [ homeManager.ebook-collecting ];

      # The release home-manager was first used with on this machine. Do not
      # change it on upgrades.
      home.stateVersion = "24.05";
    };
  };

  flake.nixosConfigurations.default = inputs.nixpkgs.lib.nixosSystem {
    modules = [ nixos.default ];
  };
}
