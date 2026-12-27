# Grafana. People sign in with Authentik: "monitoring" can look, "monitoring-admin"
# are Grafana admins. Everything else is set up from here, so changes made to the
# dashboards (./dashboards) or alerts in the browser don't last.
#
# There is also a local admin, for when Authentik is down. It only works from home
# or Tailscale. As root:
#   cat /var/lib/secrets/grafana/admin-password
#
# Alerts go to Slack through the webhook services/alerts uses. If it's added after
# Grafana's first start: systemctl restart grafana-secrets grafana
{
  config,
  lib,
  pkgs,
  ...
}:
let
  domain = "grafana.parkalex.dev";
  auth = "https://auth.parkalex.dev/application/o";

  # Made by grafana-oidc-secret (services/authentik)
  oidcSecret = "/var/lib/secrets/grafana-oidc-secret";
  webhook = "/var/lib/secrets/slack-webhook";
  secretsDir = "/var/lib/secrets/grafana";
  secret = name: "$__file{/run/credentials/grafana.service/${name}}";

  datasource = "prometheus";

  dashboards = pkgs.linkFarm "grafana-dashboards" (
    map (dashboard: {
      name = "${dashboard.uid}.json";
      path = pkgs.writeText "${dashboard.uid}.json" (builtins.toJSON dashboard);
    }) (import ./dashboards { inherit lib datasource; })
  );

  # Fires for each series where `expr` is above `above`, once it has been for `for`
  rule =
    uid:
    {
      title,
      expr,
      above ? 0,
      for ? "5m",
      summary,
    }:
    {
      inherit uid title for;
      condition = "C";
      noDataState = "OK";
      execErrState = "Error";
      annotations = { inherit summary; };
      data = [
        {
          refId = "A";
          relativeTimeRange = {
            from = 600;
            to = 0;
          };
          datasourceUid = datasource;
          model = {
            refId = "A";
            inherit expr;
            instant = true;
          };
        }
        {
          refId = "C";
          datasourceUid = "__expr__";
          model = {
            refId = "C";
            type = "threshold";
            expression = "A";
            conditions = [
              {
                evaluator = {
                  type = "gt";
                  params = [ above ];
                };
              }
            ];
          };
        }
      ];
    };

  rules = {
    host-down = {
      title = "Host down";
      expr = ''up{job="node"} == bool 0'';
      summary = "{{ $labels.instance }} isn't answering";
    };
    # relay0 and external0 come from here, so everything else going quiet at once
    # means the metrics VM or the push from it
    collector-silent = {
      title = "Home metrics stopped";
      expr = ''absent(up{instance="metrics"})'';
      for = "10m";
      summary = "Nothing has come from the metrics VM";
    };
    collection-failing = {
      title = "Device not answering";
      expr = ''up{job=~"proxmox|switch|idrac|ups"} == bool 0'';
      for = "10m";
      summary = "Can't collect {{ $labels.job }} metrics from {{ $labels.instance }}";
    };
    guest-down = {
      title = "VM down";
      # only those set to start at boot, so ones stopped on purpose stay quiet
      expr = ''
        (max by (id) (pve_up{id=~"(qemu|lxc)/.*"}) == bool 0)
          * on (id) group_left (name) max by (id, name) (pve_guest_info)
          * on (id) group_left () max by (id) (pve_onboot_status)
      '';
      summary = "{{ $labels.name }} ({{ $labels.id }}) is stopped in Proxmox";
    };
    hot = {
      title = "Running hot";
      expr = "max by (instance) (node_hwmon_temp_celsius)";
      above = 85;
      for = "10m";
      summary = "{{ $labels.instance }} has been over 85 °C";
    };
    switch-unhealthy = {
      title = "Switch hardware problem";
      # a fan stopped, too hot, or a power supply without power
      expr = ''
        max by (instance, part) (omniswitch_fan_status == bool 1)
          or max by (instance, part) (omniswitch_temperature_status > bool 3)
          or max by (instance, part) (omniswitch_part_status == bool 7)
      '';
      summary = "{{ $labels.instance }}: {{ $labels.part }} has a stopped fan, is too hot or has no power";
    };
    idrac-unhealthy = {
      title = "Server hardware problem";
      # 3 is ok; 4 and up are warnings to failures
      expr = ''
        max by (instance, part) (
          label_replace(
            {__name__=~"systemState.*StatusCombined|globalStorageStatus"},
            "part", "$1", "__name__", "(?:systemState|global)(.*?)(?:Device)?Status(?:Combined)?"
          )
        )
      '';
      above = 3;
      summary = "{{ $labels.instance }} reports a problem: {{ $labels.part }}";
    };
    disk-full = {
      title = "Disk nearly full";
      expr = ''
        100 - 100 * min by (instance, device) (
          node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|overlay|squashfs|efivarfs"}
            / node_filesystem_size_bytes
        )
      '';
      above = 90;
      for = "15m";
      summary = "{{ $labels.device }} on {{ $labels.instance }} is over 90% full";
    };
  };
in
{
  services.grafana = {
    enable = true;
    # No longer built in: without this Grafana downloads it from grafana.com. This
    # way it's pinned with everything else, and nothing can be installed later.
    declarativePlugins = [ pkgs.grafanaPlugins.prometheus ];
    settings = {
      server = {
        protocol = "socket";
        socket = "/run/grafana/grafana.sock";
        socket_mode = "0660";
        socket_gid = config.users.groups.grafana-web.gid;
        inherit domain;
        root_url = "https://${domain}/";
        enforce_domain = true;
      };
      security = {
        admin_user = "admin";
        admin_password = secret "admin-password";
        secret_key = secret "secret-key";
        cookie_secure = true;
        cookie_samesite = "lax";
        disable_gravatar = true;
        strict_transport_security = true;
        content_security_policy = true;
      };
      users = {
        allow_sign_up = false;
        allow_org_create = false;
      };
      auth = {
        login_maximum_inactive_lifetime_duration = "2d";
        # Someone taken out of the group stays in for up to this long
        login_maximum_lifetime_duration = "7d";
      };
      "auth.anonymous".enabled = false;
      "auth.basic".enabled = false;
      "auth.generic_oauth" = {
        enabled = true;
        name = "SussyNet";
        allow_sign_up = true;
        client_id = "grafana";
        client_secret = secret "oidc-secret";
        scopes = "openid profile email grafana";
        auth_url = "${auth}/authorize/";
        token_url = "${auth}/token/";
        api_url = "${auth}/userinfo/";
        use_pkce = true;
        login_attribute_path = "preferred_username";
        # set by blueprints/monitoring.yaml at every login; without one, no entry
        role_attribute_path = "grafana_role";
        role_attribute_strict = true;
      };
      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
        check_for_plugin_updates = false;
      };
      dashboards.default_home_dashboard_path = "${dashboards}/overview.json";
      plugins.plugin_admin_enabled = false;
      snapshots.external_enabled = false;
      public_dashboards.enabled = false;
    };

    provision = {
      enable = true;
      datasources.settings = {
        apiVersion = 1;
        prune = true;
        datasources = [
          {
            name = "Prometheus";
            type = "prometheus";
            uid = datasource;
            access = "proxy";
            url = "http://127.0.0.1:${toString config.services.prometheus.port}";
            isDefault = true;
            jsonData.timeInterval = "30s";
          }
        ];
      };
      dashboards.settings = {
        apiVersion = 1;
        providers = [
          {
            name = "server-cfg";
            options.path = dashboards;
          }
        ];
      };
      alerting = {
        contactPoints.settings = {
          apiVersion = 1;
          contactPoints = [
            {
              orgId = 1;
              name = "Slack";
              receivers = [
                {
                  uid = "slack";
                  type = "slack";
                  settings = {
                    url = secret "slack-webhook";
                    title = ''{{ .Status | toUpper }}: {{ .CommonLabels.alertname }}'';
                    text = ''{{ range .Alerts }}{{ .Annotations.summary }}{{ "\n" }}{{ end }}'';
                  };
                }
              ];
            }
          ];
        };
        policies.settings = {
          apiVersion = 1;
          policies = [
            {
              orgId = 1;
              receiver = "Slack";
              group_by = [ "alertname" ];
              group_wait = "30s";
              group_interval = "5m";
              repeat_interval = "1d";
            }
          ];
        };
        rules.settings = {
          apiVersion = 1;
          groups = [
            {
              orgId = 1;
              name = "servers";
              folder = "Alerts";
              interval = "1m";
              rules = lib.mapAttrsToList rule rules;
            }
          ];
        };
      };
    };
  };

  # Only for the socket: Caddy joins this rather than Grafana's own group
  users.groups.grafana-web.gid = 2007;

  loopbackGuard.confined = [ "grafana" ];

  systemd.services = {
    grafana-secrets = {
      description = "Generate Grafana's secrets and copy the Slack webhook";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -eu
        umask 077
        mkdir -p ${secretsDir}
        cd ${secretsDir}
        for name in admin-password secret-key; do
          [ -s $name ] || ${pkgs.openssl}/bin/openssl rand -hex 32 > $name
        done
        # Grafana won't start without some address here
        if [ -s ${webhook} ]; then
          cat ${webhook} > slack-webhook
        else
          echo https://hooks.slack.com/services/not-set-up > slack-webhook
        fi
      '';
    };

    grafana = {
      requires = [
        "grafana-secrets.service"
        "grafana-oidc-secret.service"
      ];
      after = [
        "grafana-secrets.service"
        "grafana-oidc-secret.service"
      ];
      serviceConfig = {
        SupplementaryGroups = [ "grafana-web" ];
        LoadCredential = [
          "admin-password:${secretsDir}/admin-password"
          "secret-key:${secretsDir}/secret-key"
          "slack-webhook:${secretsDir}/slack-webhook"
          "oidc-secret:${oidcSecret}"
        ];
        ProtectSystem = lib.mkForce "strict";
        ReadWritePaths = [ config.services.grafana.dataDir ];
        # A user namespace would hide the grafana-web group, which it has to give
        # its socket to
        PrivateUsers = false;
        ProcSubset = "pid";
        # Slack and Authentik are on the internet; nothing private is its business
        IPAddressAllow = "localhost";
        IPAddressDeny = [
          "10.0.0.0/8"
          "172.16.0.0/12"
          "192.168.0.0/16"
          "169.254.0.0/16"
          "100.64.0.0/10"
          "fc00::/7"
          "fe80::/10"
        ];
      };
    };

    caddy.serviceConfig.SupplementaryGroups = [ "grafana-web" ];
  };

  # The password form is for emergencies, so passwords can't be tried from the
  # internet: only from home, where Tailscale also comes in (modules/ts-router)
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    @password {
      method POST
      path /login /login/
      not remote_ip 10.67.0.0/16
    }
    respond @password 403
    reverse_proxy unix/${config.services.grafana.settings.server.socket}
  '';
}
