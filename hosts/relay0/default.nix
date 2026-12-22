# Small cloud VPS in front of external0 (modules/relay). It holds no data and no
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

  # IPv4 from DHCP and IPv6 from router advertisements, as Linode does it. A
  # provider with static addresses needs them set here before the install.
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-wan" = {
    matchConfig.Name = "en* eth*";
    networkConfig = {
      DHCP = "ipv4";
      IPv6AcceptRA = true;
      # the address in DNS, not a random one
      IPv6PrivacyExtensions = false;
    };
    dhcpV4Config.UseDNS = true;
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
