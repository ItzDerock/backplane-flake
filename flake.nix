{
  description = "Independent Nix packaging for Backplane's official releases";

  # Native GPUI loads the host Vulkan driver; keep its glibc baseline current.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = {
    self,
    nixpkgs,
  }: let
    systems = ["x86_64-linux" "aarch64-linux"];
    forAllSystems = nixpkgs.lib.genAttrs systems;
    packageFor = system: nixpkgs.legacyPackages.${system}.callPackage ./nix/package.nix {};
  in {
    packages = forAllSystems (system: {
      backplane = packageFor system;
      default = self.packages.${system}.backplane;
    });

    apps = forAllSystems (system: {
      default = {
        type = "app";
        program = "${self.packages.${system}.backplane}/bin/backplane";
        meta.description = "Backplane desktop";
      };
      serve = {
        type = "app";
        program = "${self.packages.${system}.backplane}/bin/backplane-serve";
        meta.description = "Backplane headless hub";
      };
    });

    overlays.default = final: _prev: {
      backplane = final.callPackage ./nix/package.nix {};
    };

    nixosModules.default = import ./nix/module.nix;

    formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.alejandra);

    checks = forAllSystems (system:
      import ./nix/checks.nix {
        pkgs = nixpkgs.legacyPackages.${system};
        package = self.packages.${system}.backplane;
      });
  };
}
