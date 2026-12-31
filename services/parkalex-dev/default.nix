# parkalex.dev as a Tor onion service. The normal site is on Vercel; this is a copy
# built here from the same repo. Tor only dials out, so nothing is opened or forwarded,
# and it doesn't go through relay0.
#
# The address and its key are made on the first start, and backed up
# (hosts/external0/backup.nix). Losing the key means a new address. To see it:
#   cat /var/lib/tor/onion/parkalex-dev/hostname
#
# The daily update (.github/workflows/update-flake.yml) pulls in new commits from
# parkalex.dev-ng. To get one sooner:
#   services/parkalex-dev/update.sh
{ pkgs, parkalex-dev, ... }:
let
  site = pkgs.callPackage ./package.nix { src = parkalex-dev; };
  port = 8093;
in
{
  services.tor = {
    enable = true;
    relay.onionServices.parkalex-dev = {
      version = 3;
      map = [
        {
          port = 80;
          target = {
            addr = "127.0.0.1";
            inherit port;
          };
        }
      ];
    };
  };

  # A port of its own, so the onion address can't reach Caddy's other sites. No
  # HTTPS: Tor already encrypts all the way here.
  services.caddy.virtualHosts."http://:${toString port}" = {
    listenAddresses = [ "127.0.0.1" ];
    logFormat = "output discard";
    # The same headers as the site's vercel.json
    extraConfig = ''
      root * ${site}
      encode zstd gzip
      @keys path /keys/ssh /keys/gpg
      header @keys {
        Content-Type "text/plain; charset=utf-8"
        Content-Disposition inline
      }
      file_server
      handle_errors 404 {
        rewrite * /404.html
        file_server
      }
    '';
  };
}
