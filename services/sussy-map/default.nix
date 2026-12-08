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
  # only the caddy group can use. The shared password is generated on the
  # server the first time; to see or change it:
  #   cat /var/lib/secrets/sussy-map.env
  #   edit MAP_PASSWORD there, then systemctl restart sussy-map
  # Nicknames and notes are in /var/lib/private/sussy-map/edits.json.
  imports = [ sussy-map.nixosModules.default ];

  services.sussy-map.enable = true;

  services.caddy.virtualHosts = lib.mkIf public {
    ${domain}.extraConfig = ''
      reverse_proxy unix/${config.services.sussy-map.socket}
    '';
  };
}
