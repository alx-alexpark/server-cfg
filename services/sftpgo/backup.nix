# Nightly encrypted copy of everyone's files, Nextcloud's included, to a Hetzner
# Storage Box, for when the pool is lost. For a deleted file, the ZFS snapshots on
# the Proxmox node (sanoid) are quicker.
#
# The Storage Box only sees encrypted data. The password is generated here once.
# Without it the backup can't be read, so there's a copy in 1Password (item
# esotge6seftz6vzxabnvhra5fq). If it's ever generated again, update that too.
#
# The sub-account needs "External reachability" on in Hetzner's console, and
# this host's key, which its password installs once:
#   ssh -p23 u731385-sub6@u731385-sub6.your-storagebox.de install-ssh-key \
#     < /var/lib/secrets/storagebox_rsa.pub
#
# As root here:
#   restic-files snapshots
#   restic-files restore latest --target /srv/sftpgo/restored --include /srv/sftpgo/alex
{ config, pkgs, ... }:
let
  account = "u731385-sub6"; # only for backups
  host = "${account}.your-storagebox.de";
  key = "/var/lib/secrets/storagebox_rsa";
  password = "/var/lib/secrets/restic-password";
  filesDir = "/srv/sftpgo";
in
{
  services.restic.backups.files = {
    repository = "sftp:${account}@${host}:restic-sftpgo";
    extraOptions = [
      "sftp.command='${pkgs.openssh}/bin/ssh -p23 -i ${key} -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o ServerAliveInterval=30 ${account}@${host} -s sftp'"
    ];
    passwordFile = password;
    initialize = true;
    paths = [
      filesDir
      # accounts, and the host keys clients have pinned
      "/var/lib/sftpgo"
    ];
    pruneOpts = [
      "--keep-daily 14"
      "--keep-weekly 8"
      "--keep-monthly 12"
    ];
    # Reads some of the backup back each night, so damage gets noticed
    checkOpts = [ "--read-data-subset=2%" ];
    timerConfig = {
      # before the auto-upgrade, which can reboot
      OnCalendar = "01:00";
      Persistent = true;
    };
  };

  systemd.services.restic-backups-files = {
    # Never back up the empty mountpoint if the share is missing
    unitConfig.RequiresMountsFor = [ filesDir ];
    requires = [ "restic-secrets.service" ];
    after = [ "restic-secrets.service" ];
  };

  # The repo is public, so these are generated here once
  systemd.services.restic-secrets = {
    description = "Generate the backup password and the Storage Box SSH key";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      UMask = "0077";
    };
    script = ''
      install -d -m 700 /var/lib/secrets
      if [ ! -s ${password} ]; then
        ${pkgs.openssl}/bin/openssl rand -base64 33 > ${password}
      fi
      if [ ! -f ${key} ]; then
        ${pkgs.openssh}/bin/ssh-keygen -q -t rsa -b 4096 -N "" -C "${config.networking.hostName} backup" -f ${key}
      fi
    '';
  };

  # Hetzner's published Storage Box host key (SHA256:XqONwb1S0zuj5A1CDxpOSuD2hnAArV1A3wKY7Z3sdgM)
  programs.ssh.knownHosts.storagebox = {
    hostNames = [ "[${host}]:23" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIICf9svRenC/PLKIL9nk6K/pxQgoiFC41wTNvoIncOxs";
  };
}
