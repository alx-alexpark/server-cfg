# The camera's live picture for the dashboard, at https://dash.parkalex.dev/camera.
# internal0 sends it here (./push.nix), so this host never connects to the home
# network, and ./relay passes it to whoever is watching. Only the newest picture is
# kept, in memory. Watching takes the dashboard's own login: its Caddy site asks
# oauth2-proxy first (services/monitoring/homepage.nix).
{ lib, pkgs, ... }:
let
  link = import ./link.nix;
  port = 8083;
  relay = pkgs.buildGoModule {
    pname = "camera-relay";
    version = "1";
    src = ./relay;
    vendorHash = null;
    meta.mainProgram = "camera-relay";
  };
in
{
  imports = [ ../../modules/loopback-guard.nix ];

  options.cameraFeed.address = lib.mkOption {
    type = lib.types.str;
    readOnly = true;
    default = "127.0.0.1:${toString port}";
    description = "Where the relay listens. It has no login of its own.";
  };

  config = {
    users.users.camera-relay = {
      isSystemUser = true;
      group = "camera-relay";
      uid = 2009;
    };
    users.groups.camera-relay.gid = 2009;

    loopbackGuard = {
      ports.${toString port} = [ "caddy" ];
      confined = [ "camera-relay" ];
    };

    systemd.services.camera-relay = {
      description = "Pass the camera's live picture on to the dashboard";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = "${lib.getExe relay} 127.0.0.1:${toString port}";
        Restart = "always";
        RestartSec = "5s";
        User = "camera-relay";
        Group = "camera-relay";
        IPAddressDeny = "any";
        IPAddressAllow = "localhost";
        MemoryMax = "256M";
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
        RestrictAddressFamilies = [ "AF_INET" ];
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

    # Where internal0 sends it. Only its key gets past the TLS handshake, and then
    # only to this one path: it can send pictures, but not watch.
    services.caddy.virtualHosts = lib.mkIf (link.pushCert != null) {
      ${link.domain}.extraConfig = ''
        tls {
          client_auth {
            mode require_and_verify
            trust_pool file ${link.pushCert}
          }
        }
        @push {
          method POST
          path /push
        }
        handle @push {
          reverse_proxy 127.0.0.1:${toString port}
        }
        handle {
          respond 404
        }
      '';
    };
  };
}
