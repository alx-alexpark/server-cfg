# Hetzner Cloud CX (x86, fsn1), replacing imposter4
{ modulesPath, ... }:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk-config.nix
    ./hardware-configuration.nix
    ../../modules/base.nix
    ../../modules/caddy.nix
    ../../modules/auto-upgrade.nix
    ../../modules/tailscale.nix
    ../../services/alerts
    ../../services/forgejo
    ../../services/github-mirror
    ../../services/searxng
    ../../services/nextcloud
    ../../services/nextcloud/storagebox.nix
    ../../services/simplelogin
    ../../services/authentik
    ../../services/sussy-map
    ../../services/bookstack
  ];

  boot.loader.grub = {
    # disko adds every disk with an EF02 partition to grub.devices. Hetzner Cloud
    # x86 boots BIOS; the removable EFI install is there in case that changes.
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  # Lets the hypervisor see the IP, freeze filesystems for snapshots, and shut down cleanly
  services.qemuGuest.enable = true;

  networking.hostName = "amogus6";

  # 3.7 GiB of RAM is nearly all used by the services, so without swap a
  # rebuild starved the box until it crawled (2026-12-19). Compressed swap in
  # RAM first, then a disk swapfile for what doesn't fit.
  zramSwap = {
    enable = true;
    memoryPercent = 50;
    # used before the disk swapfile (which gets the default -2)
    priority = 100;
  };
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 4096; # MiB
    }
  ];
  # zram is cheap to swap to, so swap to it readily; the values the kernel docs
  # and Fedora use for zram
  boot.kernel.sysctl = {
    "vm.swappiness" = 180;
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 125;
    "vm.page-cluster" = 0;
  };

  # Builds run one at a time and only when the services aren't busy
  nix.settings.max-jobs = 1;
  nix.daemonCPUSchedPolicy = "idle";
  nix.daemonIOSchedClass = "idle";

  # Hetzner Cloud hands out IPv4 over DHCP, but the IPv6 /64 has to be set statically
  networking.useNetworkd = true;
  systemd.network.networks."10-wan" = {
    matchConfig.MACAddress = "92:00:0a:99:dd:61";
    networkConfig.DHCP = "ipv4";
    address = [ "2a01:4f8:c17:4066::1/64" ];
    routes = [ { Gateway = "fe80::1"; } ];
  };

  time.timeZone = "America/New_York";

  system.stateVersion = "26.11";
}
