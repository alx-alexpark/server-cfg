{
  config,
  pkgs,
  utils,
  ...
}:
let
  dataDir = config.services.nextcloud.datadir + "/data";
  host = "10.67.20.101";
  port = 2022;
  key = "/var/lib/secrets/sftpgo_ed25519";
  mountUnit = "${utils.escapeSystemdPath dataDir}.mount";
in
{
  # A folder on the sftpgo VM (services/sftpgo) over SFTP with an SSH key, as
  # Nextcloud's data directory (services/nextcloud). No passwords: the client
  # refuses anything but the key, and only SFTPGo's pinned host key is trusted.
  # The key is root-only, so Nextcloud can use the mounted files but never log in
  # to SFTPGo, and SFTPGo's "nextcloud" user sees no one else's files.
  #
  # Proxmox's firewall blocks this host from every local address, so it needs an
  # exception, above that rule: out, TCP, to 10.67.20.101 port 2022.
  #
  # The files were on a Hetzner Storage Box until 2026-12-22.
  fileSystems.${dataDir} = {
    device = "nextcloud@${host}:/";
    fsType = "sshfs";
    options = [
      "port=${toString port}"
      "ssh_command=${pkgs.openssh}/bin/ssh"
      "IdentityFile=${key}"
      "IdentitiesOnly=yes"
      "PreferredAuthentications=publickey"
      "PasswordAuthentication=no"
      "KbdInteractiveAuthentication=no"
      "BatchMode=yes"
      # only the host key pinned in programs.ssh.knownHosts below
      "StrictHostKeyChecking=yes"
      "UserKnownHostsFile=/dev/null"
      "HostKeyAlgorithms=ssh-ed25519"
      "reconnect"
      "ServerAliveInterval=15"
      "ServerAliveCountMax=3"
      # everything on it belongs to the nextcloud user, and only to it
      "allow_other"
      "default_permissions"
      "uid=${toString config.users.users.nextcloud.uid}"
      "gid=${toString config.users.groups.nextcloud.gid}"
      "umask=077"
      "noexec"
      "nosuid"
      "nodev"
      # don't hold up boot if SFTPGo is unreachable; services needing it wait instead
      "_netdev"
      "nofail"
      "x-systemd.requires=sftpgo-ready.service"
      "x-systemd.after=sftpgo-ready.service"
    ];
  };

  # Slack hears if it isn't mounted (services/alerts)
  services.alerts.mounts = [ dataDir ];

  # /var/lib/sftpgo/id_ed25519.pub on the sftpgo VM
  programs.ssh.knownHosts.sftpgo = {
    hostNames = [ "[${host}]:${toString port}" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILqhL9FM5hmqRC/b7styCVM+NOSEqxnppypOS+khpbRp";
  };

  # Both machines can reboot in the same night, and SFTPGo doesn't start until
  # Authentik, which is on this host, is up. Systemd doesn't retry a failed
  # mount, so wait for SFTPGo first. The repo is public, so the key is generated
  # here once; its public half goes in services/sftpgo.
  systemd.services.sftpgo-ready = {
    description = "Wait for SFTPGo, which holds Nextcloud's files";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "15min";
    };
    script = ''
      if [ ! -f ${key} ]; then
        install -d -m 700 "$(dirname ${key})"
        ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C "${config.networking.hostName} nextcloud" -f ${key}
      fi
      until ${pkgs.netcat}/bin/nc -z -w 5 ${host} ${toString port}; do
        sleep 5
      done
    '';
  };

  # If SFTPGo was away for longer than that, or the mount died, bring Nextcloud
  # back once SFTPGo answers. To keep it stopped on purpose, stop
  # nextcloud-recover.timer first.
  systemd.services.nextcloud-recover = {
    description = "Remount Nextcloud's files and start it again after an SFTPGo outage";
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "5min";
    };
    path = [
      config.systemd.package
      pkgs.coreutils
      pkgs.netcat
    ];
    script = ''
      # still waiting at boot
      [ "$(systemctl show -p ActiveState --value sftpgo-ready)" != activating ] || exit 0
      # SFTPGo is down: nothing to do yet
      nc -z -w 5 ${host} ${toString port} || exit 0

      if ! systemctl -q is-active ${mountUnit} || ! timeout -k 5 20 stat ${dataDir}/.ncdata > /dev/null; then
        echo "Nextcloud's files aren't mounted; mounting them again"
        systemctl restart ${mountUnit}
      fi
      if ! systemctl -q is-active phpfpm-nextcloud; then
        echo "Starting Nextcloud"
        systemctl start nextcloud-setup phpfpm-nextcloud nextcloud-bootstrap
      fi
    '';
  };
  systemd.timers.nextcloud-recover = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitInactiveSec = "2min";
    };
  };
}
