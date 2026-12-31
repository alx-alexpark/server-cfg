{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  inputs.disko.url = "github:nix-community/disko";
  inputs.disko.inputs.nixpkgs.follows = "nixpkgs";
  inputs.nixos-facter-modules.url = "github:numtide/nixos-facter-modules";
  inputs.receipt-printer = {
    url = "github:alx-alexpark/receipt-printer";
    flake = false;
  };
  inputs.sussy-map.url = "github:alx-alexpark/sussy-map";
  inputs.sussy-map.inputs.nixpkgs.follows = "nixpkgs";
  inputs.parkalex-dev = {
    url = "github:alx-alexpark/parkalex.dev-ng";
    flake = false;
  };

  outputs =
    {
      self,
      nixpkgs,
      disko,
      nixos-facter-modules,
      receipt-printer,
      sussy-map,
      parkalex-dev,
      ...
    }:
    let
      # The server-cfg commit each system was built from: `nixos-version --json`,
      # and the Slack notices from services/alerts
      revision = {
        system.configurationRevision = self.rev or self.dirtyRev or null;
      };
    in
    {
      # Host names: <Among Us word><number>, e.g. sussy2, mogus3, imposter4, crewmate5.
      # The number is one counter across every machine, in or out of this repo: a new
      # host takes the next one and numbers are never reused. Each word is used once.
      # Machines that aren't servers (usb-boot), VMs at home (ts-router-1, external0, internal0, sftpgo, metrics, games)
      # and the relay in front of them (relay0) are named for what they are instead.

      # Use this for all other targets
      # nixos-anywhere --flake .#generic --generate-hardware-config nixos-generate-config ./hardware-configuration.nix <hostname>
      nixosConfigurations.imposter4 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/imposter4
        ];
      };

      nixosConfigurations.amogus6 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit sussy-map; };
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/amogus6
        ];
      };

      nixosConfigurations.crewmate5 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit receipt-printer; };
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/crewmate5
        ];
      };

      nixosConfigurations.ts-router-1 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/ts-router-1
        ];
      };

      nixosConfigurations.ts-router-2 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/ts-router-2
        ];
      };

      nixosConfigurations.external0 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit sussy-map parkalex-dev; };
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/external0
        ];
      };

      nixosConfigurations.sftpgo = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/sftpgo
        ];
      };

      nixosConfigurations.internal0 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/internal0
        ];
      };

      nixosConfigurations.games = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/games
        ];
      };

      nixosConfigurations.metrics = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/metrics
        ];
      };

      nixosConfigurations.relay0 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/relay0
        ];
      };

      # Install from a NixOS live ISO with the stick plugged in:
      # nix run github:nix-community/disko/latest#disko-install -- --flake github:alx-alexpark/server-cfg#usb-boot --disk main /dev/sdX
      nixosConfigurations.usb-boot = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          revision
          ./hosts/usb-boot
        ];
      };
    };
}
