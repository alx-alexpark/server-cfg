# Both ends of the WireGuard link between relay0 (cloud) and external0 (home).
# external0 dials out, so nothing is forwarded on the home router.
#
# Each host makes its own private key on first boot; only public keys go here.
# Until the values are filled in the link stays down and both hosts still build.
# On each host, as root: wg show wg0 public-key
{
  port = 51820;

  relay = {
    address = "10.100.0.1";
    # relay0's public IPv4 address
    endpoint = "172.245.225.15";
    publicKey = "Euk6yDlYxNj6OUaagDKFUFM+1EJZNS35iHCOPhi2DGs=";
  };

  home = {
    address = "10.100.0.2";
    publicKey = "0QKt8GbhRpUxjHUubzR5uqFat4Bx1gARKiGYW/U8xzM=";
  };
}
