{ inputs, config, ... }:
let
  inherit (config) user;

  deployLib =
    system:
    let
      pkgs = import inputs.nixpkgs { inherit system; };
    in
    (import inputs.nixpkgs {
      inherit system;
      overlays = [
        inputs.deploy-rs.overlays.default
        (_: prev: {
          deploy-rs = {
            inherit (pkgs) deploy-rs;
            inherit (prev.deploy-rs) lib;
          };
        })
      ];
    }).deploy-rs.lib;

  node = system: name: hostname: {
    inherit hostname;
    profiles.system = {
      user = "root";
      path = (deployLib system).activate.nixos config.flake.nixosConfigurations.${name};
    };
  };
in
{
  flake.deploy = {
    sshUser = user;
    remoteBuild = true;
    nodes = {
      living-room = node "x86_64-linux" "living-room" "living-room";
      living-room-ahacop = node "x86_64-linux" "living-room-ahacop" "living-room-ahacop";
      living-room-client = node "x86_64-linux" "living-room-client" "living-room-client";
      pihole = node "aarch64-linux" "pihole" "pihole.local";
      default = node "aarch64-linux" "default" "default.local";
      client-vm = node "aarch64-linux" "client-vm" "client-vm.local";
      ahacop-utm = node "aarch64-linux" "ahacop-utm" "ahacop-utm.local";
      client-utm = node "aarch64-linux" "client-utm" "client-utm.local";
    };
  };
}
