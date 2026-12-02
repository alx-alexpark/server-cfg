{
  config,
  lib,
  pkgs,
  ...
}:
let
  # A Storage Box sub-account of its own, so neither it nor Nextcloud's
  # (u731385-sub2, hosts/amogus6) can touch the other's files. Make it in the
  # Hetzner console with SSH and only its own folder, then put its name here.
  account = "u731385-sub3";
  host = "${account}.your-storagebox.de";

  secretsDir = "/var/lib/secrets";
  key = "${secretsDir}/backup_ed25519";
  # Without this password the backups can't be read. It is made on the server,
  # since the repo is public: copy it into 1Password right after the first
  # deploy, or losing the server loses the backups with it.
  #   sudo cat /var/lib/secrets/restic-password
  passwordFile = "${secretsDir}/restic-password";

  dumps = "/var/backup/dumps";

  docker = "${config.virtualisation.docker.package}/bin/docker";
  podman = "${config.virtualisation.podman.package}/bin/podman";
  runuser = "${pkgs.util-linux}/bin/runuser";
  authentik = config.users.users.authentik;

  ssh = lib.concatStringsSep " " [
    "${pkgs.openssh}/bin/ssh"
    "${account}@${host}"
    "-p 23"
    "-i ${key}"
    "-o IdentitiesOnly=yes"
    "-o PreferredAuthentications=publickey"
    "-o BatchMode=yes"
    # only Hetzner's host key, pinned in hosts/amogus6 (programs.ssh.knownHosts)
    "-o StrictHostKeyChecking=yes"
    "-s sftp"
  ];
in
{
  # One-time setup, as root on the server, after the first deploy:
  #   cat /var/lib/secrets/backup_ed25519.pub \
  #     | ssh -p23 u731385-sub3@u731385-sub3.your-storagebox.de install-ssh-key
  #   systemctl start restic-backups-storagebox
  # install-ssh-key asks for the sub-account password once; reset it to a long
  # random one afterwards and don't keep it. Then save the restic password (above).
  #
  # Restore, as root: restic-storagebox snapshots, then
  #   restic-storagebox restore latest --target /tmp/restore
  # Database dumps are in var/backup/dumps; load each with pg_restore.
  systemd.services.backup-secrets = {
    description = "Generate the backup SSH key and restic password";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      umask 077
      install -d -m 700 ${secretsDir}
      if [ ! -f ${key} ]; then
        ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C "${config.networking.hostName} backup" -f ${key}
      fi
      if [ ! -s ${passwordFile} ]; then
        ${pkgs.openssl}/bin/openssl rand -base64 32 > ${passwordFile}
      fi
    '';
  };

  services.restic.backups.storagebox = {
    repository = "sftp:${account}@${host}:restic";
    extraOptions = [ "sftp.command='${ssh}'" ];
    inherit passwordFile;
    initialize = true;

    # What can't be rebuilt from this repo. Postgres goes in as dumps, not
    # its live data directories. Nextcloud's files are already on the Storage
    # Box (turn on its snapshots in the Hetzner console for those).
    paths = [
      dumps
      # generated secrets: OIDC client secrets, Storage Box keys, the webhook
      secretsDir
      # repos, LFS, avatars, app.ini
      "/var/lib/forgejo/data"
      # DKIM and JWT keys, PGP keys, uploads
      "/var/lib/simplelogin/keys"
      "/var/lib/simplelogin/pgp"
      "/var/lib/simplelogin/upload"
      "/var/lib/authentik/data"
      "/var/lib/authentik/secrets"
      "/var/lib/nextcloud/config"
      "/var/lib/postfix-tls"
    ];

    # Dumps first; if any fails the backup fails (and Slack hears, with services/alerts)
    backupPrepareCommand = ''
      #!${pkgs.bash}/bin/bash
      set -euo pipefail
      umask 077
      install -d -m 700 ${dumps}
      ${runuser} -u postgres -- ${config.services.postgresql.package}/bin/pg_dump -Fc nextcloud \
        > ${dumps}/nextcloud.dump
      ${docker} exec forgejo-db-1 pg_dump -U forgejo -Fc forgejo > ${dumps}/forgejo.dump
      ${docker} exec simplelogin-db-1 pg_dump -U simplelogin -Fc simplelogin > ${dumps}/simplelogin.dump
      (cd / && ${runuser} -u authentik -- env HOME=${authentik.home} XDG_RUNTIME_DIR=/run/user/${toString authentik.uid} \
        ${podman} exec authentik-postgresql pg_dump -U authentik -Fc authentik) > ${dumps}/authentik.dump
    '';

    # Before the 03:00 upgrade-and-reboot window
    timerConfig = {
      OnCalendar = "01:30";
      Persistent = true;
      RandomizedDelaySec = "15min";
    };

    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 5"
      "--keep-monthly 12"
    ];
  };

  systemd.services.restic-backups-storagebox = {
    requires = [ "backup-secrets.service" ];
    after = [ "backup-secrets.service" ];
  };
}
