# learn-korean: personal Korean vocabulary + pronunciation practice, at https://korean.<customDomain>.
# Built from a local checkout (no registry). First start builds the image; to deploy changes:
#   dc-korean up -d --build
{
  options =
    {
      cfg,
      lib,
      ...
    }:
    {
      serviceUser = lib.mkOption {
        type = lib.types.str;
        default = builtins.head cfg.users;
        description = "User the container runs as and who owns dataDir.";
      };

      source = lib.mkOption {
        type = lib.types.str;
        default = "/home/vinny/dev/vinnymeller/learn-korean";
        description = "Path to the learn-korean checkout the image is built from.";
      };

      dataDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/korean";
        description = "SQLite database, imported deck media, and recordings.";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = 7317;
      };

      secretFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = ''
          Age-encrypted .env with OPENAI_API_KEY=... (optionally OPENAI_MODEL, OPENAI_REASONING_EFFORT).
          null = AI pronunciation feedback is off; everything else works.
        '';
      };
    };

  nixos =
    {
      cfg,
      pkgs,
      resolveUser,
      ...
    }:
    let
      svc = resolveUser cfg.serviceUser;
    in
    {
      mine.services.dockerCompose.stacks.korean = {
        # Locally built image: nothing to pull.
        autoUpdate.enable = false;
        agenix.envFile.file = cfg.secretFile;
        tailscale.services.korean.port = cfg.port;
        # The first start builds the image from source.
        timeoutStartSec = "15min";

        storage.directories."${cfg.dataDir}" = {
          owner = svc.uid;
          group = svc.gid;
        };

        backup = {
          enable = true;
          # The live database is WAL-mode SQLite; back up a consistent snapshot instead of the raw file.
          paths = [
            "${cfg.dataDir}/backup"
            "${cfg.dataDir}/media"
          ];
          backupPrepareCommand = ''
            ${pkgs.docker}/bin/docker exec korean bun src/server/backup.ts
          '';
        };

        compose.services.korean = {
          image = "localhost/learn-korean:local";
          build.context = cfg.source;
          container_name = "korean";
          restart = "unless-stopped";
          user = "${svc.uid}:${svc.gid}";
          ports = [ "${toString cfg.port}:3000" ];
          environment = {
            DATA_DIR = "/data";
            PORT = "3000";
          };
          volumes = [ "${cfg.dataDir}:/data" ];
        };
      };
    };

  home =
    { pkgs, ... }:
    {
      xdg.desktopEntries.korean = {
        name = "한국어";
        exec = "${pkgs.google-chrome}/bin/google-chrome-stable --app=https://korean.vinnix.net";
        icon = "accessories-dictionary";
        type = "Application";
      };
    };
}
