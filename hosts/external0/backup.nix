# Nightly encrypted copy of what every service here would need on a new machine, to
# the same Hetzner Storage Box as the sftpgo VM's (services/sftpgo/backup.nix), in a
# repository of its own. It's the only way back here: the ZFS snapshots on the
# Proxmox node (sanoid) cover only the sftpgo VM's files.
#
# The Storage Box only sees encrypted data. The password is generated here once.
# Without it the backup can't be read, so there's a copy in 1Password (item
# y2spfqin6hmlmjm535bagi47vi). If it's ever generated again, update that too.
#
# The Storage Box needs this host's key once; its password, or a host that can
# already log in, installs it:
#   ssh -p23 u731385-sub6@u731385-sub6.your-storagebox.de install-ssh-key \
#     < /var/lib/secrets/storagebox_rsa.pub
#
# As root here:
#   restic-external0 snapshots
#   restic-external0 restore latest --target /root/restored
# The databases come back as files in /root/restored/var/lib/backup-dumps. With the
# service stopped and its database empty:
#   postgres.sql   sudo -u postgres psql -f -
#   forgejo.sql    docker exec -i forgejo-db-1 psql -U forgejo
#   authentik.sql  podman exec -i authentik-postgresql psql -U authentik (as authentik)
#   bookstack.sql  mariadb
#   grafana.db     goes back to /var/lib/grafana/data
#
# Left out: Nextcloud's files, which are on the sftpgo VM and in its backup; metrics
# history; and what gets rebuilt or only caches (container images, Redis, SearXNG,
# search indexes). Tailscale's login too, as a new machine gets its own.
{
  config,
  pkgs,
  ...
}:
let
  account = "u731385-sub6"; # only for backups
  host = "${account}.your-storagebox.de";
  key = "/var/lib/secrets/storagebox_rsa";
  password = "/var/lib/secrets/restic-password";
  # Always the same path, so restic can compare with the night before
  dumps = "/var/lib/backup-dumps";
  authentik = config.users.users.authentik;
in
{
  services.restic.backups.external0 = {
    repository = "sftp:${account}@${host}:restic-external0";
    extraOptions = [
      "sftp.command='${pkgs.openssh}/bin/ssh -p23 -i ${key} -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o ServerAliveInterval=30 ${account}@${host} -s sftp'"
    ];
    passwordFile = password;
    initialize = true;

    # Copies of a running database's files don't restore reliably, so each one is
    # dumped. Any dump failing fails the unit before restic starts, and the old
    # dumps are gone by then, so neither can pass for a good backup.
    # pg_dumpall takes every database in a server, so new ones are included.
    backupPrepareCommand = ''
      #!${pkgs.runtimeShell}
      set -euo pipefail
      umask 077
      rm -rf ${dumps}
      mkdir ${dumps}
      cd ${dumps}
      # Nextcloud and Sussy Map
      runuser -u postgres -- pg_dumpall > postgres.sql
      docker exec forgejo-db-1 pg_dumpall -U forgejo > forgejo.sql
      # rootless, so only its own user can reach the container
      (cd / && runuser -u ${authentik.name} -- \
        env HOME=${authentik.home} XDG_RUNTIME_DIR=/run/user/${toString authentik.uid} \
        podman exec authentik-postgresql pg_dumpall -U authentik) > authentik.sql
      mariadb-dump --single-transaction --routines --events --databases bookstack > bookstack.sql
      sqlite3 -bail -readonly ${config.services.grafana.settings.database.path} \
        ".timeout 10000" ".backup grafana.db"
    '';
    backupCleanupCommand = ''
      #!${pkgs.runtimeShell}
      rm -rf ${dumps}
    '';

    paths = [
      dumps
      "/var/lib/secrets"
      # which user owns which uid, since files are restored by number
      "/var/lib/nixos"
      # certificates, so a new machine doesn't run into Let's Encrypt's limits
      "/var/lib/caddy"
      "/var/lib/forgejo/data"
      "/var/lib/nextcloud"
      "${authentik.home}/secrets"
      "${authentik.home}/data"
      "/var/lib/bookstack"
      # the onion address's key
      "/var/lib/tor/onion"
      # Sussy Map, and what the alerts and update checker have already said
      "/var/lib/private"
    ];
    exclude = [
      "/var/lib/nextcloud/data"
      "/var/lib/forgejo/data/gitea/indexers"
      "/var/lib/forgejo/data/gitea/log"
      "/var/lib/forgejo/data/gitea/queues"
      "/var/lib/forgejo/data/gitea/repo-archive"
      "/var/lib/forgejo/data/gitea/sessions"
      "/var/lib/forgejo/data/gitea/tmp"
      "/var/lib/bookstack/cache"
      "/var/lib/bookstack/storage/framework"
      "/var/lib/bookstack/storage/logs"
    ];

    pruneOpts = [
      "--keep-daily 14"
      "--keep-weekly 8"
      "--keep-monthly 12"
    ];
    # Reads some of the backup back each night, so damage gets noticed
    checkOpts = [ "--read-data-subset=2%" ];
    timerConfig = {
      # after the sftpgo VM's, between two runs of github-mirror, and before the
      # auto-upgrade, which can reboot
      OnCalendar = "01:30";
      Persistent = true;
    };
  };

  systemd.services.restic-backups-external0 = {
    requires = [ "restic-secrets.service" ];
    after = [
      "restic-secrets.service"
      # a run missed while this was off starts at boot
      "postgresql.service"
      "mysql.service"
      "forgejo.service"
      "podman-authentik-postgresql.service"
      "grafana.service"
    ];
    path = [
      "/run/wrappers" # newuidmap, for rootless Podman
      pkgs.util-linux
      pkgs.sqlite
      config.services.postgresql.package
      config.services.mysql.package
      config.virtualisation.docker.package
      config.virtualisation.podman.package
    ];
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
