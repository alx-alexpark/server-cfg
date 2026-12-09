{
  config,
  lib,
  sussy-map,
  ...
}:
let
  domain = "map.sus.cx";
  # Turns on Caddy for the domain. When false the map is only reachable over an
  # SSH tunnel to its socket:
  #   ssh -L 3917:/run/sussy-map/http.sock root@<server>  then open http://localhost:3917
  public = true;
in
{
  # A Sussy Baka's Guide to Yale (github:alx-alexpark/sussy-map). The map runs
  # with no network access at all; Caddy reaches it through a Unix socket that
  # only the caddy group can use.
  #
  # A Next.js app; sign-in and sessions are Better Auth, in the same Postgres.
  # Sign-in is Yale CAS (through Google). Anyone at Yale can look; everyone who
  # signs in shows up in [people] as a viewer, and admins make them editors or
  # admins there. People make groups and share when they'll be in a building;
  # everyone in those groups gets an email.
  # /var/lib/secrets/sussy-map.env holds GOOGLE_CLIENT_ID=... (the OAuth client's
  # redirect URI is https://map.sus.cx/auth/google/callback), optionally
  # ADMIN_EMAILS=... (default a.x.park@yale.edu), SMTP_URL=... and
  # MAIL_FROM=... for email, and SUSSY_PASSPHRASE=... for https://map.sus.cx/sussylogin,
  # an anonymous view-only way in (unset, that page is a 404). No
  # GOOGLE_CLIENT_SECRET: the map has no network, so it can't trade a code for
  # tokens. After editing it, systemctl restart sussy-map.
  # sussy-map-google-keys downloads Google's public keys hourly and
  # sussy-map-send-mail sends queued email every minute; the map itself still
  # has no network.
  # Nicknames, notes, roles, groups and plans are in the local Postgres
  # (database "sussy-map", peer auth over /run/postgresql; the module turns it on).
  imports = [ sussy-map.nixosModules.default ];

  services.sussy-map.enable = true;
  services.sussy-map.url = "https://${domain}";

  services.caddy.virtualHosts = lib.mkIf public {
    ${domain}.extraConfig = ''
      reverse_proxy unix/${config.services.sussy-map.socket}
    '';
  };
}
