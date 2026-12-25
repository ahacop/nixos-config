{
  flake.modules.nixos.audiobookshelf.nixpkgs.overlays = [
    (
      _final: prev:
      let
        nixpkgs = builtins.fetchTarball {
          url = "https://github.com/NixOS/nixpkgs/archive/6303457f2fb12eb269851596f8f82b0a5997de1d.tar.gz";
          sha256 = "17acv7xy256j00vpdarvc7f483lmp0bmkiwrp8vmq2970hs81kii";
        };
      in
      {
        inherit (import nixpkgs { inherit (prev.stdenv.hostPlatform) system; }) audiobookshelf;
      }
    )
  ];
}
