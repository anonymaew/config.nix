# darwin — shared nix-darwin modules and the home-manager user wiring.
#
# Host-agnostic: every darwin host comes from the registry (hosts/default.nix)
# and is built by modules/hosts.nix. Host facts arrive as ordinary module
# arguments: `host` = { name; class; system; tags; } (see hostArgs there) and
# `user` (modules/identity.nix), so both system modules and home-manager
# modules can take them.
{
  self,
  inputs,
  config,
  lib,
  ...
}:
let
  rootPath = ../.;
in
{
  # ── nix-darwin modules ─────────────────────────────────────────────
  options.darwin.modules = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.deferredModule;
    default = { };
    description = "nix-darwin modules";
  };

  # ── User creation for nix-darwin ───────────────────────────────────
  config.darwin.modules.identity = { user, pkgs, ... }: {
    users.users.${user.username} = {
      name = "${user.username}";
      home = "/Users/${user.username}";
      shell = pkgs.zsh;
    };
    system.primaryUser = user.username;
  };

  # ── Home-manager wiring (deferred; per-host via `host`) ────────────
  config.darwin.modules.home =
    { host, user, ... }:
    let
      # The registry entry for this host (hosts/default.nix). `host` carries
      # only the description ({ name; class; system; tags; }); the
      # home-manager selection fields stay in the registry.
      entry = config.hosts.${host.name};
    in
    {
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        extraSpecialArgs = {
          inherit user;
        };
        users."${user.username}" = {
          # `user` arrives via extraSpecialArgs (home-manager modules); `host`
          # is injected here so home-manager modules can take it too.
          _module.args.host = host;
          imports = [
            inputs.sops-nix.homeManagerModules.sops
            (rootPath + "/users/${user.username}")
            inputs.mac-app-util.homeManagerModules.default
            inputs.agent-skills.homeManagerModules.default

            # macOS System Settings (user scope): declares
            # programs.nix-plist-manager.options in the host's mac.nix
            inputs.nix-plist-manager.homeManagerModules.default
          ]
          # Per-host home-manager files, from the registry (`homeModules`):
          # e.g. hosts/<name>/mac.nix for a Mac host.
          ++ map (f: rootPath + "/hosts/${host.name}/${f}") entry.homeModules
          # Identity fragments (config.home.modules) and the auto-discovered
          # programs (flake.homeModules) minus this host's `excludePrograms`
          # — all programs by default, no per-program listing anywhere.
          ++ lib.attrValues config.home.modules
          ++ lib.attrValues (removeAttrs self.homeModules entry.excludePrograms);
        };
      };
    };
}
