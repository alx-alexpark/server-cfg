# Proxmox VM 102 on AmogusServer, SERVERS VLAN, tag 20: services only for the home
# VLANs and the tailnet. Nothing here is reachable from the internet.
#
# Its CPU type in Proxmox has to be "host": Frigate needs AVX, which the default type
# hides.
{ modulesPath, ... }:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk-config.nix
    ../../modules/base.nix
    ../../modules/auto-upgrade.nix
    ../../modules/tailscale.nix
    ../../modules/metrics/node.nix
    ../../modules/caddy.nix
    ../../modules/acme-dns/client.nix
    ../../services/alerts
    ../../services/frigate
    ../../services/minecraft
    ../../services/camera-feed/push.nix
  ];

  networking.hostName = "internal0";

  metrics.scrapedFrom = "collector";

  networking.useDHCP = false;
  networking.useNetworkd = true;
  # Any en* name, so it doesn't matter which slot Proxmox gives the NIC; Proxmox
  # does the VLAN tag
  systemd.network.networks."10-servers" = {
    matchConfig.Name = "en*";
    address = [ "10.67.20.102/24" ];
    networkConfig = {
      Gateway = "10.67.20.1";
      DNS = [
        "1.1.1.1"
        "9.9.9.9"
      ];
    };
  };

  # Boots with either SeaBIOS or OVMF
  boot.loader.grub = {
    efiSupport = true;
    efiInstallAsRemovable = true;
  };
  boot.initrd.availableKernelModules = [
    "ahci"
    "ata_piix"
    "sd_mod"
    "sr_mod"
    "uhci_hcd"
    "virtio_pci"
    "virtio_scsi"
  ];

  # Lets the hypervisor see the IP, freeze filesystems for snapshots, and shut down cleanly
  services.qemuGuest.enable = true;

  zramSwap.enable = true;
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 4096; # MiB
    }
  ];

  nixpkgs.hostPlatform = "x86_64-linux";

  time.timeZone = "America/New_York";

  system.stateVersion = "26.11";
}
