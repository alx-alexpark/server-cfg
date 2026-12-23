# Split-horizon DNS: any name, internal or public, can be given a local address
# here. Everything else is looked up in public DNS as usual.
#
# An overridden name answers only with the address below: its public A, AAAA and
# HTTPS records are hidden, so clients can't slip past it over IPv6. Subdomains
# aren't covered, so _acme-challenge records still come from public DNS.
#
# Who asks:
# - Tailscale: admin console → DNS → both routers' Tailscale IPs as global
#   nameservers, with the override DNS servers toggle on
# - Home VLANs, optionally: OpenWrt's dnsmasq can forward to both routers. It drops private
#   addresses in answers unless the domain is in rebind_domain.
#
# This answers anyone who can reach it, so never forward port 53 to it from the
# internet.
{ lib, ... }:
let
  # From the homelab VLAN plan. Proxmox nodes are on MGMT: that's where their
  # web UI and SSH belong. The router, switch and Wi-Fi are under infra.sus.cx, in
  # Cloudflare.
  internal = lib.mapAttrs' (name: ip: lib.nameValuePair "${name}.pve.sus.cx" ip) {
    ap1 = "10.67.10.3";
    amogusserver = "10.67.10.11";
    sussy2 = "10.67.10.12";
    mogus3 = "10.67.10.13";
    ts-router-1 = "10.67.10.111";
    ts-router-2 = "10.67.10.112";
    metrics = "10.67.10.113";
  };

  # Public names to send to a local address instead: full name = local IP
  overrides = lib.genAttrs [
    # external0's sites, straight to it over the subnet route instead of through
    # relay0. Not m.sus.cx: SimpleLogin is on amogus6.
    "auth.parkalex.dev"
    "dash.parkalex.dev"
    "fs.parkalex.dev"
    "git.parkalex.dev"
    "grafana.parkalex.dev"
    "wiki.parkalex.dev"
    "map.sus.cx"
    "search.sus.cx"
  ] (_: "10.67.20.100")
  // {
    # SFTPGo, which has no public address
    "bighdd.sus.cx" = "10.67.20.101";
    # Frigate, on internal0, the same
    "frigate.sus.cx" = "10.67.20.102";
  };
in
{
  services.coredns = {
    enable = true;
    config = ''
      . {
        errors
        hosts {
          ${lib.concatStringsSep "\n    " (lib.mapAttrsToList (name: ip: "${ip} ${name}") (internal // overrides))}
          ttl 300
          fallthrough
        }
        # Not OpenWrt, which forwards here and would make a loop
        forward . 1.1.1.1 9.9.9.9
        cache 300
      }
    '';
  };

  networking.firewall = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [ 53 ];
  };

  # systemd-resolved (on by default with networkd) would hold port 53 on
  # localhost and stop CoreDNS from starting, so the router's own resolver is a
  # plain file that goes straight to public DNS.
  services.resolved.enable = false;
  networking.resolvconf.enable = false;
  environment.etc."resolv.conf".text = ''
    nameserver 1.1.1.1
    nameserver 9.9.9.9
  '';
}
