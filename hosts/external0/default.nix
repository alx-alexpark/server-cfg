# Proxmox VM 120 on the SERVERS VLAN: every service reachable from the internet,
# through relay0 (modules/relay). Replaces amogus6.
{ lib, modulesPath, ... }:
let
  # The services start only once amogus6's data is here: started empty, they
  # would make new databases and secrets. Set to true for the cutover, after the
  # copy, with everything on amogus6 stopped.
  migrated = false;
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk-config.nix
    ../../modules/base.nix
    ../../modules/auto-upgrade.nix
    ../../modules/tailscale.nix
    ../../modules/caddy.nix
    ../../modules/relay/client.nix
    ../../services/alerts
  ]
  ++ lib.optionals migrated [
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

  networking.hostName = "external0";

  networking.useDHCP = false;
  networking.useNetworkd = true;
  # Any en* name, so it doesn't matter which slot Proxmox gives the NIC; Proxmox
  # does the VLAN tag
  systemd.network.networks."10-servers" = {
    matchConfig.Name = "en*";
    address = [ "10.67.20.120/24" ];
    networkConfig = {
      Gateway = "10.67.20.1";
      # Not the router: Proxmox's firewall blocks this VM from every local address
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

  # The same as amogus6: it picks the Postgres version, which has to match the
  # copied database
  system.stateVersion = "26.11";
}
