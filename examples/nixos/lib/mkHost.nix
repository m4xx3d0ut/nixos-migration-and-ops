{ nixpkgs, system ? "x86_64-linux" }:
{ modules, specialArgs ? { }, extraModules ? [ ] }:

nixpkgs.lib.nixosSystem {
  inherit system;
  modules = modules ++ extraModules;
  inherit specialArgs;
}
