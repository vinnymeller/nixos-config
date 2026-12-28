# Glossa: vocabulary + pronunciation practice for any language, at https://glossa.<customDomain>.
# Built from a local checkout (no registry). First start builds the image; to deploy changes:
#   dc-glossa up -d --build
# Lost password: docker exec -it glossa bun src/server/users.ts reset-password <username>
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
        description = "Path to the Glossa checkout the image is built from.";
      };

      dataDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/glossa";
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
          Age-encrypted .env with OPENAI_API_KEY=... (optionally OPENAI_REASONING_EFFORT, where new people start).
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
      mine.services.dockerCompose.stacks.glossa = {
        # Locally built image: nothing to pull.
        autoUpdate.enable = false;
        agenix.envFile.file = cfg.secretFile;
        # Shared: people on the tailnet can reach this, via its own node. They still need a Glossa login.
        tailscale.services.glossa = {
          inherit (cfg) port;
          shared = true;
          nodePort = 41644;
        };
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
            ${pkgs.docker}/bin/docker exec glossa bun src/server/backup.ts
          '';
        };

        compose.services.glossa = {
          image = "localhost/glossa:local";
          build.context = cfg.source;
          container_name = "glossa";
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
      xdg.desktopEntries.glossa = {
        name = "Glossa";
        exec = "${pkgs.google-chrome}/bin/google-chrome-stable --app=https://glossa.vinnix.net";
        icon = "accessories-dictionary";
        type = "Application";
      };
    };
}
