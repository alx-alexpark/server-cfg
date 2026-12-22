# The dashboard: Homepage at https://dash.parkalex.dev and Grafana at
# https://grafana.parkalex.dev, both only for the Authentik groups made in
# services/authentik/blueprints/monitoring.yaml. Prometheus behind them stores what
# the metrics VM pushes (modules/metrics/collector.nix), plus this host and relay0.
#
# How the parts are kept apart. Each runs as its own user in its own systemd
# sandbox, and on top of that:
#
#                 listens on              takes connections from   can connect to
#   Homepage      127.0.0.1:8082          oauth2-proxy             Prometheus
#   oauth2-proxy  a Unix socket           Caddy                    Homepage, Authentik
#   Grafana       a Unix socket           Caddy                    Prometheus, internet
#   Prometheus    127.0.0.1:9090          Caddy (pushes only),     node_exporter here
#                                         Homepage, Grafana        and on relay0
#   camera-relay  127.0.0.1:8083          Caddy                    nothing
#
# (modules/loopback-guard.nix for ports on this host, IPAddressDeny for the rest.)
# None of them can reach the home network, and Proxmox's firewall blocks this VM
# from it as well.
#
# DNS, all pointing at relay0 like the other sites: dash, grafana and metrics
# under parkalex.dev. modules/ts-router/dns.nix sends the first two straight here
# at home, so they work there without relay0.
{ config, lib, ... }:
let
  relay = import ../../modules/relay/link.nix;
  push = import ../../modules/metrics/link.nix;
  port = config.services.prometheus.port;
  nodePort = config.services.prometheus.exporters.node.port;
in
{
  imports = [
    ../../modules/loopback-guard.nix
    ../../modules/metrics/node.nix
    ./grafana.nix
    ./homepage.nix
    ../camera-feed
  ];

  metrics.scrapedFrom = "localhost";

  services.prometheus = {
    enable = true;
    listenAddress = "127.0.0.1";
    # whichever comes first
    retentionTime = "180d";
    extraFlags = [
      "--storage.tsdb.retention.size=10GB"
      "--web.enable-remote-write-receiver"
    ];
    globalConfig.scrape_interval = "30s";
    scrapeConfigs = [
      {
        job_name = "node";
        static_configs = [
          {
            targets = [ "127.0.0.1:${toString nodePort}" ];
            labels.instance = config.networking.hostName;
          }
          {
            targets = [ "${relay.relay.address}:${toString nodePort}" ];
            labels.instance = "relay0";
          }
        ];
      }
    ];
  };

  systemd.services.prometheus.serviceConfig = {
    ProtectSystem = lib.mkForce "strict";
    IPAddressDeny = "any";
    IPAddressAllow = [
      "localhost"
      relay.relay.address
    ];
  };

  loopbackGuard = {
    ports.${toString port} = [
      "caddy"
      "grafana"
      "homepage"
    ];
    ports.${toString nodePort} = [ "prometheus" ];
    confined = [ "prometheus" ];
  };

  # Where the metrics VM pushes. Only its key gets past the TLS handshake, and then
  # only to this one path: it can add metrics, but not read any.
  services.caddy.virtualHosts = lib.mkIf (push.pushCert != null) {
    ${push.domain}.extraConfig = ''
      tls {
        client_auth {
          mode require_and_verify
          trust_pool file ${push.pushCert}
        }
      }
      @push {
        method POST
        path /api/v1/write
      }
      handle @push {
        reverse_proxy 127.0.0.1:${toString port}
      }
      handle {
        respond 404
      }
    '';
  };
}
