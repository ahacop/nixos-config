{ config, ... }:
let
  inherit (config) user;
  home = "/home/${user}";

  deviceIds = {
    default = "4OXWI5W-NXYQ4LV-2EPBOVO-WDONPKF-CXQIC2R-FUZMYGT-BHU2NPJ-TN4VFAI";
    client-vm = "IADAFIK-TDJATW5-UD37BEZ-WHPAHBJ-B7SEZFI-WXDXZED-5WXRJTE-LK44JQR";
    living-room-client = "SCS5WN7-XE3YQCJ-KHO33KZ-EPB77DB-AUHP4XM-ALJJRX3-JVQFNGY-B6H7HAG";
  };

  folders = {
    claude-projects.path = "${home}/.claude/projects";
    claude-skills = {
      path = "${home}/.claude/skills";
      ignorePatterns = [
        "/synced"
        "/.trash"
      ];
    };
    claude-commands.path = "${home}/.claude/commands";
    claude-file-history.path = "${home}/.claude/file-history";
    agents-skills.path = "${home}/.agents/skills";
    documents.path = "${home}/Documents";
    pictures.path = "${home}/Pictures";
  };
in
{
  flake.modules.nixos.home-sync =
    { config, lib, ... }:
    let
      inherit (config.homeSync) partner;
    in
    {
      options.homeSync.partner = lib.mkOption {
        type = lib.types.nullOr (lib.types.enum (lib.attrNames deviceIds));
        default = null;
      };

      config.services.syncthing = {
        enable = true;
        inherit user;
        group = "users";
        dataDir = home;

        settings = {
          options = {
            globalAnnounceEnabled = false;
            localAnnounceEnabled = false;
            relaysEnabled = false;
            natEnabled = false;
            urAccepted = -1;
          };

          devices = lib.mkIf (partner != null) {
            ${partner} = {
              id = deviceIds.${partner};
              addresses = [ "tcp://${partner}:22000" ];
            };
          };

          folders = lib.mkIf (partner != null) (
            lib.mapAttrs (
              name: folder:
              folder
              // {
                devices = [ partner ];
                versioning = {
                  type = "trashcan";
                  fsPath = "${home}/.local/state/home-sync-versions/${name}";
                  params.cleanoutDays = "30";
                };
              }
            ) folders
          );
        };
      };
    };
}
