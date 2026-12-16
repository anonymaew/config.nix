# hosts — derive flake.darwinConfigurations / flake.nixosConfigurations from
# the host registry (hosts/default.nix).
#
# One small builder per class; adding a machine needs no edit here. Each host's
# own directory is `hosts/<name>/`.
{
  inputs,
  config,
  lib,
  ...
}:
let
  rootPath = ../.;

  # Flake-level facts that must exist before a system's module system does:
  # passed as ordinary module arguments so that system modules can take `host`
  # (host facts) and `user` (modules/identity.nix).
  #
  # `host` is a self-contained record: modules (and home-manager modules) never
  # reach back into the flake-parts `config` for host data, so a module argument
  # named `config` — which every nix-darwin/NixOS module gets — cannot shadow it.
  hostArgs = name: host: {
    _module.args = {
      host = {
        name = name;
        inherit (host)
          class
          system
          tags
          excludePrograms
          homeModules
          ;
      };
      user = config.user;
    };
  };

  mkDarwin =
    name: host:
    inputs.nix-darwin.lib.darwinSystem {
      inherit (host) system;
      modules = [
        (rootPath + "/hosts/${name}")
        inputs.determinate.darwinModules.default
        inputs.brew-nix.darwinModules.default
        inputs.home-manager.darwinModules.home-manager
        inputs.mac-app-util.darwinModules.default
        inputs.sops-nix.darwinModules.sops
        # Shared nix-darwin modules owned by modules/darwin.nix; both are
        # deferred modules that receive `host` / `user` as arguments.
        config.darwin.modules.identity
        config.darwin.modules.home
        (hostArgs name host)
      ]
      ++ host.extraModules;
    };

  # Every NixOS host: its own directory, sops-nix, Determinate Nix, the shared
  # NixOS modules (`config.nixos.modules.base` from modules/nixos-base.nix and
  # `config.nixos.modules.identity` from modules/identity.nix), then the
  # registry entry's `extraModules`.
  mkNixos =
    name: host:
    inputs.nixpkgs.lib.nixosSystem {
      inherit (host) system;
      modules = [
        (rootPath + "/hosts/${name}")
        inputs.sops-nix.nixosModules.sops
        # Determinate Nix replaces the upstream nix package + nix-daemon on
        # every NixOS host (enabled by default; nix.custom.conf keeps the
        # NixOS-generated settings).
        inputs.determinate.nixosModules.default
        config.nixos.modules.base
        config.nixos.modules.identity
        (hostArgs name host)
      ]
      ++ host.extraModules;
    };

  # Build every host of one class, keyed by host name.
  forClass =
    class: builder: lib.mapAttrs builder (lib.filterAttrs (_: host: host.class == class) config.hosts);
in
{
  config.flake.darwinConfigurations = forClass "darwin" mkDarwin;
  config.flake.nixosConfigurations = forClass "nixos" mkNixos;
}
