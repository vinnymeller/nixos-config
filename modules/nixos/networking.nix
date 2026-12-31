{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;
  cfg = config.mine.networking;

  # $WIFI_* are filled in from `wifi.secretFile` when the profile is written to /run.
  wifiProfile = id: priority: accessPoint: {
    connection = {
      inherit id;
      type = "wifi";
      autoconnect-priority = priority;
    };
    wifi = {
      mode = "infrastructure";
      band = "a";
      ssid = "$WIFI_SSID";
    }
    // accessPoint;
    wifi-security = {
      key-mgmt = "sae";
      psk = "$WIFI_PSK";
    };
    ipv4.method = "auto";
    ipv6.method = "auto";
  };

  # vinnix's card (RTL8922AE) can stay at the rate it starts sending with on a new
  # connection, HE-MCS 2 at 20 MHz, which holds uploads to 40 Mbps
  # (https://bbs.archlinux.org/viewtopic.php?id=314510). Allowing only fast rates for a
  # moment gets it off that. Only then, and only if sending the card every rate again
  # didn't: a connection that can't hold the fast ones loses packets by the thousand.
  unstickWifiUpload = pkgs.writeShellScript "unstick-wifi-upload" ''
    interface=$1 event=$2
    [ "$event" = up ] || exit 0
    [ "$(basename "$(readlink "/sys/class/net/$interface/device/driver")")" = rtw89_8922ae ] || exit 0
    iw=${pkgs.iw}/bin/iw
    # iw names the width of every rate but a 20 MHz one.
    stuck() { [[ "$($iw dev "$interface" station dump)" =~ tx\ bitrate:[^M]*MBit/s\ HE-MCS\ [0-2]\  ]]; }

    sleep 15
    stuck || exit 0
    $iw dev "$interface" set bitrates
    sleep 5
    if stuck; then
      $iw dev "$interface" set bitrates he-mcs-5 2:7-11
      sleep 3
      $iw dev "$interface" set bitrates
      sleep 5
      stuck && echo "upload still stuck" || echo "upload unstuck by forcing fast rates"
    else
      echo "upload unstuck by setting the rates again"
    fi
  '';
in
{

  options.mine.networking = {
    enable = mkEnableOption "Enable networking configuration";

    wifi.secretFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = ''
        agenix env file for this host's Wi-Fi: WIFI_SSID, WIFI_PSK, and WIFI_BSSID, the
        address of the access point it uses. All three are secret, as an access point's
        address can be looked up to where it is.

        The host stays on that one access point. NetworkManager otherwise scans for a better
        one every 5 minutes, or 30 seconds after the signal dips, and vinnix's card (rtw89)
        passes no traffic for the 5 seconds a scan takes: long enough to drop a Cloudflare
        tunnel each time. If that access point is gone, a second profile joins any other
        with the same name, scans included.
      '';
    };
  };

  config = mkIf cfg.enable {

    networking.networkmanager = {
      enable = true;
      wifi.powersave = false;
      dispatcherScripts = [ { source = unstickWifiUpload; } ];

      ensureProfiles = mkIf (cfg.wifi.secretFile != null) {
        environmentFiles = [ config.age.secrets.wifi.path ];
        profiles = {
          home-wifi = wifiProfile "home-wifi" 10 { bssid = "$WIFI_BSSID"; };
          home-wifi-any = wifiProfile "home-wifi-any" 0 { };
        };
      };
    };

    age.secrets = mkIf (cfg.wifi.secretFile != null) {
      wifi.file = cfg.wifi.secretFile;
    };

    environment.systemPackages = with pkgs; [
      networkmanagerapplet
    ];

    systemd.services.network-watchdog = {
      description = "Restart NetworkManager if internet is unreachable";
      after = [ "NetworkManager.service" ];
      wants = [ "NetworkManager.service" ];
      wantedBy = [ "multi-user.target" ];
      startLimitBurst = 5;
      startLimitIntervalSec = 300;
      serviceConfig = {
        Type = "simple";
        Restart = "always";
        RestartSec = 10;
        ExecStart = pkgs.writeShellScript "network-watchdog" ''
          set +e
          ping=${pkgs.iputils}/bin/ping
          check_internet() {
            $ping -c 2 -W 5 1.1.1.1 &>/dev/null ||
            $ping -c 2 -W 5 8.8.8.8 &>/dev/null ||
            $ping -c 2 -W 5 9.9.9.9 &>/dev/null
          }
          while true; do
            sleep 30
            if ! check_internet; then
              sleep 15
              if ! check_internet; then
                echo "Internet unreachable after two checks, restarting NetworkManager"
                systemctl restart NetworkManager
                sleep 60
              fi
            fi
          done
        '';
      };
    };

  };
}
