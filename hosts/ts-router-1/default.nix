# Proxmox VM 111
{
  imports = [ ../../modules/ts-router ];

  networking.hostName = "ts-router-1";
  systemd.network.networks."10-servers".address = [ "10.67.20.111/24" ];

  system.stateVersion = "26.05";
}
