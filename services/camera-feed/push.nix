# Sends camera1's live picture to external0, for the dashboard (./default.nix). Only
# the low-resolution picture, a few times a second: no sound, recordings or controls.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  link = import ./link.nix;
  dir = "/var/lib/camera-push";
in
{
  imports = [ ../../modules/loopback-guard.nix ];

  users.users.camera-push = {
    isSystemUser = true;
    group = "camera-push";
    uid = 2008;
  };
  users.groups.camera-push.gid = 2008;

  loopbackGuard = {
    ports."8554" = [ "camera-push" ];
    confined = [ "camera-push" ];
  };

  networking.hosts.${link.address} = [ link.domain ];

  systemd.services = {
    camera-push-key = {
      description = "Make the key this host sends the camera's picture with";
      path = [ pkgs.openssl ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -eu
        umask 077
        mkdir -p ${dir}
        cd ${dir}
        if [ ! -s cert.pem ]; then
          openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes \
            -days 3650 -subj /CN=${config.networking.hostName} \
            -addext extendedKeyUsage=clientAuth \
            -keyout key.pem -out cert.pem.new
          mv cert.pem.new cert.pem
        fi
      '';
    };

    camera-push = {
      description = "Send the camera's live picture to the dashboard";
      wantedBy = [ "multi-user.target" ];
      requires = [ "camera-push-key.service" ];
      after = [
        "camera-push-key.service"
        "go2rtc.service"
        "network-online.target"
      ];
      wants = [ "network-online.target" ];
      # The camera or external0 can be away for a while
      startLimitIntervalSec = 0;
      serviceConfig = {
        ExecStart = lib.concatStringsSep " " [
          "${pkgs.ffmpeg-headless}/bin/ffmpeg -nostdin -hide_banner -loglevel warning"
          "-rtsp_transport tcp -timeout 15000000 -i rtsp://127.0.0.1:8554/camera1_sub"
          "-an -vf fps=5,scale=-2:480 -c:v mjpeg -q:v 6"
          "-f mpjpeg -method POST -rw_timeout 15000000"
          "-tls_verify 1 -ca_file /etc/ssl/certs/ca-certificates.crt"
          "-cert_file %d/cert.pem -key_file %d/key.pem"
          "https://${link.domain}/push"
        ];
        Restart = "always";
        RestartSec = "10s";
        User = "camera-push";
        Group = "camera-push";
        LoadCredential = [
          "cert.pem:${dir}/cert.pem"
          "key.pem:${dir}/key.pem"
        ];
        IPAddressDeny = "any";
        IPAddressAllow = [
          "localhost"
          link.address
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
        ProtectSystem = "strict";
        LockPersonality = true;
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
        UMask = "0077";
      };
    };
  };
}
