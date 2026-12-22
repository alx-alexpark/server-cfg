# Proxmox VM 112, VLAN tag 10
{ lib, ... }:
{
  imports = [
    ../../modules/ts-router
    ../../modules/metrics/node.nix
  ];

  metrics.scrapedFrom = "collector";

  networking.hostName = "ts-router-2";
  systemd.network.networks."10-mgmt".address = [ "10.67.10.112/24" ];

  # Later than ts-router-1 (03:00 to 03:30), so they don't reboot together
  system.autoUpgrade.dates = lib.mkForce "04:30";

  system.stateVersion = "26.05";
}
