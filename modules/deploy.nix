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

  jump = [
    "-J"
    "${user}@living-room.local"
  ];

  node = system: name: sshOpts: {
    hostname = "${name}.local";
    inherit sshOpts;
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
      living-room = node "x86_64-linux" "living-room" [ ];
      living-room-ahacop = node "x86_64-linux" "living-room-ahacop" jump;
      living-room-client = node "x86_64-linux" "living-room-client" jump;
      pihole = node "aarch64-linux" "pihole" [ ];
      default = node "aarch64-linux" "default" [ ];
      client-vm = node "aarch64-linux" "client-vm" [ ];
      ahacop-utm = node "aarch64-linux" "ahacop-utm" [ ];
      client-utm = node "aarch64-linux" "client-utm" [ ];
    };
  };
}
