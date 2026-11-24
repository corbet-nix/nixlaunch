# SPDX-License-Identifier: MIT OR Apache-2.0
{
  description = "Home Manager values module for the cbar launcher (the launcher code lives in cbar)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      # The module takes `pkgs` from the consumer's own home-manager tree, not from this flake's
      # nixpkgs pin. It installs at most the package a host explicitly hands it (none by default:
      # the launcher is cbar's).
      homeManagerModules = rec {
        nixlaunch = ./home/nixlaunch.nix;
        default = nixlaunch;
      };

      checks = forAll (pkgs: {
        # The module's own behaviour, evaluated -- see checks/module.nix for what and why.
        module = import ./checks/module.nix {
          inherit pkgs;
          lib = pkgs.lib;
        };

        format =
          pkgs.runCommand "nixlaunch-nix-format"
            {
              nativeBuildInputs = [ pkgs.nixfmt-rfc-style ];
              src = ./.;
            }
            ''
              cp -r "$src" source
              chmod -R u+w source
              cd source
              nixfmt --check flake.nix home/nixlaunch.nix checks/module.nix
              touch "$out"
            '';
      });

      formatter = forAll (pkgs: pkgs.nixfmt-rfc-style);
    };
}
