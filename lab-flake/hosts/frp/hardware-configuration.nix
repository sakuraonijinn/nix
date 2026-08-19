{ config, lib, pkgs, ... }:
{
  boot.initrd.availableKernelModules = [ "usb_storage" ];
}
