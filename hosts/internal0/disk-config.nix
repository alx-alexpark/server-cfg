# By Proxmox's slot rather than /dev/sdX, which can swap with two disks
let
  disk = slot: "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-${slot}";
in
{
  disko.devices.disk = {
    main = {
      device = disk "scsi0";
      type = "disk";
      content = {
        type = "gpt";
        partitions = {
          boot = {
            size = "1M";
            type = "EF02";
          };
          esp = {
            size = "500M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };

    # Frigate's recordings, 200G, left out of Proxmox's backups of this VM. When it
    # fills up, Frigate deletes the oldest ones.
    recordings = {
      device = disk "scsi1";
      type = "disk";
      content = {
        type = "gpt";
        partitions.recordings = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/var/lib/frigate/recordings";
            mountOptions = [
              "noexec"
              "nosuid"
              "nodev"
              # without it, still boot far enough for SSH; Frigate waits for it
              "nofail"
            ];
          };
        };
      };
    };
  };
}
