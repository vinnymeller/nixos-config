{ pkgs, nixos }:
# Checks vinnix's Wi-Fi profiles, written as the host writes them but with made-up
# values: NetworkManager reads both, the preferred one is locked to one access point
# (what stops the scans that drop the tunnels), the fallback isn't, and the values come
# from the secret, never the store. And the script that gets the card off its slow sending
# rate does nothing unless it's stuck, forces fast rates last, and always lifts that again.
#   nix build .#checks.x86_64-linux.vinnix-wifi
let
  cfg = nixos.config;
  unstick = (pkgs.lib.head cfg.networking.networkmanager.dispatcherScripts).source;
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

    mkdir -p bin sys/class/net/{card,other}/device
    ln -s /drivers/rtw89_8922ae sys/class/net/card/device/driver
    ln -s /drivers/iwlwifi sys/class/net/other/device/driver
    # A card that is stuck until iw was given the rates $FREED_BY times.
    cat > bin/iw <<EOF
    #!$SHELL
    if [ "\$3" = set ]; then echo "\''${*:4}" >> $PWD/calls; exit; fi
    [ \$(wc -l < $PWD/calls) -ge \$FREED_BY ] && echo "	tx bitrate:	720.6 MBit/s 80MHz HE-MCS 7 HE-NSS 2" \
      || echo "	tx bitrate:	51.6 MBit/s HE-MCS 2 HE-NSS 2"
    EOF
    printf '#!%s\n' "$SHELL" > bin/sleep
    chmod +x bin/*
    sed -e "s#/sys/#$PWD/sys/#" -e "s#/nix/store/[^ ]*/bin/iw#$PWD/bin/iw#" ${unstick} > unstick
    # The rates the script sets for interface $1 on event $2 when the $3rd set frees the card.
    sets() { : > calls; FREED_BY=$3 PATH=$PWD/bin:$PATH bash unstick "$1" "$2" > said || true; paste -sd, calls; }
    [ -z "$(sets card up 0)$(sets card down 9)$(sets other up 9)" ] || fail "rates were set with nothing stuck"
    [ "$(sets card up 1)" = "bitrates" ] || fail "freed by the first set, but ran: $(paste -sd, calls)"
    [ "$(sets card up 2)" = "bitrates,bitrates he-mcs-5 2:7-11,bitrates" ] || fail "still stuck, and ran: $(paste -sd, calls)"
    grep -q "by forcing" said || fail "said: $(cat said)"
    [ "$(sets card up 9 | sed 's/.*,//')" = "bitrates" ] || fail "the limit stays on when nothing helps"

    echo "vinnix-wifi: all checks passed"
    touch $out
  ''
