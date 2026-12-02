{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.services.alerts;

  # The same Slack webhook as services/update-checker. The repo is public, so it
  # lives only on each server. As root:
  #   install -m 600 /dev/stdin /var/lib/secrets/slack-webhook
  # then paste the URL, press Enter, then Ctrl-D.
  webhookFile = "/var/lib/secrets/slack-webhook";

  alerts = pkgs.writeShellApplication {
    name = "alerts";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.gawk
      pkgs.jq
      config.systemd.package
    ];
    text = builtins.readFile ./alerts.sh;
  };

  # Both services run unprivileged and sandboxed; the webhook is the only
  # secret they see, handed over by systemd and readable only by that run
  sandbox = {
    LoadCredential = "slack-webhook:${webhookFile}";
    DynamicUser = true;
    PrivateTmp = true;
    PrivateDevices = true;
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
    # AF_UNIX for systemctl's D-Bus calls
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
  };

  upgradeNotify = pkgs.writeShellApplication {
    name = "upgrade-notify";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
    ];
    text = builtins.readFile ./upgrade-notify.sh;
  };

  mountUnits = map (path: "${utils.escapeSystemdPath path}.mount") cfg.mounts;
in
{
  options.services.alerts.mounts = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Mount points that should always be mounted; Slack hears when one isn't.";
  };

  config = {
    # Every 5 minutes: failed units (nixos-upgrade, backups, services), full
    # disks and missing mounts go to Slack, once when they start and once when
    # they clear (alerts.sh)
    systemd.services.alerts = {
      description = "Tell Slack about failed units, full disks and missing mounts";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      # skipped, not failed, until the webhook is put in place
      unitConfig.ConditionPathExists = webhookFile;
      environment.SELF_UNIT = "alerts.service";
      serviceConfig = sandbox // {
        Type = "oneshot";
        ExecStart = "${lib.getExe alerts} ${config.networking.hostName} ${lib.escapeShellArgs mountUnits}";
        StateDirectory = "alerts";
      };
    };

    # After every successful nightly upgrade (modules/auto-upgrade.nix): what
    # changed and whether it's rebooting (upgrade-notify.sh)
    systemd.services.nixos-upgrade.onSuccess = lib.mkIf config.system.autoUpgrade.enable [
      "upgrade-notify.service"
    ];
    systemd.services.upgrade-notify = {
      description = "Tell Slack what the nightly upgrade did";
      unitConfig.ConditionPathExists = webhookFile;
      serviceConfig = sandbox // {
        Type = "oneshot";
        ExecStart = "${lib.getExe upgradeNotify} ${config.networking.hostName}";
        StateDirectory = "upgrade-notify";
      };
    };

    systemd.timers.alerts = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "*:0/5";
    };
  };
}
