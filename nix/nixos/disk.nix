# One-disk layout that boots on both BIOS and UEFI providers.
# nixos-anywhere ERASES this disk; later deployments only mount it.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isx86_64;
in
{
  options.dotfiles.disk = lib.mkOption {
    type = lib.types.str;
    example = "/dev/disk/by-id/wwn-0x5000c500a1b2c3d4";
    description = "Disk that receives the system. /dev/sdX names can change between boots.";
  };

  config = {
    disko.devices.disk.main = {
      type = "disk";
      device = config.dotfiles.disk;
      content = {
        type = "gpt";
        partitions = {
          # disko adds the disk to grub.devices because of this partition.
          bios = lib.mkIf isx86_64 {
            size = "1M";
            type = "EF02";
          };
          ESP = {
            size = "512M";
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

    boot.loader.grub = {
      enable = true;
      efiSupport = true;
      efiInstallAsRemovable = true;
      devices = lib.mkIf (!isx86_64) [ "nodev" ];
    };
  };
}
