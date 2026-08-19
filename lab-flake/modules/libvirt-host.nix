{ config, pkgs, ... }:
{
  virtualisation.libvirtd.enable = true;
  users.groups.libvirtd.members = [ "root" ];
}
