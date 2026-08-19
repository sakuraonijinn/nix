{ description = "Lab machines (flake-parts version)";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";
    flake-parts.url = "github:hercules-ci/flake-parts";
    opencode.url = "github:someone/opencode";
  };
  outputs = inputs@{ flake-parts, nixpkgs, opencode, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];
      perSystem = { system, pkgs, ... }: {
        overlays = [
          (final: prev: {
            opencodeModule = opencode.nixosModules.default or opencode.nixosModules.module;
            opencodePkg = opencode.packages.${system}.default or opencode.packages.${system}.tool;
          })
        ];
        _module.args.pkgs = import nixpkgs { inherit system; overlays = overlays; };
      };
      flake.nixosModules = {
        hardened = { config, pkgs, ... }: {
          nix.settings = {
            sandbox = true;
            restrict-eval = true;
            keep-outputs = true;
            keep-derivations = true;
            auto-optimise-store = true;
            allowed-users = [ "root" ];
            trusted-users = [ "root" ];
            experimental-features = [ "nix-command" "flakes" ];
          };
          security = {
            apparmor.enable = true;
            lockKernelModules = true;
            protectKernelImage = true;
            sudo = {
              enable = true;
              wheelNeedsPassword = true;
              extraConfig = ''
                Defaults use_pty
                Defaults logfile="/var/log/sudo.log"
              '';
            };
          };
          boot = {
            kernelPackages = pkgs.linuxPackages_hardened;
            kernel.sysctl = {
              "kernel.kptr_restrict" = 2;
              "kernel.dmesg_restrict" = 1;
              "net.ipv4.conf.all.rp_filter" = 1;
              "net.ipv4.conf.default.rp_filter" = 1;
              "net.ipv4.conf.all.accept_redirects" = 0;
              "net.ipv4.conf.default.accept_redirects" = 0;
              "net.ipv4.conf.all.send_redirects" = 0;
              "net.ipv4.conf.default.send_redirects" = 0;
              "net.ipv4.icmp_echo_ignore_broadcasts" = 1;
              "net.ipv4.icmp_ignore_bogus_error_responses" = 1;
              "net.ipv4.tcp_syncookies" = 1;
            };
          };
          users.mutableUsers = false;
          environment.systemPackages = [ pkgs.opencodePkg ];
          imports = [ pkgs.opencodeModule ];
        };
      };
      flake.nixosConfigurations = {
        "phone-lab" = {
          modules = [
            inputs.self.nixosModules.hardened
            ./modules/common.nix
            ./modules/hyprland-desktop.nix
            ./modules/libvirt-host.nix
            ./hosts/hub/configuration.nix
            ./hosts/hub/hardware-configuration.nix
          ];
        };
        frpbox = {
          modules = [
            inputs.self.nixosModules.hardened
            ./modules/common.nix
            ./modules/sdcard-store.nix
            ./hosts/frp/configuration.nix
            ./hosts/frp/hardware-configuration.nix
          ];
        };
        iosbox = {
          modules = [
            inputs.self.nixosModules.hardened
            ./modules/common.nix
            ./modules/sdcard-store.nix
            ./hosts/ios/configuration.nix
            ./hosts/ios/hardware-configuration.nix
          ];
        };
        forensicsbox = {
          modules = [
            inputs.self.nixosModules.hardened
            ./modules/common.nix
            ./modules/sdcard-store.nix
            ./hosts/forensics/configuration.nix
            ./hosts/forensics/hardware-configuration.nix
          ];
        };
      };
    };
}
