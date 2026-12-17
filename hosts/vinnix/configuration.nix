{
  inputs,
  lib,
  config,
  pkgs,
  ...
}:
{
  imports = [
    ../../modules/nixos
  ];

  profile.selfhost = true;

  features.defaults.users = [ "vinny" ];

  features.arr.enable = true;
  features.arr.secretFile = ../../secrets/vinnix/arr.age;
  features.arr.vpnConfigFile = ../../secrets/vinnix/arr-wg0.conf.age;
  features.arr.forwardedPort = 29724;

  features.git.enable = true;
  features.gpg.enable = true;
  features.gpg.pinentryPackage = pkgs.pinentry-gnome3;
  features.yubikey.enable = true;
  # YubiKey touch for sudo (pam_u2f). Enable AFTER enrolling keys:
  #   1. pamu2fcfg -o pam://vinnix.net -i pam://vinnix.net        # first key
  #   2. pamu2fcfg -o pam://vinnix.net -i pam://vinnix.net -n     # each extra key, append to same line
  #   3. paste line(s) into u2f.mappings, then set u2f.enable = true
  #   4. keep a root shell open (`sudo -i` elsewhere) during `nixos-rebuild switch`
  features.yubikey.u2f.enable = true;
  features.yubikey.u2f.mappings = ''
    vinny:4/4bGVvZX/YJBOgH4fhU4z/n+Ga3n0K3jbizroR9rFdaAoe6uYy0yn9m3dTYXxWax9v/ZAFeGAall3fN23CP2A==,IXVOlDfNW65hS9ny1QgODUAoooBuPco15t3zAFTv0+46YhpiIr9wDdcPat209aIeZPGearyLsv1PW9yXblmpNg==,es256,+presence:jbmxnsKC0uTlXaAoBlvtnSW59OFMQkQGQ3QEjYqVdwd8AiQN/vklk/hInoM8kVuQJQNvCG2UILeZyhjR1Y24Og==,1XHwwO1cccBJ9Bl15yT0aYCjEaJFwZVVLDfIwLhW8ZNahfVJ8aOl646VKbirrU4VFU7JGjJfHyUCwkiTRnwP3w==,es256,+presence:G9vgzuRQATBTcGUrab/4QvXYPloUJzRPpO+pdopFpRRKzHCxJZmBlrCsN3H28ap/EaG6DYQW+wVJloReirMjVw==,qjCGGjGhrQHRz2JtU0IWy/bKiG7geqEYimecwL1/Yk0tdm51mXVeMa5isCzOEvJIiX5jWnxa6I5Rqv5NiGcfnA==,es256,+presence
  '';
  features.grimmory.enable = true;
  features.grimmory.secretFile = ../../secrets/vinnix/grimmory.age;
  features.hyprland.enable = true;
  features.resilience.enable = true;
  features.immich.enable = true;
  features.immich.secretFile = ../../secrets/vinnix/immich.age;
  features.jellyfin.enable = true;
  features.jellyfin.lanShare = {
    enable = true;
    interface = "wlp8s0";
    subnet = "172.16.100.0/24";
  };
  features.bread.enable = true;
  features.bread.tunnelSecretFile = ../../secrets/vinnix/bread-tunnel.age;
  # features.bread.deviceTokenFile = ../../secrets/vinnix/bread-device.age;
  features.korean.enable = true;
  features.korean.secretFile = ../../secrets/vinnix/korean.age;
  features.kitty.enable = true;
  features.nix.enable = true;
  features.paperless.enable = true;
  features.paperless.secretFile = ../../secrets/vinnix/paperless.age;
  features.ssh.enable = true;
  features.stylix.enable = true;
  features.tailscale.authKeyFile = ../../secrets/vinnix/tailscale-authkey.age;
  features.tailscale.enable = true;
  features.tmux.enable = true;
  features.valheim.enable = true;
  features.valheim.secretFile = ../../secrets/vinnix/valheim.age;
  features.vpn.airvpn.pskFile = ../../secrets/vinnix/airvpn-wg-psk.age;
  features.vpn.airvpn.secretFile = ../../secrets/vinnix/airvpn-wg-key.age;
  features.vpn.enable = true;
  features.vpn.mullvad.secretFile = ../../secrets/vinnix/mullvad-wg-key.age;
  features.vtt.enable = false; # aint rebuilding that shit
  features.vtt.geminiKeyFile = ../../secrets/vtt/gemini.age;
  features.zk.enable = true;
  features.zsh.enable = true;

  environment.etc.crypttab.text = ''
    data UUID=a84a3eeb-8805-4299-9467-a8cd4912a059 /etc/luks-keys/data.key luks
  '';

  fileSystems."/data" = {
    device = "/dev/mapper/data";
    fsType = "btrfs";
    options = [
      "defaults"
      "noatime"
    ];
  };

  mine.services.restic = {
    enable = true;
    rcloneConfAge = ../../secrets/vinnix/rclone.conf.age;
    passwordFileAge = ../../secrets/vinnix/restic-password.age;
    providers = {
      backblaze.target = "backblaze:vinnix-restic";
      storj.target = "storj:restic";
    };
    onFailure = {
      enable = true;
      notifyUser = "vinny";
    };

    jobs.moves = {
      paths = [
        "/var/backup/moves"
        "/var/lib/docker/volumes/moves-prod_images_prod/_data"
        "/home/vinny/dev/mxves/moves/.env.prod"
      ];
      # 30 day privacy policy
      pruneOpts = [ "--keep-within 30d" ];
      backupPrepareCommand = ''
        install -d -m 0700 /var/backup/moves
        # Postgres can still be coming up right after dockerd starts (e.g. a
        # rebuild restarted docker and the timer caught up in the same
        # transaction), so give it up to ~2 minutes to accept connections.
        pg=""
        for _ in $(seq 60); do
          pg=$(${pkgs.docker}/bin/docker ps -q \
            --filter label=com.docker.compose.project=moves-prod \
            --filter label=com.docker.compose.service=postgres)
          if [ -n "$pg" ] && ${pkgs.docker}/bin/docker exec "$pg" pg_isready -q; then
            break
          fi
          pg=""
          sleep 2
        done
        test -n "$pg"
        # Uncompressed so restic dedupes day to day; the repo compresses anyway.
        ${pkgs.docker}/bin/docker exec "$pg" sh -c \
          'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc -Z 0' \
          > /var/backup/moves/moves.dump.tmp
        # Roles (job_worker): a restore needs them before pg_restore runs.
        ${pkgs.docker}/bin/docker exec "$pg" sh -c \
          'pg_dumpall -U "$POSTGRES_USER" --globals-only' \
          > /var/backup/moves/globals.sql.tmp
        mv /var/backup/moves/moves.dump.tmp /var/backup/moves/moves.dump
        mv /var/backup/moves/globals.sql.tmp /var/backup/moves/globals.sql
      '';
    };
  };
  # The moves prepare step dumps postgres through the rootful docker daemon.
  # Without this ordering, a rebuild that restarts docker can fire the
  # (Persistent) timer while dockerd is still down and fail the whole job.
  systemd.services.restic-prepare-moves = {
    requires = [ "docker.service" ];
    after = [ "docker.service" ];
  };
  # Cap BuildKit's build cache. Unbounded, repeated moves prod image builds
  # piled up ~820GB of cache in /var/lib/docker/overlay2. 100GB still holds
  # several warm cargo release builds; past it, least-recently-used cache goes.
  virtualisation.docker.daemon.settings.builder.gc = {
    enabled = true;
    defaultMaxUsedSpace = "100GB";
  };
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true;
    daemon.settings.builder.gc = {
      enabled = true;
      defaultMaxUsedSpace = "100GB";
    };
  };
  mine.services.dockerCompose.tailscale = {
    customDomain = "vinnix.net";
    cloudflareTokenFile = ../../secrets/vinnix/cloudflare-dns-token.age;
    # Separate from the host key in features.tailscale.authKeyFile: this one
    # registers the tailnet nodes Caddy creates for shared services, so
    # rotating or revoking it can't knock vinnix itself off the tailnet. Must
    # be reusable, pre-approved and tagged tag:shared; re-mint it before
    # marking a new service shared (see the option's description).
    authKeyFile = ../../secrets/vinnix/tailscale-svc-authkey.age;
  };

  age.secrets.vinnix-wpa-initrd = {
    file = ../../secrets/vinnix/wpa_supplicant.conf.age;
    path = "/etc/secrets/initrd/wpa_supplicant.conf";
    symlink = false;
  };

  boot.initrd =
    let
      deviceUuid = "671efa4e-c795-4044-9b3a-24c1242c5394";
      device = "/dev/disk/by-uuid/${deviceUuid}";
      interface = "wlp8s0";
    in
    {
      kernelModules = [
        "rtw89_8922ae"
        "ccm"
        "ctr"
        "cmac" # for IGTK / management frame protection
      ];

      network = {
        enable = true;
        ssh = {
          enable = true;
          port = 2222;
          authorizedKeys = config.users.users.vinny.openssh.authorizedKeys.keys;
          hostKeys = [
            "/etc/secrets/initrd/ssh_host_rsa_key"
            "/etc/secrets/initrd/ssh_host_ed25519_key"
          ];
        };
      };

      luks.devices.crypted.device = device;

      systemd = {
        packages = [ pkgs.wpa_supplicant ];
        initrdBin = [ pkgs.wpa_supplicant ];
        targets.initrd.wants = [ "wpa_supplicant@${interface}.service" ];
        services = {
          "wpa_supplicant@" = {
            unitConfig.DefaultDependencies = false;
            after = lib.mkForce [ "sys-subsystem-net-devices-%i.device" ];
            requires = lib.mkForce [ "sys-subsystem-net-devices-%i.device" ];
          };
          sshd = {
            after = lib.mkForce [ "network.target" ];
            wants = lib.mkForce [ ];
            requires = lib.mkForce [ ];
          };
        };
        network = {
          enable = true;
          networks."10-wlan" = {
            matchConfig.Name = interface;
            networkConfig.DHCP = "no";
            address = [ "172.16.100.201/24" ];
            gateway = [ "172.16.100.1" ];
            dns = [ "172.16.100.1" ];
          };
        };
      };

      # need to rebuild twice
      secrets."/etc/wpa_supplicant/wpa_supplicant-${interface}.conf" =
        config.age.secrets.vinnix-wpa-initrd.path;
    };

  boot = {
    tmp.cleanOnBoot = true;
    supportedFilesystems = [ "ntfs" ];
    kernelPackages = pkgs.linuxPackages_latest; # use newest kernel
    kernelParams = [
      "ip=dhcp"
      "amd_iommu=soft"
      "processor.max_cstate=4"
      "idle=nomwait"
      "rtw89_pci.disable_clkreq=Y"
      "rtw89_pci.disable_aspm_l1=Y"
      "rtw89_pci.disable_aspm_l1ss=Y"
      "rtw89_core.disable_ps_mode=Y"
    ];
    blacklistedKernelModules = [
      #"nvidia"
      "nouveau"
    ];
    kernelModules = [
      "kvm-amd"
      "vfio_virqfd"
      "vfio_pci"
      "vfio_iommu_type1"
      "vfio"
    ];
    extraModprobeConfig = ''
      options btusb enable_autosuspend=n
    '';
    loader = {
      systemd-boot = {
        enable = true;
        # windows = {
        #   "11-windows-pro" = {
        #     title = "Windows 11 Pro";
        #     efiDeviceHandle = "HD1b";
        #   };
        # };
      };
      efi = {
        canTouchEfiVariables = true;
      };
    };
    kernel = {
      sysctl = {
        "net.ipv4.ip_forward" = 1;
        "vm.swappiness" = 10;
        "net.ipv4.tcp_keepalive_time" = 60;
        "net.ipv4.tcp_keepalive_intvl" = 10;
        "net.ipv4.tcp_keepalive_probes" = 3;
      };
    };
  };

  security = {
    polkit = {
      enable = true;
    };
    pam = {
      loginLimits = [
        {
          domain = "*";
          type = "soft";
          item = "nofile";
          value = 100000;
        }
      ];
    };
  };

  hardware = {
    bluetooth = {
      enable = true;
      powerOnBoot = true;
    };
    graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = with pkgs; [
        mesa
        libva-vdpau-driver
        nvidia-vaapi-driver
      ];
    };
    # pulseaudio.enable = true;
    # xpadneo.enable = true;
    opentabletdriver.enable = true; # OSU TABLET HERE WE GOOOOOOOO
  };

  services = {
    resolved = {
      enable = true;
      settings = {
        Resolve = {
          # LLMNR (UDP 5355) is a link-local name-resolution fallback and a
          # classic LAN spoofing/poisoning vector (Responder, NTLM relay). Real
          # DNS + Tailscale MagicDNS cover resolution, so it's pure unused
          # attack surface. (Was services.resolved.llmnr — renamed upstream.)
          LLMNR = "no";
        };
      };
    };
  };

  fonts = {
    fontconfig = {
      antialias = true;
      hinting.enable = true;
    };
  };

  documentation = {
    nixos.enable = true;
    man.enable = true;
    info.enable = true;
    doc.enable = true;
    dev.enable = true;
  };

  networking.hostName = "vinnix"; # Define your hostname.

  # Set your time zone.
  time.timeZone = "America/Chicago";

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";
  console = {
    font = "Lat2-Terminus16";
    useXkbConfig = true; # use xkbOptions in tty.
  };

  users.users = {
    vinny = {
      isNormalUser = true;
      autoSubUidGidRange = true; # subuid/subgid ranges rootless docker needs
      initialHashedPassword = "$6$GUm.78.XWDWW/7CE$TVA9j1bmmKEMiQ2289etaddvpaYpVUUWagW7A.TM6K13RThGq.E3f7MgPh.bBurysjJDDkceZDz7.CEhXUsY6.";
      uid = 1000;
      extraGroups = [
        "wheel"
        "libvirtd"
        "kvm"
        "qemu-libvirtd"
      ];
      openssh = {
        authorizedKeys = {
          keys = [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIZZ4L3vUmq827YJYRgupHjefxXX87OPPRpr+K0JB8NG"
            "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDkkYpg0w3r7I7NgQn3tTUbMZ3BSYeEQ1jA5zcQ8f6u9POWl///j5uIkJGUJ7ULNQJjAGxGiwXZ3pTqWm6kbErlP+SjzuNAznXmhbu/4xVb7ui0OCHq5riK62O3zLKMiK7ZWqeSUwc+iJHWNCmBaS0TXjqwj++1fU1o3xBZX2shNQQD6Ke6VDqJ1bEbE3d8yLfFiKjfZXTJ6/YKxyVO15hCn5urEIG6efEG+t0w7fwuHyA1dFfuUXSw9VuHcMxPNeYqVJa29ITz+CXdDvcXGXb4qOz60nvUHVZpBl/WjyhB3N+UXopAvd0v/ZB9Y0wqPNB8VX25+LURVpcPqeOOCEiDHrQmX6DCgVp07Y52wpgcBf5iiEk586BaeQBuA0Tn25m31YX9j10teLYp2pwJ7a1/DXUJtkO1IKLWGs0Hs38VgB5jmXjlsSXsnMkgpt8is7Uacm11BTmnJrPyF+sqWfT7WPuG5FsQ6Bk/rgnTP7LOs+kdJVxTMIyOCEskVW7u0eykofgs1zBAe9UyUp5UeQlCos++o3W0MO4xmBFhkkss7klRCHLJK0M047BFUX4WbnfqUDpXjON3kUl0LQwtm5QeFoSWH+tu3Y4o1B0+lIq47Up2Q2X4BDdfGS0dvmgGMXfXUcz467pYqLMzOfJpI/zZC7nAPlzRtA2JJvdK7fAtow=="
          ];
        };
      };
    };
  };
  users.groups.users.gid = 100;

  environment.systemPackages = with pkgs; [
    # linuxPackages_latest.perf  # TODO: readd this when its working
    # openvpn
    ragenix
    # firefox
    gnupg
    killall
    man-pages
    man-pages-posix
    spice
    vim
    wget
    wl-clipboard
    zsh
    libva-utils
    python3
    nodejs
    unzip
    smartmontools
    iw
    nftables
    tcpdump
    nvtopPackages.full
  ];

  # virtualisation.libvirtd.enable = true;

  system.stateVersion = "26.11"; # read documentation on configuration.nix before possibly changing this

  programs.steam.enable = true;

  # Tag each generation with Git hash
  # system.configurationRevision =
  #   if (inputs.self ? rev) then
  #     inputs.self.shortRev
  #   else
  #     throw "Refusing to build from a dirty Git tree!";
  # system.nixos.label = "GitRev.${config.system.configurationRevision}.Rel.${config.system.nixos.release}";

  programs.command-not-found.enable = false;

  programs.nix-ld.enable = true;

  services.xserver.videoDrivers = [
    "nvidia"
  ];
  hardware.nvidia = {
    # patchelf >= 0.19 (nixpkgs' default since 2026-10) breaks the driver's
    # non-PIE executables: it adds an RW LOAD for .dynamic at 0x3ff000 that
    # the following R LOAD (starting mid-page at 0x4002c4) overlaps, so the
    # page holding .dynamic ends up read-only. ld.so then faults writing
    # DT_DEBUG, and nvidia-smi, nvidia-powerd and nvidia-cuda-mps-control
    # segfault before main. Re-patch them from the untouched origBin copies
    # with stable's patchelf (0.15), using the same command as the nvidia
    # builder.sh. Drop once `nvidia-smi -L` works without this.
    package = config.boot.kernelPackages.nvidiaPackages.stable.overrideAttrs (old: {
      # generic.nix passes postInstall through as null when unset
      postInstall = lib.optionalString (old.postInstall != null) old.postInstall + ''
        for i in nvidia-cuda-mps-control nvidia-cuda-mps-server nvidia-smi nvidia-debugdump nvidia-powerd; do
          if [ -e "$bin/origBin/$i" ]; then
            install -Dm755 "$bin/origBin/$i" "$bin/bin/$i"
            ${pkgs.stable-pkgs.patchelf}/bin/patchelf \
              --interpreter "$(cat $NIX_CC/nix-support/dynamic-linker)" \
              --set-rpath "$out/lib:$libPath" "$bin/bin/$i"
          fi
        done
      '';
    });
    modesetting.enable = true;
    open = true;
    nvidiaSettings = true;
  };

  services.udev.extraRules = ''
    # 3090
    KERNEL=="card*", SUBSYSTEM=="drm", SUBSYSTEMS=="pci", KERNELS=="0000:01:00.0", SYMLINK+="dri/nvidia"
    # Disable WiFi power save for rtw89
    ACTION=="add", SUBSYSTEM=="net", KERNEL=="wl*", RUN+="${pkgs.iw}/bin/iw dev $name set power_save off"
    ACTION=="add", SUBSYSTEM=="net", KERNEL=="wl*", RUN+="${pkgs.iw}/bin/iw dev $name set bitrates he-mcs-5 2:4-11"
  '';

}
