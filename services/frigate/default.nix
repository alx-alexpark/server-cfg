# Frigate: records the cameras and detects people and things in them, at
# https://frigate.sus.cx.
#
#   Caddy -> oauth2-proxy (Authentik) -> nginx -> Frigate and go2rtc -> cameras
#
# Only members of Authentik's "frigate" and "frigate-admin" groups get in
# (services/authentik/blueprints/frigate.yaml). oauth2-proxy tells Frigate who it is
# and which role they have, so Frigate's own accounts are off. That makes everything
# behind oauth2-proxy trust whoever connects, and port 5000 makes them an admin, so
# they only listen on loopback and modules/loopback-guard.nix picks who can use them.
#
# Once, as root here:
# 1. The camera password. The repo is public, so it's only on this server:
#      install -D -m 600 /dev/stdin /var/lib/secrets/frigate.env
#    then type FRIGATE_RTSP_PASSWORD=<password>, Enter, Ctrl-D.
# 2. The client secret, which is what
#      cat /var/lib/secrets/frigate-oidc-secret
#    prints on Authentik's server:
#      install -D -m 600 /dev/stdin /var/lib/secrets/frigate-oidc-secret
#    then paste it and press Ctrl-D twice, without Enter: oauth2-proxy takes the file
#    as it is.
# 3. systemctl restart go2rtc frigate oauth2-proxy
# The name's certificate has its own one-time setup, in modules/acme-dns/client.nix,
# and OpenWrt has to let this host reach the cameras' port 554.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  domain = "frigate.sus.cx";
  relay = import ../../modules/relay/link.nix;
  webPort = 8971;
  recordings = "/var/lib/frigate/recordings";

  cameraSecrets = "/var/lib/secrets/frigate.env";
  oidcSecret = "/var/lib/secrets/frigate-oidc-secret";
  cookieSecret = "/var/lib/secrets/frigate-cookie-secret";

  # go2rtc fills the password in from its environment
  camera =
    address: subtype:
    "rtsp://admin:\${FRIGATE_RTSP_PASSWORD}@${address}:554/cam/realmonitor?channel=1&subtype=${toString subtype}";
  restream = name: "rtsp://127.0.0.1:8554/${name}";
in
{
  imports = [ ../../modules/loopback-guard.nix ];

  # Frigate and the live view both read from here, so each camera is only asked once
  services.go2rtc = {
    enable = true;
    settings = {
      api.listen = "127.0.0.1:1984";
      rtsp.listen = "127.0.0.1:8554";
      # Live view goes through the web server instead, so no port has to be open
      webrtc.listen = "";
      streams = {
        camera1 = [ (camera "10.67.70.50" 0) ];
        camera1_sub = [ (camera "10.67.70.50" 1) ];
      };
    };
  };

  services.frigate = {
    enable = true;
    hostname = domain;
    settings = {
      mqtt.enabled = false;

      # oauth2-proxy has already checked who it is
      auth.enabled = false;
      proxy = {
        header_map = {
          user = "x-forwarded-preferred-username";
          # "admin" or "viewer", from the frigate_role claim
          role = "x-forwarded-groups";
        };
        default_role = "viewer";
        logout_url = "https://${domain}/oauth2/sign_out";
      };

      # Only the names matter here: they tell the live view what go2rtc has
      go2rtc.streams = lib.mapAttrs (name: _: [ (restream name) ]) config.services.go2rtc.settings.streams;

      cameras.camera1 = {
        ffmpeg.inputs = [
          {
            path = restream "camera1";
            input_args = "preset-rtsp-restream";
            roles = [ "record" ];
          }
          {
            path = restream "camera1_sub";
            input_args = "preset-rtsp-restream";
            roles = [ "detect" ];
          }
        ];
        detect.enabled = true;
        record.enabled = true;
      };
    };
  };

  # Caddy has the public ports. The module adds 127.0.0.1:5000 itself.
  services.nginx.virtualHosts.${domain}.listen = [
    {
      addr = "127.0.0.1";
      port = webPort;
    }
  ];

  # Fixed uids, for modules/loopback-guard.nix
  users.users.frigate.uid = 2007;
  users.groups.frigate.gid = 2007;
  users.users.oauth2-proxy.uid = 2006;
  users.groups.oauth2-proxy.gid = 2006;

  loopbackGuard = {
    ports = {
      ${toString webPort} = [ "oauth2-proxy" ];
      # No login on any of these
      "5000" = [ "frigate" ];
      "5001" = [
        "nginx"
        "frigate"
      ];
      "5002" = [ "nginx" ];
      "8082" = [ "nginx" ];
      "1984" = [
        "nginx"
        "frigate"
      ];
      "8554" = [ "frigate" ];
    };
    confined = [ "oauth2-proxy" ];
  };

  services.oauth2-proxy = {
    enable = true;
    provider = "oidc";
    clientID = "frigate";
    clientSecretFile = oidcSecret;
    # the trailing slash is part of Authentik's issuer
    oidcIssuerUrl = "https://auth.parkalex.dev/application/o/frigate/";
    redirectURL = "https://${domain}/oauth2/callback";
    scope = "openid profile email frigate";
    httpAddress = "unix:///run/oauth2-proxy/http.sock";
    upstream = [ "http://127.0.0.1:${toString webPort}/" ];
    # Authentik only signs in members of the groups, so whoever gets here is allowed
    email.domains = [ "*" ];
    cookie = {
      name = "__Host-frigate";
      secretFile = cookieSecret;
      # Someone taken out of the groups stays in for up to this long
      expire = "12h0m0s";
    };
    extraConfig = {
      code-challenge-method = "S256";
      skip-provider-button = true;
      # Sent on as X-Forwarded-Groups; whatever a browser puts there is dropped
      oidc-groups-claim = "frigate_role";
      # Authentik doesn't mark addresses as verified; they aren't used for anything
      insecure-oidc-allow-unverified-email = true;
    };
  };

  systemd.services = {
    go2rtc = {
      unitConfig.ConditionPathExists = cameraSecrets;
      serviceConfig.EnvironmentFile = cameraSecrets;
    };

    frigate = {
      # Without the disk mounted, it would fill the system disk
      unitConfig.RequiresMountsFor = [ recordings ];
      # A new disk belongs to root. "+" runs this as root.
      serviceConfig.ExecStartPre = lib.mkBefore [
        "+${pkgs.coreutils}/bin/install -d -m 750 -o frigate -g frigate ${recordings}"
      ];
    };

    frigate-cookie-secret = {
      description = "Generate the key that signs Frigate's login cookies";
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

    oauth2-proxy = {
      requires = [ "frigate-cookie-secret.service" ];
      after = [ "frigate-cookie-secret.service" ];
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
  services.alerts.mounts = [ recordings ];

  privateCerts = [ domain ];
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    header {
      ?Strict-Transport-Security "max-age=31536000"
      X-Frame-Options DENY
      Referrer-Policy same-origin
    }
    reverse_proxy unix//run/oauth2-proxy/http.sock
  '';
}
