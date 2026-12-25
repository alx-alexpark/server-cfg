# Proxmox VM 103 on the SERVERS VLAN, tag 20: game servers, for the home VLANs and
# the tailnet. Nothing here is reachable from the internet. How to run a modpack is in
# services/games.
{ lib, modulesPath, ... }:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk-config.nix
    ../../modules/base.nix
    ../../modules/auto-upgrade.nix
    ../../modules/tailscale.nix
    ../../modules/metrics/node.nix
    ../../services/alerts
    ../../services/games
  ];

  networking.hostName = "games";

  metrics.scrapedFrom = "collector";

  networking.useDHCP = false;
  networking.useNetworkd = true;
  # Any en* name, so it doesn't matter which slot Proxmox gives the NIC; Proxmox
  # does the VLAN tag
  systemd.network.networks."10-servers" = {
    matchConfig.Name = "en*";
    address = [ "10.67.20.103/24" ];
    networkConfig = {
      Gateway = "10.67.20.1";
      DNS = [
        "1.1.1.1"
        "9.9.9.9"
      ];
    };
  };

  # Like metrics, not an exit node: nobody's traffic should pass through a machine
  # that runs mods
  services.tailscale = {
    useRoutingFeatures = lib.mkForce "none";
    extraSetFlags = lib.mkForce [
      "--accept-dns=false"
      "--advertise-exit-node=false"
    ];
  };

  # Logging in lands in /games. Only from the home folder, so a shell opened
  # somewhere else (tmux, say) stays there.
  programs.fish.loginShellInit = ''
    if status is-interactive; and test "$USER" = alex; and test "$PWD" = "$HOME"
      cd /games
    end
  '';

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
