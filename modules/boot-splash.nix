{
  flake.modules.nixos.boot-splash =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      theme = pkgs.runCommand "plymouth-theme-picture" { } ''
        dir=$out/share/plymouth/themes/picture
        mkdir -p $dir
        cp ${config.bootSplash.image} $dir/splash.png
        cat > $dir/picture.plymouth <<EOF
        [Plymouth Theme]
        Name=picture
        Description=One picture that fills the screen
        ModuleName=script

        [script]
        ImageDir=$dir
        ScriptFile=$dir/picture.script
        EOF
        cat > $dir/picture.script <<'EOF'
        picture = Image("splash.png");
        sprite = Sprite(picture.Scale(Window.GetWidth(), Window.GetHeight()));
        sprite.SetPosition(Window.GetX(), Window.GetY(), 0);
        EOF
      '';
    in
    {
      options.bootSplash.image = lib.mkOption {
        type = lib.types.path;
        description = "PNG that fills the screen while the system boots.";
      };

      config = {
        stylix.targets.plymouth.enable = false;

        system.extraDependencies = [ config.bootSplash.image ];

        boot = {
          plymouth = {
            enable = true;
            theme = "picture";
            themePackages = [ theme ];
          };
          kernelParams = [ "quiet" ];
          consoleLogLevel = 3;
        };

        systemd.services.plymouth-quit.serviceConfig.ExecStart = [
          ""
          "-${pkgs.plymouth}/bin/plymouth quit --retain-splash"
        ];
      };
    };
}
