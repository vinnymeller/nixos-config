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
      };

      dataDir = lib.mkOption {
        type = lib.types.str;
        default = "/data/jellyfin";
        description = "Base directory for Jellyfin data (config, cache, media).";
      };

      # For players that do best with the files themselves (a Zidoo's native
      # player keeps Dolby Vision profile 7 and lossless audio intact), and that
      # sit on the home LAN, so they skip the tailnet.
      lanShare = {
        enable = lib.mkEnableOption "read-only SMB shares of the movies and tv folders on the home LAN";
        interface = lib.mkOption {
          type = lib.types.str;
          example = "wlp8s0";
          description = "Home LAN interface; the SMB port is opened on this interface only.";
        };
        subnet = lib.mkOption {
          type = lib.types.str;
          example = "172.16.100.0/24";
          description = "Home LAN subnet; Samba refuses connections from anywhere else.";
        };
        user = lib.mkOption {
          type = lib.types.str;
          default = "media";
          description = ''
            Login for the shares: a system account with no shell or Unix password.
            Its Samba password is set once by hand (sudo smbpasswd -a <user>) and
            kept in /var/lib/samba.
          '';
        };
      };
    };
  nixos =
    {
      cfg,
      lib,
      resolveUser,
      ...
    }:
    let
      svc = resolveUser cfg.serviceUser;
      share = cfg.lanShare;
    in
    lib.mkMerge [
      (lib.mkIf share.enable {
        users.users.${share.user} = {
          isSystemUser = true;
          group = share.user;
          description = "Read-only SMB access to the Jellyfin library";
        };
        users.groups.${share.user} = { };

        services.samba = {
          enable = true;
          # nmbd (NetBIOS names) stays on: some players, the Zidoo included, ask
          # for the server's NetBIOS name before connecting, even by IP, and give
          # up when nothing answers. No domain membership, so no winbindd.
          winbindd.enable = false;
          settings = {
            global = {
              "server min protocol" = "SMB2_10";
              # nmbd answers on the home LAN only.
              "interfaces" = share.interface;
              "hosts allow" = share.subnet;
              "hosts deny" = "0.0.0.0/0";
              "map to guest" = "Never";
              # No anonymous sessions at all, not even to list the share names.
              "restrict anonymous" = "2";
              "use sendfile" = "yes";
              "load printers" = "no";
              "printing" = "bsd";
              "printcap name" = "/dev/null";
              "disable spoolss" = "yes";
            };
          }
          # Only the library folders: media/torrents (downloads in progress) stays out.
          // lib.genAttrs [ "movies" "tv" ] (dir: {
            path = "${cfg.dataDir}/media/${dir}";
            "read only" = "yes";
            "guest ok" = "no";
            "valid users" = share.user;
            browseable = "yes";
          });
        };

        # SMB (445, and 139 for NetBIOS-session clients) plus NetBIOS name and
        # datagram service, on the home LAN interface only.
        networking.firewall.interfaces.${share.interface} = {
          allowedTCPPorts = [
            445
            139
          ];
          allowedUDPPorts = [
            137
            138
          ];
        };
      })
      {
        mine.services.dockerCompose.stacks.jellyfin = {
          autoUpdate.enable = true;
          gpu.services = [ "jellyfin" ];
          # Shared: friends on the tailnet can reach this (and only the other
          # shared UIs), via its own node.
          tailscale.services.jellyfin = {
            port = 8096;
            shared = true;
            nodePort = 41642;
          };

          storage.directories =
            let
              ug = {
                owner = svc.uid;
                group = svc.gid;
              };
            in
            {
              "${cfg.dataDir}" = ug;
              "${cfg.dataDir}/cache" = ug;
              "${cfg.dataDir}/config" = ug;
              "${cfg.dataDir}/media" = ug;
            };

          compose = {
            services = {
              jellyfin = {
                image = "jellyfin/jellyfin";
                container_name = "jellyfin";
                user = "${svc.uid}:${svc.gid}";
                restart = "unless-stopped";
                ports = [
                  "8096:8096/tcp"
                  "7359:7359/udp"
                ];
                volumes = [
                  "${cfg.dataDir}/config:/config"
                  "${cfg.dataDir}/cache:/cache"
                  "${cfg.dataDir}/media:/media:ro"
                ];
              };
            };
          };
        };
      }
    ];
  home =
    {
      pkgs,
      ...
    }:
    {
      home.packages = [ pkgs.jellyfin-desktop ];
    };
}
