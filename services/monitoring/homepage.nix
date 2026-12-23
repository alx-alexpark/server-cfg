# Homepage, the front page: bookmarks and a few live numbers. It has no login, so
# oauth2-proxy stands in front and asks Authentik. Edit the links below.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  domain = "dash.parkalex.dev";
  relay = import ../../modules/relay/link.nix;
  targets = import ../../modules/metrics/targets.nix;
  port = config.services.homepage-dashboard.listenPort;
  prometheus = "http://127.0.0.1:${toString config.services.prometheus.port}";

  # Made by dash-oidc-secret (services/authentik)
  oidcSecret = "/var/lib/secrets/dash-oidc-secret";
  cookieSecret = "/var/lib/secrets/dash-cookie-secret";

  link = name: icon: href: description: { ${name} = { inherit icon href description; }; };
  # Its address is in modules/metrics/targets.nix, where it's also checked
  service = name: icon: link name icon targets.services.${name};
  servers = ''up{job="node", instance=~"${lib.concatStringsSep "|" targets.servers}"}'';
  graphs = name: icon: uid: link name icon "https://grafana.parkalex.dev/d/${uid}";
  bookmark = name: abbr: href: { ${name} = [ { inherit abbr href; } ]; };
  # On the management network. Its address is its name.
  device = abbr: description: port: name: {
    ${name} = [
      {
        inherit abbr description;
        href = "https://${name}${port}";
      }
    ];
  };
  # Up to four numbers on a tile, each from a Prometheus query
  numbers = metrics: {
    type = "prometheusmetric";
    url = prometheus;
    refreshInterval = 30000;
    inherit metrics;
  };
  metric = label: query: format: { inherit label query format; };
  whole = suffix: {
    type = "number";
    inherit suffix;
    options.maximumFractionDigits = 0;
  };
in
{
  services.homepage-dashboard = {
    enable = true;
    listenPort = 8082;
    allowedHosts = domain;

    settings = {
      title = "SussyNet";
      # ./homepage-theme is only made for this one
      theme = "dark";
      color = "slate";
      # "$_", like laundry.sus.cx
      favicon = "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100'%3E%3Crect width='100' height='100' rx='16' fill='%2307090a'/%3E%3Ctext x='50' y='70' font-size='60' text-anchor='middle' fill='%2357f287' font-family='monospace'%3E$_%3C/text%3E%3C/svg%3E";
      # The page has no business being searched or updated from outside
      disableIndexing = true;
      hideVersion = true;
      disableUpdateCheck = true;
      target = "_blank";
      layout = [
        {
          Status = {
            style = "row";
            columns = 2;
          };
        }
        {
          Camera = {
            style = "row";
            columns = 1;
          };
        }
        {
          Graphs = {
            style = "row";
            columns = 3;
          };
        }
        {
          Services = {
            style = "row";
            columns = 3;
          };
        }
        {
          Hardware = {
            style = "row";
            columns = 3;
          };
        }
      ];
    };

    widgets = [
      {
        search = {
          provider = "custom";
          url = "https://search.sus.cx/search?q=";
          target = "_blank";
        };
      }
      { datetime.format.timeStyle = "short"; }
    ];

    # The terminal look of laundry.sus.cx and map.sus.cx
    customCSS = builtins.readFile ./homepage-theme/custom.css;
    customJS = builtins.readFile ./homepage-theme/custom.js;

    services = [
      {
        Camera = [
          {
            Live = {
              id = "camera";
              icon = "mdi-cctv";
              href = targets.services.Frigate;
              description = "Opens Frigate (home or Tailscale only)";
              # services/camera-feed
              widget = {
                type = "mjpeg";
                stream = "/camera";
              };
            };
          }
        ];
      }
      {
        Status = [
          {
            Services = {
              icon = "mdi-web";
              href = "https://grafana.parkalex.dev/d/collection";
              widget = numbers [
                (metric "Up" ''sum(probe_success{job="service"})'' (whole ""))
                (metric "Down" ''count(probe_success{job="service"} == 0) or vector(0)'' (whole ""))
                (metric "Server air" ''max(temperatureProbeReading * on (instance, temperatureProbeIndex) group_left () temperatureProbeLocationName{temperatureProbeLocationName=~".*Inlet.*"}) / 10'' (whole " °C"))
                (metric "Switch" "max(omniswitch_board_celsius)" (whole " °C"))
              ];
            };
          }
          {
            Servers = {
              icon = "prometheus.png";
              href = "https://grafana.parkalex.dev/d/overview";
              widget = numbers [
                (metric "Up" "sum(${servers})" (whole ""))
                (metric "Down" "count(${servers} == 0) or vector(0)" (whole ""))
                (metric "Hottest" "max(node_hwmon_temp_celsius)" (whole " °C"))
              ];
            };
          }
          {
            Proxmox = {
              icon = "proxmox.png";
              href = "https://amogusserver.pve.sus.cx:8006";
              widget = numbers [
                (metric "Running" ''count(max by (id) (pve_up{id=~"(qemu|lxc)/.*"}) == 1)'' (whole ""))
                (metric "Stopped" ''count(max by (id) (pve_up{id=~"(qemu|lxc)/.*"}) == 0) or vector(0)'' (whole ""))
              ];
            };
          }
          {
            Switch = {
              icon = "mdi-switch";
              href = "https://sw1.infra.sus.cx";
              widget = numbers [
                (metric "Ports up" ''count(ifOperStatus{ifName=~"1/1/.*"} == 1)'' (whole ""))
                (metric "Traffic" "sum(rate(ifHCInOctets[5m])) * 8" { type = "bitrate"; })
                (metric "PoE" "sum(omniswitch_poe_port_power) / 1000" (whole " W"))
              ];
            };
          }
        ];
      }
      {
        # Made in ./dashboards
        Graphs = [
          (graphs "Overview" "mdi-view-dashboard" "overview" "Everything at a glance")
          (graphs "Hosts" "mdi-server" "hosts" "CPU, memory, disks and heat")
          (graphs "Proxmox" "mdi-cube-outline" "proxmox" "Nodes, VMs and storage")
          (graphs "Switch" "mdi-switch" "switch" "Ports, traffic and PoE")
          (graphs "Server hardware" "mdi-thermometer" "hardware" "iDRAC: heat, fans and power")
          (graphs "Monitoring" "mdi-heart-pulse" "collection" "Services, and whether this all works")
        ];
      }
      {
        Services = [
          (service "Grafana" "grafana.png" "Graphs and alerts")
          (service "Authentik" "authentik.png" "Accounts")
          (service "Nextcloud" "nextcloud.png" "Files")
          (service "Forgejo" "forgejo.png" "Git")
          (service "Wiki" "bookstack.png" "BookStack")
          (service "Search" "searxng.png" "SearXNG")
          (service "Sussy Map" "mdi-map" "Map")
          (service "SimpleLogin" "simplelogin.png" "Email aliases")
          (service "SFTPGo" "sftpgo.png" "Files at home (home or Tailscale only)")
          (service "Frigate" "frigate.png" "Cameras (home or Tailscale only)")
        ];
      }
      {
        # These names only work at home or on Tailscale
        Hardware = [
          (link "amogusserver" "proxmox.png" "https://amogusserver.pve.sus.cx:8006" "Proxmox")
          (link "sussy2" "proxmox.png" "https://sussy2.pve.sus.cx:8006" "Proxmox")
          (link "mogus3" "proxmox.png" "https://mogus3.pve.sus.cx:8006" "Proxmox")
          (link "Switch" "mdi-switch" "https://sw1.infra.sus.cx" "OS6860-P48")
          (link "Router" "openwrt.png" "https://gw.infra.sus.cx" "OpenWrt")
          (link "Wi-Fi" "mdi-access-point" "https://wifi.infra.sus.cx:4343" "Aruba AP-515s")
        ];
      }
    ];

    bookmarks = [
      {
        Admin = [
          (bookmark "server-cfg" "CF" "https://github.com/alx-alexpark/server-cfg")
          (bookmark "Tailscale" "TS" "https://login.tailscale.com/admin/machines")
          (bookmark "Cloudflare" "CL" "https://dash.cloudflare.com")
          (bookmark "Hetzner" "HZ" "https://console.hetzner.com")
        ];
      }
      {
        # Only open at home or over Tailscale
        "pve.sus.cx" = [
          (device "AS" "Proxmox" ":8006" "amogusserver.pve.sus.cx")
          (device "S2" "Proxmox" ":8006" "sussy2.pve.sus.cx")
          (device "M3" "Proxmox" ":8006" "mogus3.pve.sus.cx")
        ];
      }
      {
        # The same, but in Cloudflare. ap1 and ap2 are there too, and open the Wi-Fi page.
        "infra.sus.cx" = [
          (device "SW" "Switch" "" "sw1.infra.sus.cx")
          (device "GW" "Router" "" "gw.infra.sus.cx")
          (device "WF" "Wi-Fi" ":4343" "wifi.infra.sus.cx")
        ];
      }
    ];
  };

  # Fixed uids, for modules/loopback-guard.nix
  users.users.homepage = {
    isSystemUser = true;
    group = "homepage";
    uid = 2005;
  };
  users.groups.homepage.gid = 2005;
  users.users.oauth2-proxy.uid = 2006;
  users.groups.oauth2-proxy.gid = 2006;

  loopbackGuard = {
    ports.${toString port} = [ "oauth2-proxy" ];
    confined = [
      "homepage"
      "oauth2-proxy"
    ];
  };

  services.oauth2-proxy = {
    enable = true;
    provider = "oidc";
    clientID = "dash";
    clientSecretFile = oidcSecret;
    # the trailing slash is part of Authentik's issuer
    oidcIssuerUrl = "https://auth.parkalex.dev/application/o/dash/";
    redirectURL = "https://${domain}/oauth2/callback";
    scope = "openid profile email";
    httpAddress = "unix:///run/oauth2-proxy/http.sock";
    upstream = [ "http://127.0.0.1:${toString port}/" ];
    # Authentik only signs in members of the group, so whoever gets here is allowed
    email.domains = [ "*" ];
    cookie = {
      name = "__Host-dash";
      secretFile = cookieSecret;
      # Someone taken out of the group stays in for up to this long
      expire = "12h0m0s";
    };
    extraConfig = {
      code-challenge-method = "S256";
      skip-provider-button = true;
      # Authentik doesn't mark addresses as verified; they aren't used for anything
      insecure-oidc-allow-unverified-email = true;
    };
  };

  systemd.services = {
    dash-cookie-secret = {
      description = "Generate the key that signs the dashboard's login cookies";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -eu
        umask 077
        install -d -m 700 "$(dirname ${cookieSecret})"
        if [ ! -s ${cookieSecret} ]; then
          # exactly 32 characters: oauth2-proxy takes the file as it is
          printf %s "$(${pkgs.openssl}/bin/openssl rand -hex 16)" > ${cookieSecret}
        fi
      '';
    };

    homepage-dashboard = {
      # it listens on every address unless told otherwise
      environment.HOSTNAME = "127.0.0.1";
      serviceConfig = {
        DynamicUser = lib.mkForce false;
        User = "homepage";
        Group = "homepage";
        IPAddressDeny = "any";
        IPAddressAllow = "localhost";
      };
    };

    oauth2-proxy = {
      requires = [
        "dash-oidc-secret.service"
        "dash-cookie-secret.service"
      ];
      after = [
        "dash-oidc-secret.service"
        "dash-cookie-secret.service"
      ];
      # It won't start while Authentik is unreachable, so keep trying
      startLimitIntervalSec = 0;
      # The module doesn't sandbox it at all
      serviceConfig = {
        RestartSec = "15s";
        RuntimeDirectory = "oauth2-proxy";
        RuntimeDirectoryMode = "0750";
        # lets the group, which is Caddy, use the socket
        UMask = "0007";
        # Authentik, through relay0 as everyone reaches it
        IPAddressDeny = "any";
        IPAddressAllow = [
          "localhost"
          relay.relay.endpoint
        ];
        CapabilityBoundingSet = "";
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        PrivateUsers = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProcSubset = "pid";
        ProtectSystem = "strict";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        RemoveIPC = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
      };
    };

    # not extraGroups: a changed unit restarts Caddy, which it needs to join
    caddy.serviceConfig.SupplementaryGroups = [ "oauth2-proxy" ];
  };

  services.caddy.virtualHosts.${domain}.extraConfig = ''
    header {
      ?Strict-Transport-Security "max-age=31536000"
      X-Frame-Options DENY
      Referrer-Policy same-origin
    }
    @camera {
      method GET
      path /camera
    }
    handle @camera {
      # Answers 401 instead of the picture to anyone not signed in here
      forward_auth unix//run/oauth2-proxy/http.sock {
        uri /oauth2/auth
      }
      rewrite * /live
      reverse_proxy ${config.cameraFeed.address} {
        header_up -Cookie
      }
    }
    # The theme's font, nothing private
    @fonts path /fonts/ComicMono.ttf /fonts/ComicMono-Bold.ttf
    handle @fonts {
      uri strip_prefix /fonts
      root ${pkgs.comic-mono}/share/fonts/truetype
      header Cache-Control "public, max-age=604800"
      file_server
    }
    handle {
      reverse_proxy unix//run/oauth2-proxy/http.sock
    }
  '';
}
