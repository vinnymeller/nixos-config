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
        description = "User the app container runs as and who owns dataDir.";
      };

      source = lib.mkOption {
        type = lib.types.str;
        default = "/home/vinny/dev/vinnymeller/bread";
        description = "Path to the checkout the image is built from.";
      };

      dataDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/bread";
        description = "SQLite database and its backup snapshot.";
      };

      adminPort = lib.mkOption {
        type = lib.types.port;
        default = 7318;
        description = "Host port for the admin listener (loopback; reached via the tailnet).";
      };

      devicePort = lib.mkOption {
        type = lib.types.port;
        default = 8082;
        description = "Host port for the device listener.";
      };

      deviceBindAddress = lib.mkOption {
        type = lib.types.str;
        default = "0.0.0.0";
        description = ''
          Host address the device listener is published on. Docker's DNAT bypasses the NixOS firewall, so
          0.0.0.0 means every interface; set the host's LAN address to restrict it to that network.
        '';
      };

      publicBaseUrl = lib.mkOption {
        type = lib.types.str;
        default = "https://bread.vinnix.net";
        description = "Public origin of the site (the tunnel's hostname).";
      };

      adminBaseUrl = lib.mkOption {
        type = lib.types.str;
        default = "https://breadadmin.vinnix.net";
        description = "Tailnet origin of the admin UI. The admin listener refuses any other Host.";
      };

      tunnelSecretFile = lib.mkOption {
        type = lib.types.path;
        description = "Age-encrypted .env with TUNNEL_TOKEN=... for this stack's own Cloudflare tunnel.";
      };

      deviceTokenFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = ''
          Age-encrypted file with the device listener's shared secret (one line).
          null = the device port is not published and nothing can connect to it.
        '';
      };
    };

  nixos =
    {
      cfg,
      lib,
      pkgs,
      resolveUser,
      ...
    }:
    let
      svc = resolveUser cfg.serviceUser;
      hasDevice = cfg.deviceTokenFile != null;
      # Neither container needs privileges, a writable root, or new capabilities.
      locked = {
        read_only = true;
        cap_drop = [ "ALL" ];
        security_opt = [ "no-new-privileges:true" ];
      };
    in
    {
      mine.services.dockerCompose.stacks.bread = {
        # Locally built app image; cloudflared is pinned below.
        autoUpdate.enable = false;
        # The first start builds the image from source.
        timeoutStartSec = "15min";

        # The tunnel token goes to cloudflared only, never to the app.
        agenix.envFile = {
          file = cfg.tunnelSecretFile;
          services = [ "cloudflared" ];
        };

        agenix.secrets = lib.mkIf hasDevice {
          bread-device-token = {
            file = cfg.deviceTokenFile;
            owner = svc.uid;
            group = svc.gid;
            containerPath = "/run/secrets/device_token";
            services = [ "app" ];
          };
        };

        # Admin UI (tailnet only). Not "bread": that name is the public site.
        tailscale.services.breadadmin.port = cfg.adminPort;

        storage.directories."${cfg.dataDir}" = {
          owner = svc.uid;
          group = svc.gid;
        };

        backup = {
          enable = true;
          # The live database is WAL-mode SQLite; back up a consistent snapshot instead of the raw file.
          paths = [ "${cfg.dataDir}/backup" ];
          backupPrepareCommand = ''
            ${pkgs.docker}/bin/docker exec bread-app bun scripts/backup.ts
          '';
        };

        compose = {
          services.app = locked // {
            image = "localhost/bread:local";
            build = {
              context = cfg.source;
              dockerfile = "deploy/Dockerfile";
            };
            container_name = "bread-app";
            restart = "unless-stopped";
            user = "${svc.uid}:${svc.gid}";
            tmpfs = [ "/tmp" ];
            ports =
              # Admin: the module binds this to loopback.
              [ "${toString cfg.adminPort}:8081" ]
              # Device: an explicit host address opts out of the loopback default.
              ++ lib.optional hasDevice "${cfg.deviceBindAddress}:${toString cfg.devicePort}:8082";
            # 8080 is intentionally NOT published: only cloudflared reaches it, over the stack network.
            environment = {
              DATA_DIR = "/data";
              PUBLIC_BASE_URL = cfg.publicBaseUrl;
              ADMIN_BASE_URL = cfg.adminBaseUrl;
            }
            // lib.optionalAttrs hasDevice { DEVICE_TOKEN_FILE = "/run/secrets/device_token"; };
            volumes = [ "${cfg.dataDir}:/data" ];
            healthcheck = {
              test = [
                "CMD"
                "bun"
                "-e"
                "const r = await fetch('http://127.0.0.1:8081/api/state'); process.exit(r.ok ? 0 : 1)"
              ];
              interval = "30s";
              timeout = "5s";
              retries = 3;
            };
          };

          services.cloudflared = locked // {
            image = "cloudflare/cloudflared:2026.10.7";
            container_name = "bread-cloudflared";
            restart = "unless-stopped";
            command = "tunnel --no-autoupdate run";
            depends_on = [ "app" ];
          };
        };
      };
    };
}
