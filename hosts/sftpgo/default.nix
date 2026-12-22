# Proxmox VM 101 on the SERVERS VLAN, tag 20: files on the Proxmox node's
# ZFS pool, served by SFTPGo to the home VLANs and the tailnet. Nothing here is
# reachable from the internet.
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
    ../../services/sftpgo
  ];

  networking.hostName = "sftpgo";

  metrics.scrapedFrom = "collector";

  networking.useDHCP = false;
  networking.useNetworkd = true;
  # Any en* name, so it doesn't matter which slot Proxmox gives the NIC; Proxmox
  # does the VLAN tag
  systemd.network.networks."10-servers" = {
    matchConfig.Name = "en*";
    address = [ "10.67.20.101/24" ];
    networkConfig = {
      Gateway = "10.67.20.1";
      DNS = [
        "1.1.1.1"
        "9.9.9.9"
      ];
    };
  };

  # The ZFS dataset bighdd/sftpgo on the Proxmox node, shared in with virtiofs, for
  # SFTPGo's files. The node looks after the pool: snapshots, scrubs and space are
  # all set up there, and Proxmox's backups of this VM don't include it. On the node:
  #   zfs create bighdd/sftpgo
  #   pvesh create /cluster/mapping/dir --id sftpgo --map node=$(hostname),path=/bighdd/sftpgo
  #   qm set 101 --virtiofs0 dirid=sftpgo
  # and then stop and start the VM.
  fileSystems."/srv/sftpgo" = {
    device = "sftpgo"; # the directory mapping's ID
    fsType = "virtiofs";
    options = [
      "noexec"
      "nosuid"
      "nodev"
      # without the share, still boot far enough for SSH; SFTPGo waits for it
      "nofail"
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
