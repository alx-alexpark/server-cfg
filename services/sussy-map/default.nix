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
  # Sign-in is Yale CAS (through Google). Anyone at Yale can look; everyone who
  # signs in shows up in [people] as a viewer, and admins make them editors or
  # admins there. The list is /var/lib/private/sussy-map/users.json.
  # /var/lib/secrets/sussy-map.env holds GOOGLE_CLIENT_ID=... (the OAuth client's
  # redirect URI is https://map.sus.cx/auth/google/callback) and optionally
  # ADMIN_EMAILS=... (default a.x.park@yale.edu); after editing it,
  # systemctl restart sussy-map. sussy-map-google-keys downloads Google's public
  # keys hourly; the map itself still has no network.
  # Nicknames and notes are in /var/lib/private/sussy-map/edits.json.
  imports = [ sussy-map.nixosModules.default ];

  services.sussy-map.enable = true;
  services.sussy-map.url = "https://${domain}";

  services.caddy.virtualHosts = lib.mkIf public {
    ${domain}.extraConfig = ''
      reverse_proxy unix/${config.services.sussy-map.socket}
    '';
  };
}
