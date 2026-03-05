{
  description = "Sanitized NixOS migration and ops example";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
    home-manager = {
      url = "github:nix-community/home-manager/release-25.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ self, nixpkgs, home-manager, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = false;
      };

      mkHost = import ./lib/mkHost.nix {
        inherit nixpkgs system;
      };

      hostVars = {
        hostName = "example-workstation";
        userName = "example-user";
        userGroup = "example-user";
        userHome = "/home/example-user";
      };

      sharedSpecialArgs = {
        inherit hostVars;
      };

      workstationModules = [
        ./hosts/example-workstation/configuration.nix
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.extraSpecialArgs = { inherit hostVars; };
          home-manager.users."${hostVars.userName}" = import ./home/users/example/home.nix;
        }
      ];

      liveSeedModule =
        { lib, ... }:
        {
          networking.wireless.enable = lib.mkForce false;
          environment.etc."example-migration-repo".source = ./.;
          system.activationScripts.seedExampleRepo.text = ''
            mkdir -p /home/nixos
            ln -sfn /etc/example-migration-repo /home/nixos/example-migration-repo
          '';
        };

      liveDisableHostCustomizations =
        { lib, ... }:
        {
          example.liveUsb.enable = true;
          example.features.desktopEnable = false;
          example.features.devWorkstationEnable = false;
          example.virtualization.vfio.enable = false;
          example.virtualization.gpuVm.enable = false;
          example.tunnels.autossh.enable = false;
          services.xserver.enable = lib.mkForce false;
        };

      rawEfiRuntimeFsModule =
        { lib, ... }:
        {
          boot.loader.efi.efiSysMountPoint = lib.mkForce "/boot";
          fileSystems."/" = {
            device = lib.mkForce "/dev/disk/by-label/nixos";
            fsType = lib.mkForce "ext4";
          };
          fileSystems."/boot/efi" = {
            device = lib.mkForce "/dev/disk/by-label/ESP";
            fsType = lib.mkForce "vfat";
            options = lib.mkForce [ "umask=0077" ];
          };
        };

      liveCommonModules = [
        ./modules/options/example-options.nix
        ./modules/core/base.nix
        ./modules/core/nix-host-settings.nix
        ./modules/profiles/live-usb/persistence.nix
        ./modules/profiles/live-usb/nix-settings.nix
        liveSeedModule
        liveDisableHostCustomizations
      ];

      isoModules = [
        (nixpkgs + "/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix")
      ] ++ liveCommonModules;

      rawEfiModules = [
        (nixpkgs + "/nixos/modules/image/images.nix")
        (nixpkgs + "/nixos/modules/profiles/installation-device.nix")
        rawEfiRuntimeFsModule
      ] ++ liveCommonModules;
    in
    {
      nixosConfigurations.example-workstation = mkHost {
        modules = workstationModules;
        specialArgs = sharedSpecialArgs;
      };

      nixosConfigurations.example-iso = mkHost {
        modules = isoModules;
        specialArgs = sharedSpecialArgs;
      };

      nixosConfigurations.example-raw-efi = mkHost {
        modules = rawEfiModules;
        specialArgs = sharedSpecialArgs;
      };

      homeConfigurations."${hostVars.userName}@${hostVars.hostName}" = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = { inherit hostVars; };
        modules = [ ./home/users/example/home.nix ];
      };

      formatter.${system} = pkgs.nixfmt-rfc-style;

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          git
          gitleaks
          nixfmt-rfc-style
          ripgrep
          statix
        ];
      };

      packages.${system} = {
        default = self.nixosConfigurations.example-workstation.config.system.build.toplevel;
        example-iso = self.nixosConfigurations.example-iso.config.system.build.isoImage;
        example-raw-efi = self.nixosConfigurations.example-raw-efi.config.system.build.images."raw-efi";
      };
    };
}
