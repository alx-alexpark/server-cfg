# Isolation on 127.0.0.1, which systemd's sandboxing doesn't give: normally every
# process on a host can connect to every service listening there. Here a guarded
# port only takes connections from the users listed for it (and root), and a
# confined user can't connect to anything on this host but DNS and the guarded
# ports it's listed for.
#
# Matches by the connecting process's user, so those need fixed uids. Containers
# aren't affected: they have their own loopback.
{ config, lib, ... }:
let
  cfg = config.loopbackGuard;
  chain = "loopback-guard";
  uid = name: toString config.users.users.${name}.uid;
  names = lib.unique (cfg.confined ++ lib.concatLists (lib.attrValues cfg.ports));
in
{
  options.loopbackGuard = {
    ports = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      description = "TCP port = the users that may connect to it on this host.";
    };
    confined = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Users that can reach nothing else on this host.";
    };
  };

  config = lib.mkIf (cfg.ports != { } || cfg.confined != [ ]) {
    assertions = [
      {
        assertion = !config.networking.nftables.enable;
        message = "modules/loopback-guard.nix is written for the iptables firewall";
      }
    ]
    ++ map (name: {
      assertion = config.users.users.${name}.uid != null;
      message = "loopbackGuard: ${name} needs a fixed uid";
    }) names;

    # Runs again on every firewall reload, so it starts by emptying the chain
    networking.firewall.extraCommands = lib.concatStringsSep "\n" (
      [
        "ip46tables -N ${chain} 2>/dev/null || true"
        "ip46tables -F ${chain}"
        "ip46tables -A ${chain} -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN"
      ]
      ++ lib.concatLists (
        lib.mapAttrsToList (
          port: users:
          map (
            id: "ip46tables -A ${chain} -p tcp --dport ${port} -m owner --uid-owner ${id} -j RETURN"
          ) ([ "0" ] ++ map uid users)
          ++ [ "ip46tables -A ${chain} -p tcp --dport ${port} -j REJECT --reject-with tcp-reset" ]
        ) cfg.ports
      )
      ++ lib.concatMap (name: [
        "ip46tables -A ${chain} -p udp --dport 53 -m owner --uid-owner ${uid name} -j RETURN"
        "ip46tables -A ${chain} -p tcp --dport 53 -m owner --uid-owner ${uid name} -j RETURN"
        "ip46tables -A ${chain} -m owner --uid-owner ${uid name} -j REJECT"
      ]) cfg.confined
      ++ [
        "ip46tables -D OUTPUT -o lo -j ${chain} 2>/dev/null || true"
        "ip46tables -I OUTPUT -o lo -j ${chain}"
        ""
      ]
    );
    networking.firewall.extraStopCommands = ''
      ip46tables -D OUTPUT -o lo -j ${chain} 2>/dev/null || true
      ip46tables -F ${chain} 2>/dev/null || true
      ip46tables -X ${chain} 2>/dev/null || true
    '';
  };
}
