{ config, lib, pkgs, ... }:
{
  boot.initrd.availableKernelModules = [ "usbhid" ];
}
