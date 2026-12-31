{ pkgs, nixos }:
# Checks vinnix's Wi-Fi profiles, written as the host writes them but with made-up
# values: NetworkManager reads both, the preferred one is locked to one access point
# (what stops the scans that drop the tunnels), the fallback isn't, and the values come
# from the secret, never the store.
#   nix build .#checks.x86_64-linux.vinnix-wifi
let
  cfg = nixos.config;
  write = pkgs.writeText "write-wifi-profiles" cfg.systemd.services.NetworkManager-ensure-profiles.script;
in
pkgs.runCommand "vinnix-wifi-test"
  {
    nativeBuildInputs = [ cfg.networking.networkmanager.package ];
    WIFI_SSID = "test network";
    WIFI_PSK = "p$ss w=rd#1";
    WIFI_BSSID = "02:00:00:00:00:01";
  }
  ''
    fail() { echo "FAIL: $*" >&2; exit 1; }
    sed -e "s#/run/NetworkManager/system-connections#$PWD/profiles#g" -e '/connection reload/d' ${write} > write
    ! grep -q /run/ write || fail "the script writes somewhere this test doesn't know"
    bash -eu write

    # Property $2 of profile $1, as NetworkManager reads it.
    prop() { nmcli --offline -s -g "$2" connection modify connection.zone "" < "profiles/$1.nmconnection" > read && sed -n "s/^$2=//p" read; }

    for p in home-wifi home-wifi-any; do
      [ "$(prop $p ssid)" = "$WIFI_SSID" ] || fail "$p ssid: $(prop $p ssid)"
      [ "$(prop $p psk)" = "$WIFI_PSK" ] || fail "$p psk: $(prop $p psk)"
      [ "$(prop $p key-mgmt)" = "sae" ] || fail "$p key-mgmt: $(prop $p key-mgmt)"
    done
    [ "$(prop home-wifi bssid)" = "$WIFI_BSSID" ] || fail "home-wifi isn't locked: '$(prop home-wifi bssid)'"
    [ -z "$(prop home-wifi-any bssid)" ] || fail "home-wifi-any is locked: $(prop home-wifi-any bssid)"
    [ "$(prop home-wifi autoconnect-priority)" -gt "0$(prop home-wifi-any autoconnect-priority)" ] \
      || fail "home-wifi isn't preferred"

    echo "vinnix-wifi: all checks passed"
    touch $out
  ''
