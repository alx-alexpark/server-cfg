# acme-dns: a DNS server that only answers certificate challenges, so private
# hosts get Let's Encrypt certificates without being reachable from the internet
# and without a Cloudflare token (client.nix is their end).
#
# To add a service, as root here:
#   acme-dns-add app.sus.cx
# It prints the CNAME to add in Cloudflare and the login for the host that serves
# the name. Sign-ups are off otherwise. Each login can only change its own record.
#
# Whoever controls this server can answer for every name pointed at it. A CAA
# record on each name (client.nix) keeps them from getting certificates with that.
{ config, pkgs, ... }:
let
  zone = import ./zone.nix;
  cfg = config.services.acme-dns;
  toml = pkgs.formats.toml { };

  # The same database, with sign-ups on, and only reachable from this machine
  # for the second it runs
  signupPort = 8054;
  signupConfig = toml.generate "acme-dns-signup.toml" (
    cfg.settings
    // {
      general = cfg.settings.general // {
        listen = "127.0.0.1:5354";
      };
      api = cfg.settings.api // {
        ip = "127.0.0.1";
        port = toString signupPort;
        disable_registration = false;
      };
    }
  );

  add = pkgs.writeShellApplication {
    name = "acme-dns-add";
    runtimeInputs = [
      pkgs.curl
      pkgs.jq
      config.systemd.package
    ];
    text = ''
      name=''${1:?usage: acme-dns-add app.sus.cx}
      systemd-run --quiet --collect --unit=acme-dns-signup \
        -p DynamicUser=yes -p User=acme-dns -p StateDirectory=acme-dns -p WorkingDirectory=/var/lib/acme-dns \
        ${cfg.package}/bin/acme-dns -c ${signupConfig}
      trap 'systemctl stop acme-dns-signup' EXIT
      login=$(curl -fsS --retry 10 --retry-delay 1 --retry-connrefused -X POST http://127.0.0.1:${toString signupPort}/register)
      echo "In Cloudflare:  _acme-challenge.$name  CNAME  $(jq -r .fulldomain <<< "$login")" >&2
      echo "On the host, in /var/lib/secrets/acme-dns.json (client.nix):" >&2
      jq --arg name "$name" '{($name): (del(.allowfrom) + {server_url: "http://${zone.apiAddress}:${toString zone.apiPort}"})}' <<< "$login"
    '';
  };
in
{
  services.acme-dns = {
    enable = true;
    settings = {
      general = {
        # Not every address: systemd-resolved has port 53 on localhost
        listen = "172.245.225.15:53";
        protocol = "both4";
        inherit (zone) domain;
        nsname = zone.nameserver;
        nsadmin = "admin.sus.cx";
        records = [ "${zone.domain}. NS ${zone.nameserver}." ];
      };
      api = {
        ip = "0.0.0.0";
        port = zone.apiPort;
        disable_registration = true;
      };
    };
  };

  # The public address has to be up before it can listen on it
  systemd.services.acme-dns = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig.RestartSec = "5s";
  };

  networking.firewall = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [ 53 ];
    # Only the tailnet can send challenge codes
    interfaces.tailscale0.allowedTCPPorts = [ zone.apiPort ];
  };

  environment.systemPackages = [ add ];
}
