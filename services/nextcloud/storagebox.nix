{ config, pkgs, ... }:
let
  storageBoxKey = "/var/lib/secrets/storagebox_ed25519";
in
{
  # Hetzner Storage Box sub-account over SFTP with an SSH key, as Nextcloud's data
  # directory (services/nextcloud). No passwords: the client refuses anything but
  # the key, and only Hetzner's pinned host key is trusted. The key is root-only,
  # so Nextcloud can use the mounted files but never the Storage Box account
  # itself, and only the box's `nextcloud` folder is mounted, so the account's
  # .ssh/authorized_keys stays out of reach. One-time setup for a new box, as
  # root on the server:
  #   cat /var/lib/secrets/storagebox_ed25519.pub \
  #     | ssh -p23 u731385-sub2@u731385-sub2.your-storagebox.de install-ssh-key
  #   echo 'mkdir nextcloud' | sftp -P23 -i /var/lib/secrets/storagebox_ed25519 \
  #     u731385-sub2@u731385-sub2.your-storagebox.de
  #   systemctl restart var-lib-nextcloud-data.mount && systemctl start nextcloud-setup
  # install-ssh-key asks for the sub-account password once; reset it to a long
  # random one afterwards and don't keep it (Hetzner can't turn passwords off).
  fileSystems.${config.services.nextcloud.datadir + "/data"} = {
    device = "u731385-sub2@u731385-sub2.your-storagebox.de:nextcloud";
    fsType = "sshfs";
    options = [
      "port=23"
      "ssh_command=${pkgs.openssh}/bin/ssh"
      "IdentityFile=${storageBoxKey}"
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
      # don't hold up boot if the box is unreachable; services needing it wait instead
      "_netdev"
      "nofail"
      "x-systemd.after=network-online.target"
      "x-systemd.wants=network-online.target"
      "x-systemd.requires=storagebox-key.service"
      "x-systemd.after=storagebox-key.service"
    ];
  };

  # Slack hears if the Storage Box isn't mounted (services/alerts)
  services.alerts.mounts = [ (config.services.nextcloud.datadir + "/data") ];

  # Hetzner's published Storage Box host key (SHA256:XqONwb1S0zuj5A1CDxpOSuD2hnAArV1A3wKY7Z3sdgM)
  programs.ssh.knownHosts.storagebox = {
    hostNames = [ "[u731385-sub2.your-storagebox.de]:23" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIICf9svRenC/PLKIL9nk6K/pxQgoiFC41wTNvoIncOxs";
  };

  # The repo is public, so the key is generated on the server once
  systemd.services.storagebox-key = {
    description = "Generate the Storage Box SSH key";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      if [ ! -f ${storageBoxKey} ]; then
        install -d -m 700 "$(dirname ${storageBoxKey})"
        ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C "${config.networking.hostName} storagebox" -f ${storageBoxKey}
      fi
    '';
  };
}
