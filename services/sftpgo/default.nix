# SFTPGo: files over SFTP on port 2022 (22 is the server's own SSH) and in the
# browser at https://bighdd.sus.cx. Files are in /srv/sftpgo, one folder per user,
# which the host has to mount; accounts and host keys are in /var/lib/sftpgo.
#
# In the browser people sign in with Authentik: members of its "sftpgo" group get
# an account at their first login (services/authentik/blueprints/sftpgo.yaml).
# SFTP itself can't use Authentik, so they add an SSH key under their profile in
# the web client. That key keeps working after they leave the group: to shut
# someone out, disable them in SFTPGo too.
#
# Before the first deploy, Authentik has to be running with that blueprint, and
# its client secret has to be here. As root, copy the line that
#   cat /var/lib/secrets/sftpgo-oidc-secret
# prints on Authentik's server, then on this one:
#   install -D -m 600 /dev/stdin /var/lib/secrets/sftpgo-oidc-secret
# paste it, press Enter, then Ctrl-D, and `systemctl restart sftpgo`.
#
# Right after that, open https://bighdd.sus.cx/web/admin and create the admin
# account: until then, whoever gets there first can. Give it your Authentik
# username, so you can sign in to it with Authentik as well. Its password still
# works when Authentik is down.
#
# The name only resolves through modules/ts-router/dns.nix, and its certificate
# comes from modules/acme-dns, which has its own one-time setup.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  filesDir = "/srv/sftpgo";
  user = config.services.sftpgo.user;
  # Fixed, because the files outlive this VM: they're stored with this number
  uid = 2004;
  domain = "bighdd.sus.cx";
  webPort = 8080;

  # Loaded at every start, over anything changed by hand in these. Other accounts
  # aren't touched.
  accounts = (pkgs.formats.json { }).generate "sftpgo-accounts.json" {
    version = 17;
    # Nextcloud's data directory (services/nextcloud/sftpgo.nix): SFTP only, with
    # external0's key, from external0's address
    users = [
      {
        username = "nextcloud";
        status = 1;
        home_dir = "${filesDir}/nextcloud";
        permissions."/" = [ "*" ];
        public_keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMc8gpDr54DWYupxXR2ixAPUMKsqxL2CIJihURhn6NV0 external0 nextcloud"
        ];
        filters = {
          allowed_ip = [ "10.67.20.100/32" ];
          # also keeps out an Authentik account that happens to be called nextcloud
          denied_protocols = [
            "FTP"
            "DAV"
            "HTTP"
          ];
        };
      }
    ];
    # Makes the account at someone's first Authentik login. Mode 1 leaves accounts
    # that already exist alone. It covers user logins only, so Authentik never
    # makes anyone an admin.
    event_actions = [
      {
        name = "authentik-account";
        type = 13; # Identity Provider account check
        options.idp_config = {
          mode = 1;
          template_user = builtins.toJSON {
            username = "{{.Name}}";
            status = 1;
            permissions."/" = [ "*" ];
          };
        };
      }
    ];
    event_rules = [
      {
        name = "authentik-login";
        status = 1;
        trigger = 7; # Identity Provider login
        conditions.idp_login_event = 1; # users, not admins
        actions = [
          {
            name = "authentik-account";
            order = 1;
            relation_options.execute_sync = true;
          }
        ];
      }
    ];
  };
in
{
  imports = [ ./backup.nix ];

  # The web UI's theme isn't free software, so nixpkgs marks all of SFTPGo unfree
  nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "sftpgo";

  services.sftpgo = {
    enable = true;
    loadDataFile = accounts;
    # The default, 1, ignores changes here to what was already loaded once
    extraArgs = [
      "--loaddata-mode"
      "0"
    ];
    settings = {
      sftpd.bindings = [
        {
          address = "";
          port = 2022;
        }
      ];
      httpd.bindings = [
        {
          address = "127.0.0.1";
          port = webPort;
          # Caddy is in front: log the real client's address, not Caddy's
          proxy_allowed = [ "127.0.0.1" ];
          client_ip_proxy_header = "X-Forwarded-For";
          oidc = {
            client_id = "sftpgo";
            client_secret_file = "/run/credentials/sftpgo.service/oidc-secret";
            # the trailing slash is part of Authentik's issuer
            config_url = "https://auth.parkalex.dev/application/o/sftpgo/";
            redirect_base_url = "https://${domain}";
            username_field = "preferred_username";
            scopes = [
              "openid"
              "profile"
              "email"
            ];
            # Which login page was used decides between admin and user, so one
            # person can be both; an admin has to exist in SFTPGo already
            implicit_roles = true;
          };
        }
      ];
      # New users get a folder here unless they're given another one
      data_provider.users_base_dir = filesDir;
    };
    extraReadWriteDirs = [ filesDir ];
  };

  users.users.${user}.uid = uid;
  users.groups.${config.services.sftpgo.group}.gid = uid;

  systemd.services.sftpgo = {
    # Without the files mounted, it would put new ones on the system disk
    unitConfig.RequiresMountsFor = [ filesDir ];
    # It won't start while Authentik is unreachable, so keep trying
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    startLimitIntervalSec = 0;
    serviceConfig = {
      # A new share belongs to root. "+" runs this as root.
      ExecStartPre = "+${pkgs.coreutils}/bin/install -d -m 700 -o ${user} -g ${config.services.sftpgo.group} ${filesDir}";
      Restart = "on-failure";
      RestartSec = "15s";
      LoadCredential = "oidc-secret:/var/lib/secrets/sftpgo-oidc-secret";
    };
  };
  services.alerts.mounts = [ filesDir ];

  networking.firewall.allowedTCPPorts = [ 2022 ];

  privateCerts = [ domain ];
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    header ?Strict-Transport-Security "max-age=31536000"
    reverse_proxy 127.0.0.1:${toString webPort}
  '';
}
