# User settings that every host gets and that no feature file in modules/
# holds. Settings for one host only go in that host's module in modules/hosts/.
{ inputs, ... }:
{
  flake.modules.homeManager.home =
    { pkgs, ... }:
    {
      programs = {
        yazi = {
          enable = true;
          enableZshIntegration = true;
          shellWrapperName = "y";
        };

        zoxide = {
          enable = true;
          enableZshIntegration = true;
        };

        eza = {
          enable = true;
          enableZshIntegration = true;
          icons = "auto";
          git = true;
        };

        skim = {
          enable = true;
          enableZshIntegration = true;
        };

        starship = {
          enable = true;
          enableZshIntegration = true;

          settings = {
            command_timeout = 500;
            add_newline = false;
            # Only the modules named here run, in this order. Every language,
            # cloud and status module starship ships is left out.
            format = "$username$hostname$directory$git_branch$git_commit$git_state$git_status$package$cmd_duration$character";
          };
        };

        gpg.enable = true;
        direnv = {
          enable = true;
          enableZshIntegration = true;
          nix-direnv.enable = true;
        };
      };

      systemd.user = {
        services.cargo-clean-all = {
          Unit.Description = "Remove Rust target directories unused for 14 days under ~/code";
          Service = {
            Type = "oneshot";
            ExecStart = "${pkgs.cargo-clean-all}/bin/cargo-clean-all --yes --keep-days 14 %h/code";
          };
        };
        timers.cargo-clean-all = {
          Unit.Description = "Weekly cargo-clean-all of ~/code";
          Timer = {
            OnCalendar = "weekly";
            Persistent = true;
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };

      xdg.enable = true;

      xdg.mimeApps.enable = true;

      home = {
        packages = with pkgs; [
          inputs.erwindb.packages.${pkgs.stdenv.hostPlatform.system}.default
          cargo-clean-all
        ];
        sessionVariables = {
          PAGER = "less";
          # Read by every less invocation, not only the ones started through
          # PAGER. -X keeps the output on screen after less exits.
          LESS = "-FirSwX";
        };
      };
    };
}
