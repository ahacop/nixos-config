{
  flake.modules.nixos.gaming.nixpkgs.overlays = [
    (_final: prev: {
      pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
        (_pyFinal: pyPrev: {
          hid-parser = pyPrev.hid-parser.overridePythonAttrs {
            postPatch = ''
              substituteInPlace pyproject.toml \
                --replace-fail "'flit_core >=3.2,<4'" "'flit_core'"
            '';
          };
        })
      ];
    })
  ];
}
