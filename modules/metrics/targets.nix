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
  };

  # NixOS hosts elsewhere, with ./node.nix: their Tailscale IPv4 addresses, from
  # `tailscale ip -4`. Skipped while null.
  tailnet = {
    crewmate5 = null;
    imposter4 = null;
  };

  # Proxmox nodes: VMs and storage from the API, and temperatures from
  # node_exporter, which each needs installed (see ./collector.nix)
  proxmox = {
    amogusserver = "10.67.10.11";
    sussy2 = "10.67.10.12";
    mogus3 = "10.67.10.13";
  };

  # Alcatel-Lucent OmniSwitches (./omniswitch.nix)
  switches = {
    sw1 = "10.67.10.2";
  };

  # iDRAC 7 or newer, over SNMP: temperatures, fans, power supplies and disks.
  # The VLAN plan only gives the range, .21 to .23; which is which follows the
  # nodes' own last digit. Take out any that isn't an iDRAC, or Slack will say it
  # isn't answering.
  idracs = {
    amogusserver-idrac = "10.67.10.21";
    sussy2-idrac = "10.67.10.22";
    mogus3-idrac = "10.67.10.23";
  };
}
