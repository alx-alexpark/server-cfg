# The cloud end: passes TCP through to external0 over WireGuard. TLS isn't
# decrypted here; certificates and keys stay at home. PROXY protocol headers tell
# Caddy and Postfix the visitor's real address.
{ lib, ... }:
let
  link = import ./link.nix;
  home = link.home.address;

  # `proxied` backends have to expect a PROXY header (./client.nix)
  forward = port: backend: proxied: ''
    listen tcp-${toString port}
      bind :::${toString port} v4v6
      server home ${home}:${toString backend}${lib.optionalString proxied " send-proxy-v2"}
  '';
in
{
  networking.wireguard.useNetworkd = false;
  networking.wireguard.interfaces.wg0 = {
    ips = [ "${link.relay.address}/24" ];
    listenPort = link.port;
    privateKeyFile = "/var/lib/secrets/wireguard.key";
    generatePrivateKeyFile = true;
    peers = lib.optional (link.home.publicKey != null) {
      inherit (link.home) publicKey;
      allowedIPs = [ "${home}/32" ];
    };
  };

  services.haproxy = {
    enable = true;
    config = ''
      global
        log /dev/log local0
        maxconn 4096

      defaults
        mode tcp
        log global
        option tcplog
        option dontlognull
        option clitcpka
        option srvtcpka
        timeout connect 10s
        # long enough for idle websockets, git over SSH and big uploads
        timeout client 1h
        timeout server 1h

      ${forward 80 80 true}
      ${forward 443 443 true}
      # Postfix's PROXY protocol port
      ${forward 25 2525 true}
      # git over SSH; OpenSSH doesn't speak PROXY protocol
      ${forward 222 222 false}
    '';
  };

  networking.firewall.allowedTCPPorts = [
    25
    80
    222
    443
  ];
  networking.firewall.allowedUDPPorts = [ link.port ];

  # Outgoing mail from external0 leaves from this host's address, which is the
  # one in SPF and reverse DNS. Nothing else from home may go out through here.
  boot.kernel.sysctl."net.ipv4.ip_forward" = lib.mkDefault true;
  networking.nftables.enable = true;
  networking.nftables.tables.relay = {
    family = "ip";
    content = ''
      chain forward {
        type filter hook forward priority filter - 1; policy accept;
        iifname "wg0" ip saddr ${home} tcp dport 25 tcp flags syn tcp option maxseg size set rt mtu
        iifname "wg0" ip saddr ${home} tcp dport 25 accept
        iifname "wg0" drop
        oifname "wg0" tcp flags syn tcp option maxseg size set rt mtu
        oifname "wg0" ct state established,related accept
        oifname "wg0" drop
      }
      chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        iifname "wg0" ip saddr ${home} tcp dport 25 masquerade
      }
    '';
  };
}
