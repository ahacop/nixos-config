{ inputs, config, ... }:
let
  inherit (config) user;
  system = "x86_64-linux";
  pkgs = import inputs.nixpkgs { inherit system; };
  deployLib =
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

  node = name: sshOpts: {
    hostname = "${name}.local";
    inherit sshOpts;
    profiles.system = {
      user = "root";
      path = deployLib.activate.nixos config.flake.nixosConfigurations.${name};
    };
  };
in
{
  flake.deploy = {
    sshUser = user;
    remoteBuild = true;
    nodes = {
      living-room = node "living-room" [ ];
      living-room-ahacop = node "living-room-ahacop" jump;
      living-room-client = node "living-room-client" jump;
    };
  };
}
