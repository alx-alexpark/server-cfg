# Proxmox VM 113 on the MGMT VLAN, tag 10: collects metrics from Proxmox, the
# switch, the iDRACs, the UPS and the other servers, and pushes them to Prometheus on
# external0 (modules/metrics/collector.nix). It holds read-only logins for all of
# those, so nothing else runs here and nothing connects in but SSH.
{ lib, modulesPath, ... }:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk-config.nix
    ../../modules/base.nix
    ../../modules/auto-upgrade.nix
    ../../modules/tailscale.nix
    ../../modules/metrics/collector.nix
    ../../services/alerts
  ];

  networking.hostName = "metrics";

  networking.useDHCP = false;
  networking.useNetworkd = true;
  # Any en* name, so it doesn't matter which slot Proxmox gives the NIC; Proxmox
  # does the VLAN tag
  systemd.network.networks."10-mgmt" = {
    matchConfig.Name = "en*";
    address = [ "10.67.10.113/24" ];
    networkConfig = {
      Gateway = "10.67.10.1";
      DNS = [
        "1.1.1.1"
        "9.9.9.9"
      ];
    };
  };

  # On the tailnet for SSH and the hosts that aren't at home, but unlike the
  # others not an exit node: nobody's traffic should pass through here
  services.tailscale = {
    useRoutingFeatures = lib.mkForce "none";
    extraSetFlags = lib.mkForce [
      "--accept-dns=false"
      "--advertise-exit-node=false"
    ];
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

  # Nightly rebuilds need more memory than collecting does
  zramSwap.enable = true;
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 2048; # MiB
    }
  ];

  nixpkgs.hostPlatform = "x86_64-linux";

  time.timeZone = "America/New_York";

  system.stateVersion = "26.11";
}
