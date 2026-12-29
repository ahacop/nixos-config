{ config, ... }:
let
  inherit (config) user;
in
{
  flake.modules.nixos.core =
    { lib, pkgs, ... }:
    {
      environment.localBinInPath = true;

      users.users.${user} = {
        isNormalUser = true;
        home = "/home/${user}";
        extraGroups = [ "wheel" ];
        initialPassword = "password";
      };

      boot.tmp.cleanOnBoot = true;

      systemd.tmpfiles.rules = [ "q /tmp 1777 root root 10d" ];

      nix = {
        package = pkgs.nixVersions.latest;

        gc = {
          automatic = true;
          dates = "weekly";
          options = lib.mkDefault "--delete-older-than 14d";
        };
        optimise.automatic = true;

        settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          # Do not keep the build-time inputs of live outputs. That would hold
          # rustc, clang and rust-docs for every program built from source, and
          # nothing here runs them. nix-direnv roots each dev shell on its own,
          # with the shell's toolchain in that root, so shells still survive
          # `just clean`.
          keep-outputs = false;
          keep-derivations = true;
          substituters = [
            "https://nix-community.cachix.org"
            "https://cache.numtide.com"
            "https://ahacop.cachix.org"
          ];
          trusted-public-keys = [
            "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
            "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
            "ahacop.cachix.org-1:DNW02GubEpEM6HsOgAwIPDj81nPOuGxmCp4dvKzJOq0="
          ];
        };
      };

      time.timeZone = "Europe/Berlin";

      security.sudo.wheelNeedsPassword = false;

      nixpkgs.config.allowUnfree = true;

      # Keep about three days of system logs. Journald writes roughly 13M a day
      # here and rotates in files of one eighth of SystemMaxUse, so 100M leaves
      # room for the retention window to be the limit that actually applies.
      services.journald.settings.Journal = {
        SystemMaxUse = "100M";
        MaxRetentionSec = "3day";
      };
    };
}
