{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.services.alerts;
  host = config.networking.hostName;

  # The same Slack webhook as services/update-checker. The repo is public, so it
  # lives only on each server. As root:
  #   install -m 600 /dev/stdin /var/lib/secrets/slack-webhook
  # then paste the URL, press Enter, then Ctrl-D. Until it's there, every unit
  # here is skipped rather than failed.
  webhookFile = "/var/lib/secrets/slack-webhook";

  # nixos-upgrade's ExecStartPre saves the system profile here, so alerts-upgrade
  # can say what changed
  beforeFile = "/run/alerts-upgrade/before";

  script =
    name: extraInputs:
    pkgs.writeShellApplication {
      name = "alerts-${name}";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        pkgs.gawk
        pkgs.jq
        config.systemd.package
      ]
      ++ extraInputs;
      text = builtins.readFile ./slack.sh + builtins.readFile ./${name}.sh;
    };

  mountUnits = map (path: "${utils.escapeSystemdPath path}.mount") cfg.mounts;

  # Runs as a throwaway user that gets the webhook from systemd and can read the
  # journal, and nothing else
  unit = description: env: args: {
    inherit description;
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig.ConditionPathExists = webhookFile;
    environment = {
      HOST = host;
    }
    // env;
    serviceConfig = {
      Type = "oneshot";
      LoadCredential = "slack-webhook:${webhookFile}";
      DynamicUser = true;
      SupplementaryGroups = [ "systemd-journal" ];
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectClock = true;
      ProtectControlGroups = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      CapabilityBoundingSet = "";
      NoNewPrivileges = true;
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      RestrictNamespaces = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      # AF_UNIX for systemctl's D-Bus calls and Tailscale's socket
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_UNIX"
      ];
      SystemCallArchitectures = "native";
      SystemCallFilter = [
        "@system-service"
        "~@privileged"
      ];
      UMask = "0077";
    }
    // args;
  };
in
{
  options.services.alerts = {
    mounts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Mount points that should always be mounted; Slack hears when one isn't.";
    };
    staleDays = lib.mkOption {
      type = lib.types.int;
      default = 5;
      description = "Slack hears when the installed nixpkgs is this many days old.";
    };
  };

  config = {
    systemd.services = {
      # Each auto-update, success or not, with the version it moved to
      nixos-upgrade = lib.mkIf config.system.autoUpgrade.enable {
        onSuccess = [ "alerts-upgrade-success.service" ];
        onFailure = [ "alerts-upgrade-failure.service" ];
        serviceConfig.ExecStartPre = pkgs.writeShellScript "alerts-upgrade-before" ''
          ${pkgs.coreutils}/bin/install -d -m 755 ${dirOf beforeFile}
          ${pkgs.coreutils}/bin/readlink -f /nix/var/nix/profiles/system > ${beforeFile}
        '';
      };

      alerts-upgrade-success = unit "Tell Slack the auto-update worked" { BEFORE_FILE = beforeFile; } {
        ExecStart = "${lib.getExe (script "upgrade" [ ])} success";
      };
      alerts-upgrade-failure = unit "Tell Slack the auto-update failed" { BEFORE_FILE = beforeFile; } {
        ExecStart = "${lib.getExe (script "upgrade" [ ])} failure";
      };

      # On every boot: up again, after how long, and whether it crashed
      alerts-boot = unit "Tell Slack this host booted" { } {
        ExecStart = lib.getExe (script "boot" [ ]);
        # the network can be up before DNS works
        Restart = "on-failure";
        RestartSec = "30s";
      }
      // {
        wantedBy = [ "multi-user.target" ];
      };

      # Every 5 minutes: failed units, full disks, missing mounts, Tailscale and
      # stale updates, once when they start and once when they clear
      alerts =
        unit "Tell Slack about failed units, full disks and other problems"
          {
            # these say for themselves when they fail
            EXCLUDE_UNITS = "alerts.service nixos-upgrade.service";
            CHECK_TAILSCALE = if config.services.tailscale.enable then "1" else "0";
            STALE_DAYS = toString cfg.staleDays;
          }
          {
            ExecStart = "${lib.getExe (script "poll" [ config.services.tailscale.package ])} ${lib.escapeShellArgs mountUnits}";
            StateDirectory = "alerts";
          };
    };

    systemd.timers.alerts = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "*:0/5";
    };
  };
}
