# home-manager — the one home-manager wiring shared by darwin and NixOS hosts.
{
  self,
  inputs,
  lib,
  ...
}:
let
  rootPath = ../.;
  homePrograms = self.homeModules;
in
{
  options.homeManager.modules = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.deferredModule;
    default = { };
    description = "Home Manager modules";
  };

  config.homeManager.modules.wiring =
    {
      host,
      user,
      pkgs,
      ...
    }:
    {
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        extraSpecialArgs = {
          inherit user;
        };
        users."${user.username}" = {
          _module.args.host = host;
          imports = [
            inputs.sops-nix.homeManagerModules.sops
            (rootPath + "/users/${user.username}")
            inputs.agent-skills.homeManagerModules.default
          ]
          ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
            inputs.mac-app-util.homeManagerModules.default
            inputs.nix-plist-manager.homeManagerModules.default
          ]
          ++ map (f: rootPath + "/hosts/${host.name}/${f}") host.homeModules
          ++ lib.attrValues (removeAttrs homePrograms host.excludePrograms);
        };
      };
    };
}
