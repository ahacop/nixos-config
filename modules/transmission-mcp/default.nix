{
  flake.modules.homeManager.transmission-mcp =
    { lib, pkgs, ... }:
    {
      home.packages = [
        (pkgs.buildGoModule {
          pname = "transmission-mcp";
          version = "1.0.0";
          src = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./go.mod
              ./main.go
              ./transmission.go
            ];
          };
          vendorHash = null;
          env.CGO_ENABLED = 0;
          meta.mainProgram = "transmission-mcp";
        })
      ];
    };
}
