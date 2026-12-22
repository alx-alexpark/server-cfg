# Tailscale subnet router: a small Proxmox VM on the MGMT VLAN that gives the
# tailnet access to the home VLANs. ts-router-1 and ts-router-2 advertise the
# same routes, so Tailscale moves to the other when one goes down; keep them on
# different Proxmox nodes.
#
# After the first deploy, on each: log in as root as ../tailscale.nix says (a bare
# `tailscale up` drops the routes), then in the admin console approve its routes and turn off key expiry. OpenWrt also has to let
# both addresses reach HOME; MGMT can already reach SERVERS and IOT. They sit next
# to the switch, BMCs and Proxmox, so keep Tailscale's access rules tight. DNS setup is in dns.nix.
{ lib, modulesPath, ... }:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk-config.nix
    ./dns.nix
    ../base.nix
    ../auto-upgrade.nix
    ../tailscale.nix
    ../../services/alerts
  ];

  services.tailscale.extraSetFlags = [
    "--advertise-routes=${
      lib.concatStringsSep "," [
        "10.67.10.0/24" # MGMT
        "10.67.20.0/24" # SERVERS
        "10.67.40.0/24" # HOME
        "10.67.50.0/24" # IOT
      ]
    }"
  ];

  # Each host sets its own address. Matching any en* name means it doesn't matter
  # which slot or machine type Proxmox gives the NIC; Proxmox does the VLAN tag.
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-mgmt" = {
    matchConfig.Name = "en*";
    networkConfig.Gateway = "10.67.10.1";
  };

  # disko adds every disk with an EF02 partition to grub.devices, so this boots
  # with either SeaBIOS or OVMF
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

  # Nightly rebuilds need more memory than routing does
  zramSwap.enable = true;
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 2048; # MiB
    }
  ];

  nixpkgs.hostPlatform = "x86_64-linux";

  time.timeZone = "America/New_York";
}
