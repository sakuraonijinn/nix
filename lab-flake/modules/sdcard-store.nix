{ config, pkgs, ... }:
{
  nix.settings.extra-sandbox-paths = [ "/mnt/sdcard" ];
  fileSystems."/mnt/sdcard" = {
    device = "/dev/mmcblk0p1";
    fsType = "ext4";
  };
}
