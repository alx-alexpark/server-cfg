# Shared by the two ends: server.nix (relay0) and client.nix (private hosts)
{
  # Handed to relay0 in Cloudflare: acme.sus.cx NS relay0.servers.parkalex.dev
  domain = "acme.sus.cx";
  nameserver = "relay0.servers.parkalex.dev";
  # relay0's Tailscale address: changes if it's reinstalled
  apiAddress = "100.88.43.45";
  apiPort = 8053;
}
