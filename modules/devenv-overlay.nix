{
  flake.modules.nixos.cli-tools.nixpkgs.overlays = [
    (_final: prev: {
      devenv = prev.devenv.override {
        nixVersions = prev.nixVersions // {
          nixComponents_git = prev.nixVersions.nixComponents_2_35;
        };
      };
    })
  ];
}
