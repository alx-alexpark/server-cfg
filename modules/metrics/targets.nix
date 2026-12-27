# What the metrics VM collects from (./collector.nix): name = address. Names are how
# they show up in Grafana.
{
  # The metrics VM itself, which every other host lets in on port 9100
  collector = "10.67.10.113";

  # NixOS hosts at home, with ./node.nix
  home = {
    ts-router-1 = "10.67.10.111";
    ts-router-2 = "10.67.10.112";
    sftpgo = "10.67.20.101";
    internal0 = "10.67.20.102";
    games = "10.67.20.103";
  };

  # NixOS hosts elsewhere, with ./node.nix: their Tailscale IPv4 addresses, from
  # `tailscale ip -4`. Skipped while null.
  tailnet = {
    crewmate5 = "100.99.221.118";
    imposter4 = "100.86.126.32";
  };

  # Proxmox nodes: VMs and storage from the API, and temperatures from
  # node_exporter, which each needs installed (see ./collector.nix)
  proxmox = {
    amogusserver = "10.67.10.11";
    sussy2 = "10.67.10.12";
    mogus3 = "10.67.10.13";
  };

  # What Homepage counts as a server: everything but the VMs on our own Proxmox
  servers = [
    "amogusserver"
    "sussy2"
    "mogus3"
    "crewmate5"
    "imposter4"
    "relay0"
  ];

  # Alcatel-Lucent OmniSwitches (./omniswitch.nix)
  switches = {
    sw1 = "10.67.10.2";
  };

  # iDRAC 7 or newer, over SNMP: temperatures, fans, power supplies and disks. Only
  # AmogusServer (a PowerEdge R720) has one; sussy2 is a desktop and mogus3 a laptop.
  idracs = {
    amogusserver-idrac = "10.67.10.20";
  };

  # UPSes, by the host whose USB port each is in, which runs NUT (./collector.nix)
  upses = {
    sussy2-ups = "10.67.10.12"; # APC Back-UPS ES 600M1
  };

  # Sites to check are answering, the way anyone would open them. Homepage links to
  # these too (services/monitoring/homepage.nix).
  services = {
    Grafana = "https://grafana.parkalex.dev";
    Authentik = "https://auth.parkalex.dev";
    Nextcloud = "https://fs.parkalex.dev";
    Forgejo = "https://git.parkalex.dev";
    Wiki = "https://wiki.parkalex.dev";
    Search = "https://search.sus.cx";
    "Sussy Map" = "https://map.sus.cx";
    SimpleLogin = "https://m.sus.cx";
    # Only at home; ./collector.nix knows their addresses
    SFTPGo = "https://bighdd.sus.cx";
    Frigate = "https://frigate.sus.cx";
  };
}
