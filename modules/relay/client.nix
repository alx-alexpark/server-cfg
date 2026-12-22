# The home end: takes what modules/relay/server.nix forwards, and sends outgoing
# mail back out through it. Public ports are only open on the tunnel, unless the host
# opens them elsewhere too.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  link = import ./link.nix;
  ip = "${pkgs.iproute2}/bin/ip";
  mailTable = "25";
in
{
  networking.wireguard.useNetworkd = false;
  networking.wireguard.interfaces.wg0 = {
    ips = [ "${link.home.address}/24" ];
    privateKeyFile = "/var/lib/secrets/wireguard.key";
    generatePrivateKeyFile = true;
    # Only port 25 is routed to the internet through the relay (below)
    allowedIPsAsRoutes = false;
    peers = lib.optional (link.relay.publicKey != null && link.relay.endpoint != null) {
      inherit (link.relay) publicKey;
      endpoint = "${link.relay.endpoint}:${toString link.port}";
      # any address: mail servers answer from everywhere
      allowedIPs = [ "0.0.0.0/0" ];
      # keeps the home router's NAT mapping open, so the relay can always reach in
      persistentKeepalive = 25;
    };
    # Mail from a home address is blocked or marked as spam, so connections to
    # port 25 leave through the relay. If the tunnel is down they fail and
    # Postfix retries, rather than going out from home.
    postSetup = ''
      ${ip} route replace default dev wg0 src ${link.home.address} table ${mailTable}
      ${ip} route replace unreachable default metric 1000 table ${mailTable}
      ${ip} rule del priority 1000 2>/dev/null || true
      ${ip} rule add priority 1000 ipproto tcp dport 25 lookup ${mailTable}
    '';
  };
  # networkd would remove the rule and routes above when it restarts
  systemd.network.config.networkConfig = {
    ManageForeignRoutes = false;
    ManageForeignRoutingPolicyRules = false;
  };
  # answers to that mail come in on wg0 from internet addresses
  networking.firewall.checkReversePath = "loose";

  # The service modules open their ports on every interface; here the web ports are
  # only for the relay. 25 has to stay open for SimpleLogin's containers, and
  # Postfix sends nothing on for anyone else. (Docker publishes git's 222 by itself
  # regardless.)
  networking.firewall.allowedTCPPorts = lib.mkForce [
    22
    25
  ];
  networking.firewall.allowedUDPPorts = lib.mkForce [ config.services.tailscale.port ];
  networking.firewall.interfaces.wg0.allowedTCPPorts = [
    80
    222
    443
    2525
  ];

  # Real client addresses, believed only from the relay. No HTTP/3: the relay
  # carries TCP only.
  services.caddy.globalConfig = ''
    servers {
      protocols h1 h2
      listener_wrappers {
        proxy_protocol {
          timeout 5s
          allow ${link.relay.address}/32
        }
        tls
      }
    }
  '';

  # The settings above skip the port 80 server Caddy makes by itself for redirects
  # to HTTPS, unless a site is declared on it
  services.caddy.virtualHosts."http://".extraConfig = "";

  # Port 25 stays for SimpleLogin on this host; the relay's mail comes in on 2525
  # with a PROXY header. IPv4 only, as the tunnel is.
  services.postfix.settings = lib.mkIf config.services.postfix.enable {
    main.inet_protocols = "ipv4";
    master."2525" = {
      type = "inet";
      private = false;
      command = "smtpd";
      args = [
        "-o"
        "smtpd_upstream_proxy_protocol=haproxy"
      ];
    };
  };
}
