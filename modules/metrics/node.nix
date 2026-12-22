# node_exporter: this host's CPU, memory, disks, network and temperatures, on port
# 9100. There's no login on it, so metrics.scrapedFrom picks the one place that can
# reach it.
{ config, lib, ... }:
let
  link = import ../relay/link.nix;
  targets = import ./targets.nix;
  from = config.metrics.scrapedFrom;
  port = config.services.prometheus.exporters.node.port;
in
{
  options.metrics.scrapedFrom = lib.mkOption {
    type = lib.types.enum [
      "localhost" # Prometheus on this host
      "collector" # the metrics VM, over the home network
      "relay" # external0, over the relay's WireGuard link
      "tailnet" # the metrics VM, over Tailscale
    ];
    description = "Where this host's node_exporter can be reached from.";
  };

  config = {
    services.prometheus.exporters.node = {
      enable = true;
      # Which services have failed
      enabledCollectors = [ "systemd" ];
      # The firewall decides who gets in, rather than the address, which may not
      # be up yet at boot
      listenAddress = if from == "localhost" then "127.0.0.1" else "0.0.0.0";
      openFirewall = from == "relay";
      firewallRules = lib.mkIf (from == "relay") ''
        iifname "wg0" ip saddr ${link.home.address} tcp dport ${toString port} accept
      '';
    };
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = lib.optional (from == "tailnet") port;
    # Not the exporter's firewallFilter: that also goes to ip6tables, which refuses an
    # IPv4 address, and a rule that fails leaves the host with no firewall at all
    networking.firewall.extraCommands = lib.mkIf (from == "collector") ''
      iptables -A nixos-fw -p tcp -s ${targets.collector} --dport ${toString port} -m comment --comment node-exporter -j nixos-fw-accept
    '';

    systemd.services.prometheus-node-exporter.serviceConfig = {
      ProtectProc = "invisible";
      # It only ever answers; it has no reason to connect anywhere
      IPAddressDeny = "any";
      IPAddressAllow = {
        localhost = "localhost";
        collector = [ "localhost" targets.collector ];
        relay = [ "localhost" link.home.address ];
        tailnet = [ "localhost" "100.64.0.0/10" ];
      }.${from};
      SystemCallFilter = [
        "@system-service"
        "~@privileged"
        # Reads whether the clock is in sync; without CAP_SYS_TIME it can't set it
        "adjtimex"
        "clock_adjtime"
      ];
      # Refuse anything else rather than kill the exporter over one collector
      SystemCallErrorNumber = "EPERM";
    };

    assertions = [
      {
        # the relay's firewall is nftables, the others' iptables
        assertion = {
          localhost = true;
          tailnet = true;
          relay = config.networking.nftables.enable;
          collector = !config.networking.nftables.enable;
        }.${from};
        message = "modules/metrics/node.nix: the firewall rule for ${from} is written for the other firewall backend";
      }
    ];
  };
}
