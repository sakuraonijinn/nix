# frp: MediaTek flashing/recovery box. Text-based, own dedicated sdcard.
{ config, pkgs, lib, ... }:

{
  networking.hostName = "frpbox";

  # Headless access: serial console for `virsh console frp` when the guest
  # has no GUI and network is still being brought up.
  boot.kernelParams = [ "console=ttyS0,115200n8" ];
  systemd.services."serial-getty@ttyS0" = {
    enable = true;
    wantedBy = [ "getty.target" ];
  };

  sdcardStore.uuid = "e104fce5-e20c-4995-a3ca-f70cc1a71734";

  # Allow root login in initrd emergency mode for debugging.
  boot.initrd.systemd.emergencyAccess = true;

  users.users.root.hashedPasswordFile = "/etc/nixos/secrets/frpbox.hash";

  users.users.frp = {
    isNormalUser = true;
    extraGroups = [ "wheel" "plugdev" "dialout" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID216FYTVrWktumNsE+hHdNlMtupQxeQ8GH6y4en8YB0 sakura@phone-lab"
    ];
  };
  users.groups.plugdev = {};

  services.openssh.enable = true;
  networking.firewall.allowedTCPPorts = [ 22 ];

  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="0e8d", MODE="0660", GROUP="plugdev", TAG+="uaccess"
  '';

  environment.systemPackages = with pkgs; [
    mtkclient
    nixos-rebuild-ng
    python3
    libusb1
    usbutils
    gcc
    pkg-config
    unzip
    nodejs
    android-tools
    tcpdump
    browsh
  ];
}
