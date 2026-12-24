let
  repo = "ahacop/nixos-config";
in
{
  flake.modules.nixos.auto-upgrade =
    { pkgs, ... }:
    {
      system.autoUpgrade = {
        enable = true;
        flake = "github:${repo}/main";
        upgrade = false;
        dates = "hourly";
        randomizedDelaySec = "5min";
      };

      systemd.services.nixos-upgrade.serviceConfig = {
        StateDirectory = "nixos-upgrade";
        ExecCondition = pkgs.writeShellScript "nixos-upgrade-has-new-commit" ''
          set -o pipefail
          rev=$(git ls-remote --exit-code https://github.com/${repo}.git refs/heads/main | cut -f1) || exit 255
          [ "$rev" != "$(cat "$STATE_DIRECTORY/applied" 2>/dev/null)" ] || exit 1
          echo "$rev" > "$STATE_DIRECTORY/pending"
        '';
        ExecStartPost = pkgs.writeShellScript "nixos-upgrade-record-commit" ''
          mv "$STATE_DIRECTORY/pending" "$STATE_DIRECTORY/applied"
        '';
      };
    };
}
