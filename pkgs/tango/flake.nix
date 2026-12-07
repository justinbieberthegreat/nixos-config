{
  description = "tango: terminal language-learning helper";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      tango = pkgs.callPackage ./package.nix { };
    in
    {
      packages.${system} = {
        inherit tango;
        default = tango;
      };

      devShells.${system}.default = pkgs.mkShell {
        inputsFrom = [ tango ];
        packages = [ pkgs.cargo pkgs.clippy pkgs.rustfmt pkgs.rust-analyzer ];
      };
    };
}
