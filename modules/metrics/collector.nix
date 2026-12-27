# Collects metrics from the home network and pushes them to Prometheus on external0
# (services/monitoring). It runs on its own VM (hosts/metrics) on MGMT, next to the
# switch, BMCs and Proxmox, so external0, the host facing the internet, needs no way
# in there and holds none of their logins.
#
# One-time setup, as root here unless it says otherwise. The exporters stay off
# until their file exists; systemctl start them after adding it.
#
# 1. The push: see ./link.nix.
#
# 2. Proxmox, read-only. On one node of each cluster:
#      pveum user add metrics@pve
#      pveum acl modify / --users metrics@pve --roles PVEAuditor
#      pveum user token add metrics@pve collector --privsep 0
#    then put this in /var/lib/secrets/pve.yml, mode 600, with the token it printed:
#      default:
#        user: metrics@pve
#        token_name: collector
#        token_value: ...
#        verify_ssl: true
#    Then: systemctl start prometheus-pve-exporter
#    It asks each node by the name on its Let's Encrypt certificate,
#    <node>.pve.sus.cx, so a new node needs that name and an ACME certificate.
#    Temperatures: on each node, let only this VM reach node_exporter, then install it:
#      mkdir -p /etc/systemd/system/prometheus-node-exporter.service.d
#      printf '[Service]\nIPAddressDeny=any\nIPAddressAllow=localhost 10.67.10.113\n' \
#        > /etc/systemd/system/prometheus-node-exporter.service.d/only-metrics-vm.conf
#      apt install --no-install-recommends prometheus-node-exporter
#    (Not Proxmox's firewall: it is off on the nodes themselves.)
#
# 3. The switch and iDRAC: an SNMPv3 user (authPriv, SHA and AES) with read-only
#    access, the same on each, with SNMP v1 and v2 turned off. Its login goes in
#    /var/lib/secrets/snmp.env, mode 600:
#      SNMP_USERNAME=...
#      SNMP_AUTH_PASSWORD=...
#      SNMP_PRIV_PASSWORD=...
#    Then: systemctl start prometheus-snmp-exporter
#
# 4. A UPS, on the Proxmox node it's plugged into: apt install nut, give it a section
#    in /etc/nut/ups.conf and set MODE=netserver in /etc/nut/nut.conf. Reading it
#    takes no login, so let only this VM reach it, then have it listen:
#      mkdir -p /etc/systemd/system/nut-server.service.d
#      printf '[Service]\nIPAddressDeny=any\nIPAddressAllow=localhost 10.67.10.113\n' \
#        > /etc/systemd/system/nut-server.service.d/only-metrics-vm.conf
#      echo 'LISTEN 0.0.0.0 3493' >> /etc/nut/upsd.conf
#      systemctl daemon-reload && systemctl restart nut-server
#    This only reads it: nothing shuts down when the battery runs low.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  link = import ./link.nix;
  targets = import ./targets.nix;
  exporters = config.services.prometheus.exporters;

  pveFile = "/var/lib/secrets/pve.yml";
  snmpEnv = "/var/lib/secrets/snmp.env";
  pushDir = "/var/lib/metrics-push";
  credentials = "/run/credentials/prometheus.service";

  tailnet = lib.filterAttrs (_: address: address != null) targets.tailnet;
  nodes = targets.home // tailnet // targets.proxmox;

  # One entry per host, so each metric carries the host's name
  direct = lib.mapAttrsToList (
    instance: address: {
      targets = [ "${address}:9100" ];
      labels = { inherit instance; };
    }
  );

  # The Proxmox and SNMP exporters are asked about a device rather than being on it
  through =
    port: hosts:
    {
      static_configs = lib.mapAttrsToList (instance: address: {
        targets = [ address ];
        labels = { inherit instance; };
      }) hosts;
      relabel_configs = [
        {
          source_labels = [ "__address__" ];
          target_label = "__param_target";
        }
        {
          target_label = "__address__";
          replacement = "127.0.0.1:${toString port}";
        }
      ];
    };

  snmp =
    job: modules: hosts:
    lib.optional (hosts != { }) (
      through exporters.snmp.port hosts
      // {
        job_name = job;
        metrics_path = "/snmp";
        params = {
          auth = [ "home" ];
          module = modules;
        };
        scrape_interval = "60s";
        scrape_timeout = "50s";
      }
    );

  # Up means it gives a page, a redirect or a login prompt. Redirects aren't followed,
  # or everything would look down along with Authentik.
  blackboxConfig = pkgs.writeText "blackbox.yml" (
    builtins.toJSON {
      modules.site = {
        prober = "http";
        timeout = "10s";
        http = {
          preferred_ip_protocol = "ip4";
          follow_redirects = false;
          fail_if_not_ssl = true;
          valid_status_codes = [ 200 204 301 302 303 307 308 401 403 ];
        };
      };
    }
  );

  # The variables are filled in from snmpEnv when it starts
  snmpConfig = pkgs.writeText "snmp-home.yml" (
    builtins.toJSON {
      modules.omniswitch = import ./omniswitch.nix;
      modules.idrac = import ./idrac.nix;
      auths.home = {
        version = 3;
        security_level = "authPriv";
        username = "\${SNMP_USERNAME}";
        auth_protocol = "SHA";
        password = "\${SNMP_AUTH_PASSWORD}";
        priv_protocol = "AES";
        priv_password = "\${SNMP_PRIV_PASSWORD}";
      };
    }
  );
in
{
  imports = [
    ./node.nix
    ../loopback-guard.nix
  ];

  metrics.scrapedFrom = "localhost";

  # Agent mode: no storage, queries or alerts here, only a buffer for when
  # external0 is away
  services.prometheus = {
    enable = true;
    enableAgentMode = true;
    listenAddress = "127.0.0.1";
    # the push key only exists on the host
    checkConfig = "syntax-only";
    globalConfig.scrape_interval = "30s";
    remoteWrite = [
      {
        url = "https://${link.domain}/api/v1/write";
        tls_config = {
          cert_file = "${credentials}/cert.pem";
          key_file = "${credentials}/key.pem";
        };
      }
    ];
    scrapeConfigs = [
      {
        job_name = "node";
        static_configs = direct nodes ++ [
          {
            targets = [ "127.0.0.1:${toString exporters.node.port}" ];
            labels.instance = config.networking.hostName;
          }
        ];
      }
      (
        through exporters.pve.port (lib.mapAttrs (node: _: "${node}.pve.sus.cx") targets.proxmox)
        // {
          job_name = "proxmox";
          metrics_path = "/pve";
          scrape_interval = "60s";
          scrape_timeout = "30s";
        }
      )
      (
        through exporters.blackbox.port targets.services
        // {
          job_name = "service";
          metrics_path = "/probe";
          params.module = [ "site" ];
          scrape_interval = "60s";
          scrape_timeout = "15s";
        }
      )
    ]
    ++ [
      {
        job_name = "ups";
        metrics_path = "/ups_metrics";
        static_configs = lib.mapAttrsToList (instance: address: {
          targets = [ address ];
          labels = { inherit instance; };
        }) targets.upses;
        relabel_configs = [
          {
            source_labels = [ "__address__" ];
            target_label = "__param_server";
          }
          {
            target_label = "__address__";
            replacement = "127.0.0.1:${toString exporters.nut.port}";
          }
        ];
      }
    ]
    ++ snmp "switch" [ "system" "if_mib" "omniswitch" ] targets.switches
    ++ snmp "idrac" [ "idrac" ] targets.idracs;

    exporters.pve = {
      enable = true;
      listenAddress = "127.0.0.1";
      configFile = pveFile;
    };
    exporters.blackbox = {
      enable = true;
      listenAddress = "127.0.0.1";
      configFile = blackboxConfig;
    };
    exporters.nut = {
      enable = true;
      listenAddress = "127.0.0.1";
      nutVariables = [
        "battery.charge"
        "battery.runtime"
        "battery.runtime.low"
        "battery.voltage"
        "input.transfer.high"
        "input.transfer.low"
        "input.voltage"
        "ups.load"
        "ups.realpower.nominal"
        "ups.status"
      ];
    };
    exporters.snmp = {
      enable = true;
      listenAddress = "127.0.0.1";
      # the modules it comes with, plus our login, switch and iDRAC
      configurationPath = "${pkgs.prometheus-snmp-exporter.src}/snmp.yml";
      # The check would have to build something just to evaluate this host
      enableConfigCheck = false;
      extraFlags = [ "--config.file=${snmpConfig}" ];
      environmentFile = snmpEnv;
    };
  };

  networking.hosts.${link.address} = [ link.domain ];
  # Only in the home DNS (modules/ts-router/dns.nix), which this host doesn't use
  networking.hosts.${targets.home.sftpgo} = [ "bighdd.sus.cx" ];
  networking.hosts.${targets.home.internal0} = [ "frigate.sus.cx" ];

  # Only Prometheus asks the exporters anything, and nothing asks Prometheus
  loopbackGuard.ports = {
    ${toString config.services.prometheus.port} = [ ];
    ${toString exporters.node.port} = [ "prometheus" ];
    ${toString exporters.pve.port} = [ "prometheus" ];
    ${toString exporters.snmp.port} = [ "prometheus" ];
    ${toString exporters.blackbox.port} = [ "prometheus" ];
    ${toString exporters.nut.port} = [ "prometheus" ];
  };

  systemd.services = {
    metrics-push-key = {
      description = "Make the key this host pushes metrics with";
      path = [ pkgs.openssl ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -eu
        umask 077
        mkdir -p ${pushDir}
        cd ${pushDir}
        if [ ! -s cert.pem ]; then
          openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes \
            -days 3650 -subj /CN=${config.networking.hostName} \
            -addext extendedKeyUsage=clientAuth \
            -keyout key.pem -out cert.pem.new
          mv cert.pem.new cert.pem
        fi
      '';
    };

    prometheus = {
      requires = [ "metrics-push-key.service" ];
      after = [ "metrics-push-key.service" ];
      serviceConfig = {
        LoadCredential = [
          "cert.pem:${pushDir}/cert.pem"
          "key.pem:${pushDir}/key.pem"
        ];
        ProtectSystem = lib.mkForce "strict";
        IPAddressDeny = "any";
        IPAddressAllow = [
          "localhost"
          link.address
        ]
        ++ lib.attrValues nodes;
      };
    };

    # Each exporter reaches the devices it's for and nothing else
    prometheus-pve-exporter = {
      unitConfig.ConditionPathExists = pveFile;
      environment.REQUESTS_CA_BUNDLE = "/etc/ssl/certs/ca-certificates.crt";
      serviceConfig = {
        ProtectProc = "invisible";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
        IPAddressDeny = "any";
        IPAddressAllow = [ "localhost" ] ++ lib.attrValues targets.proxmox;
      };
    };
    # The internet, but of the home network only the sites with no public address
    prometheus-blackbox-exporter.serviceConfig = {
      ProtectProc = "invisible";
      IPAddressDeny = [
        "10.0.0.0/8"
        "100.64.0.0/10"
        "172.16.0.0/12"
        "192.168.0.0/16"
        "link-local"
        "fc00::/7"
      ];
      IPAddressAllow = [
        "localhost"
        targets.home.sftpgo
        targets.home.internal0
      ];
    };
    prometheus-nut-exporter.serviceConfig = {
      ProtectProc = "invisible";
      SystemCallFilter = [
        "@system-service"
        "~@privileged"
      ];
      IPAddressDeny = "any";
      IPAddressAllow = [ "localhost" ] ++ lib.attrValues targets.upses;
    };
    prometheus-snmp-exporter = {
      unitConfig.ConditionPathExists = snmpEnv;
      serviceConfig = {
        ProtectProc = "invisible";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
        IPAddressDeny = "any";
        IPAddressAllow = [
          "localhost"
        ]
        ++ lib.attrValues targets.switches
        ++ lib.attrValues targets.idracs;
      };
    };
  };
}
