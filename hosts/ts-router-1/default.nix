# Proxmox VM 111, VLAN tag 10
{
  imports = [
    ../../modules/ts-router
    ../../modules/metrics/node.nix
  ];

  metrics.scrapedFrom = "collector";

  networking.hostName = "ts-router-1";
  systemd.network.networks."10-mgmt".address = [ "10.67.10.111/24" ];

  system.stateVersion = "26.05";
}
