{ pkgs, nixos }:
# Checks vinnix's LAN media shares: exactly movies and tv, read-only, login
# required (no guests, no anonymous sessions), only the home subnet, SMB2+, and
# the Samba ports (SMB 445/139, NetBIOS 137/138) opened on the home Wi-Fi
# interface alone (not tailscale0, docker bridges or the VPNs).
#   nix build .#checks.x86_64-linux.vinnix-media-share
let
  cfg = nixos.config;
  share = cfg.features.jellyfin.lanShare;
  fw = cfg.networking.firewall;
  facts = pkgs.writeText "vinnix-share-facts.json" (
    builtins.toJSON {
      global = {
        tcp = fw.allowedTCPPorts;
        udp = fw.allowedUDPPorts;
        tcpRanges = fw.allowedTCPPortRanges;
        udpRanges = fw.allowedUDPPortRanges;
      };
      perInterface = lib.mapAttrs (_: i: {
        tcp = i.allowedTCPPorts;
        udp = i.allowedUDPPorts;
        tcpRanges = i.allowedTCPPortRanges;
        udpRanges = i.allowedUDPPortRanges;
      }) fw.interfaces;
      # A package shell (the default, shadow) resolves to its shellPath, like the users module does.
      shareUserShell =
        let
          s = cfg.users.users.${share.user}.shell;
        in
        if lib.isDerivation s then "${s}${s.shellPath or ""}" else toString s;
      shareUserIsSystem = cfg.users.users.${share.user}.isSystemUser;
    }
  );
  inherit (pkgs) lib;
in
pkgs.runCommand "vinnix-media-share-test"
  {
    nativeBuildInputs = [
      cfg.services.samba.package
      pkgs.jq
    ];
  }
  ''
    fail() { echo "FAIL: $*" >&2; exit 1; }
    conf=${cfg.environment.etc."samba/smb.conf".source}
    mkdir -p state/{lock,lib,cache,pid}
    tp() {
      testparm -s \
        --option="lock directory=$PWD/state/lock" --option="state directory=$PWD/state/lib" \
        --option="cache directory=$PWD/state/cache" --option="pid directory=$PWD/state/pid" \
        "$@" "$conf" 2>/dev/null
    }
    # Effective value of parameter $2 in section $1, defaults included.
    param() { tp --section-name="$1" --parameter-name="$2"; }

    tp >/dev/null || fail "testparm rejects smb.conf"

    sections=$(tp | grep -oE '^\[[^]]+\]' | tr -d '[]' | sort | tr '\n' ' ')
    [ "$sections" = "global movies tv " ] || fail "sections: '$sections'"

    for s in movies tv; do
      [ "$(param $s path)" = "/data/jellyfin/media/$s" ] || fail "$s path: $(param $s path)"
      [ "$(param $s 'read only')" = "Yes" ] || fail "$s is writable"
      [ "$(param $s 'guest ok')" = "No" ] || fail "$s allows guests"
      [ "$(param $s 'valid users')" = "${share.user}" ] || fail "$s valid users: $(param $s 'valid users')"
      [ "$(param $s 'hosts allow')" = "${share.subnet}" ] || fail "$s hosts allow: $(param $s 'hosts allow')"
      [ "$(param $s 'hosts deny')" = "0.0.0.0/0" ] || fail "$s hosts deny: $(param $s 'hosts deny')"
    done
    [ "$(param global 'map to guest')" = "Never" ] || fail "map to guest: $(param global 'map to guest')"
    [ "$(param global 'restrict anonymous')" = "2" ] || fail "anonymous sessions allowed: $(param global 'restrict anonymous')"
    [ "$(param global 'server min protocol')" = "SMB2" ] || fail "server min protocol: $(param global 'server min protocol')"
    [ "$(param global 'interfaces')" = "${share.interface}" ] || fail "nmbd interfaces: $(param global 'interfaces')"

    f=${facts}
    # Does firewall rule set $1 (an object with tcp/udp lists and ranges) open $2/$3?
    opens='def opens($p; $port): (.[$p] | index($port)) or ((.[$p + "Ranges"] // []) | any(.from <= $port and .to >= $port));'
    for pp in tcp:445 tcp:139 udp:137 udp:138; do
      p=''${pp%%:*}; port=''${pp##*:}
      jq -e --arg p "$p" --argjson port "$port" "$opens .global | opens(\$p; \$port) | not" $f >/dev/null \
        || fail "$p/$port is open on every interface"
      ifs=$(jq -c --arg p "$p" --argjson port "$port" \
        "$opens [.perInterface | to_entries[] | select(.value | opens(\$p; \$port)) | .key]" $f)
      [ "$ifs" = '["${share.interface}"]' ] || fail "$p/$port open on interfaces $ifs, want only ${share.interface}"
    done
    jq -e '.shareUserIsSystem and (.shareUserShell | test("nologin"))' $f >/dev/null \
      || fail "share user is not a no-login system account: $(jq -c . $f)"

    echo "vinnix-media-share: all checks passed"
    touch $out
  ''
