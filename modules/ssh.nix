# SSH. ssh-server is the daemon and the key that may log in. ssh adds the
# agent and the client config, and the base imports it for every host with a
# login session.
{ config, ... }:
let
  inherit (config) user;
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.ssh-server = {
    services.openssh = {
      enable = true;
      settings.PasswordAuthentication = true;
      settings.PermitRootLogin = "no";
    };

    users.users.${user}.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBV/HHQ0w3gMEOnwVvGUCnFJa8qlUCCAuLn26sNzRzk8 ahacop"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAJqmmcR+7zmoxchBvOrM+YBMG6nus5rX5ZFDHW09gIt ahacop-mac"
    ];
  };

  flake.modules.nixos.ssh =
    { lib, ... }:
    {
      imports = [ nixos.ssh-server ];

      home-manager.sharedModules = [ homeManager.ssh ];

      programs.ssh.startAgent = true;

      # Disable GNOME's SSH agent to avoid conflict
      services.gnome.gnome-keyring.enable = lib.mkForce false;
    };

  flake.modules.homeManager.ssh = {
    home.file.".ssh/config".source = ../config/sshconfig;
  };
}
