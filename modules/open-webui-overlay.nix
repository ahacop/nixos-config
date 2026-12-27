{
  flake.modules.nixos.open-webui.nixpkgs.overlays = [
    (
      _final: prev:
      let
        nixpkgs = builtins.fetchTarball {
          url = "https://github.com/NixOS/nixpkgs/archive/d190e00c08822fd3beb92b6ea728e3f1b6dc16ba.tar.gz";
          sha256 = "0br1ppi4fdkylz5q00303pmlmh4dhnba2gqf1qq8h2pch9vdhf6w";
        };
        pythonModules = "${nixpkgs}/pkgs/development/python-modules";
      in
      {
        pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
          (pyFinal: _pyPrev: {
            chromadb = pyFinal.callPackage "${pythonModules}/chromadb" { zstd-c = prev.zstd; };
            opentelemetry-instrumentation-fastapi =
              pyFinal.callPackage "${pythonModules}/opentelemetry-instrumentation-fastapi"
                { };
            opentelemetry-instrumentation-sqlalchemy =
              pyFinal.callPackage "${pythonModules}/opentelemetry-instrumentation-sqlalchemy"
                { };
          })
        ];
      }
    )
  ];
}
