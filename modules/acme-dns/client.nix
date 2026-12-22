# Trusted Let's Encrypt certificates for hosts that aren't on the internet,
# through acme-dns on relay0 (server.nix). Caddy uses them for these names.
#
# For each name, once:
# 1. On relay0: acme-dns-add app.sus.cx, and add the CNAME it prints in Cloudflare
# 2. Here, as root: put the JSON it prints in /var/lib/secrets/acme-dns.json with
#      install -D -m 600 /dev/stdin /var/lib/secrets/acme-dns.json
#    (one object holding every name), then systemctl start acme-order-renew-app.sus.cx
# 3. In Cloudflare, a CAA record so that only this host's Let's Encrypt account
#    can get certificates for the name, even if relay0 is broken into:
#      app.sus.cx CAA 0 issue "letsencrypt.org; validationmethods=dns-01; accounturi=<account>"
#    The account is in /var/lib/acme/.lego/accounts. If this host is reinstalled
#    without it, renewals fail until the record has the new one.
{ config, lib, ... }:
let
  zone = import ./zone.nix;
in
{
  options.privateCerts = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Names Caddy serves here with certificates from acme-dns challenges.";
  };

  config = {
    security.acme = {
      acceptTerms = true;
      # RSA for the same reason as modules/caddy.nix
      defaults.keyType = "rsa4096";
      certs = lib.genAttrs config.privateCerts (_: {
        dnsProvider = "acme-dns";
      });
    };

    services.caddy.virtualHosts = lib.genAttrs config.privateCerts (name: {
      useACMEHost = name;
    });

    systemd.services = lib.mapAttrs' (
      name: _:
      lib.nameValuePair "acme-order-renew-${name}" {
        # relay0 is reached over the tailnet
        after = [ "tailscaled.service" ];
        serviceConfig = {
          LoadCredential = [ "acme-dns.json:/var/lib/secrets/acme-dns.json" ];
          Environment = [
            "ACME_DNS_API_BASE=http://${zone.apiAddress}:${toString zone.apiPort}"
            "ACME_DNS_STORAGE_PATH=%d/acme-dns.json"
          ];
        };
      }
    ) config.security.acme.certs;
  };
}
