# Minecraft (Fabric, in Docker), at 10.67.20.102 from home or over Tailscale. Mods go
# in /var/lib/minecraft/mods.
#
# Players run plenty of code in here, so it's treated as if it could be hacked. The
# container has no privileges, a read-only system and only /var/lib/minecraft to write
# to, and the firewall below keeps it off this host, the cameras, the rest of the home
# network and the tailnet. It can reach public DNS and HTTPS, for logins and downloads.
#
# Server console, as root here:
#   docker exec -it minecraft rcon-cli
{
  config,
  lib,
  ...
}:
let
  # Whitelisted, and operators
  players = [
    "_fef_"
    "EerierGosling"
  ];

  # Pinned, because a world can't go back to an older version. Back up
  # /var/lib/minecraft before changing it.
  version = "26.4.1";

  address = "10.67.20.102";
  bridge = "mc0";
  chain = "minecraft-out";
  uid = 2010;

  docker = "${config.virtualisation.docker.package}/bin/docker";
  compose = "${docker} compose -p minecraft -f ${./docker-compose.yml}";
in
{
  virtualisation.docker = {
    enable = true;
    autoPrune.enable = true;
  };

  users.users.minecraft = {
    isSystemUser = true;
    group = "minecraft";
    inherit uid;
  };
  users.groups.minecraft.gid = uid;

  systemd.tmpfiles.rules = [ "d /var/lib/minecraft 0700 minecraft minecraft -" ];

  # Everything the container sends comes in on its bridge. This is in mangle's
  # PREROUTING because that's before Docker's and Tailscale's own rules, which would
  # accept some of it, and it covers both this host and everything past it. Replies to
  # players are part of connections they opened.
  networking.firewall.extraCommands = ''
    ip46tables -t mangle -N ${chain} 2>/dev/null || true
    ip46tables -t mangle -F ${chain}
    iptables -t mangle -A ${chain} -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
    ${lib.concatMapStrings
      (dns: ''
        iptables -t mangle -A ${chain} -d ${dns} -p udp --dport 53 -j RETURN
        iptables -t mangle -A ${chain} -d ${dns} -p tcp --dport 53 -j RETURN
      '')
      [
        "1.1.1.1"
        "9.9.9.9"
      ]
    }
    ${lib.concatMapStrings
      (range: ''
        iptables -t mangle -A ${chain} -d ${range} -j DROP
      '')
      [
        "0.0.0.0/8"
        "10.0.0.0/8"
        "100.64.0.0/10" # Tailscale
        "127.0.0.0/8"
        "169.254.0.0/16"
        "172.16.0.0/12"
        "192.168.0.0/16"
        "224.0.0.0/3"
      ]
    }
    iptables -t mangle -A ${chain} -p tcp --dport 443 -j RETURN
    # Everything else, and all of IPv6
    ip46tables -t mangle -A ${chain} -j DROP
    ip46tables -t mangle -D PREROUTING -i ${bridge} -j ${chain} 2>/dev/null || true
    ip46tables -t mangle -I PREROUTING -i ${bridge} -j ${chain}
  '';
  networking.firewall.extraStopCommands = ''
    ip46tables -t mangle -D PREROUTING -i ${bridge} -j ${chain} 2>/dev/null || true
    ip46tables -t mangle -F ${chain} 2>/dev/null || true
    ip46tables -t mangle -X ${chain} 2>/dev/null || true
  '';

  assertions = [
    {
      assertion = config.networking.firewall.enable && !config.networking.nftables.enable;
      message = "services/minecraft is kept isolated by the iptables firewall";
    }
  ];

  systemd.services.minecraft = {
    description = "Minecraft (docker compose)";
    wantedBy = [ "multi-user.target" ];
    after = [
      "docker.service"
      "firewall.service"
      "network-online.target"
    ];
    # Never without the firewall
    requires = [
      "docker.service"
      "firewall.service"
    ];
    wants = [ "network-online.target" ];
    environment = {
      MC_ADDRESS = address;
      MC_BRIDGE = bridge;
      MC_PLAYERS = lib.concatStringsSep "," players;
      MC_UID = toString uid;
      MC_VERSION = version;
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # --pull so restarts (e.g. the nightly auto-upgrade reboot) pick up new images
      ExecStart = "${compose} up -d --pull always --remove-orphans";
      ExecStop = "${compose} down";
      # longer than the container's stop_grace_period
      TimeoutStopSec = "2min";
    };
  };
}
