{ config, lib, pkgs, ... }:
{
  boot.initrd.availableKernelModules = [ "nvme" "sd_mod" ];
}
