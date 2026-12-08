{
  config,
  lib,
  ...
}:
let
  # Any service that adds a virtual host turns Caddy on
  enabled = config.services.caddy.virtualHosts != { };
in
{
  services.caddy.enable = enabled;

  # Let's Encrypt certificates get RSA keys instead of Caddy's default ECDSA P-256,
  # which the December 2026 NSA guidance flags. It applies at the next issue or
  # renewal; to switch now, delete /var/lib/caddy/.local/share/caddy/certificates
  # and restart Caddy. Key exchange is already hybrid post-quantum (X25519MLKEM768
  # is on by default in Go's TLS).
  services.caddy.globalConfig = ''
    key_type rsa4096
  '';

  networking.firewall.allowedTCPPorts = lib.optionals enabled [ 80 443 ];
  # HTTP/3
  networking.firewall.allowedUDPPorts = lib.optionals enabled [ 443 ];
}
