# RackNerd VPS in front of external0 (modules/relay). It holds no data and no
# certificates, so it can be replaced by changing DNS and modules/relay/link.nix.
{ modulesPath, ... }:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk-config.nix
    ../../modules/base.nix
    ../../modules/auto-upgrade.nix
    ../../modules/tailscale.nix
    ../../modules/relay/server.nix
    ../../services/alerts
  ];

  networking.hostName = "relay0";

  # RackNerd's addresses are static, IPv4 only
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-wan" = {
    matchConfig.MACAddress = "00:16:3c:bd:ac:8d";
    address = [ "172.245.225.15/26" ];
    networkConfig = {
      Gateway = "172.245.225.1";
      DNS = [
        "8.8.8.8"
        "8.8.4.4"
      ];
    };
  };

  # Boots with either BIOS or UEFI
  boot.loader.grub = {
    efiSupport = true;
    efiInstallAsRemovable = true;
  };
  boot.initrd.availableKernelModules = [
    "ahci"
    "ata_piix"
    "sd_mod"
    "virtio_blk"
    "virtio_pci"
    "virtio_scsi"
  ];

  # Nightly rebuilds need more memory than relaying does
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
