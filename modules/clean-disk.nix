{
  flake.modules.nixos.clean-disk =
    { lib, pkgs, ... }:
    let
      scripts = lib.fileset.toSource {
        root = ../scripts;
        fileset = lib.fileset.unions [
          ../scripts/clean-disk.sh
          ../scripts/stale-dirs.sh
        ];
      };
    in
    {
      environment.systemPackages = [
        (pkgs.writeShellScriptBin "clean-disk" ''
          exec ${scripts}/clean-disk.sh "$@"
        '')
      ];
    };
}
