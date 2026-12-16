# darwin — shared nix-darwin modules and the home-manager user wiring.
#
# Host-agnostic: every darwin host comes from the registry (hosts/default.nix)
# and is built by modules/hosts.nix. Host facts arrive as ordinary module
# arguments — `host` = { name; class; system; tags; excludePrograms;
# homeModules; } (injected by `hostArgs` there, so nothing below reads the
# registry back) and `user` (modules/identity.nix) — so both system modules and
# home-manager modules can take them.
{
  self,
  inputs,
  config,
  lib,
  ...
}:
let
  rootPath = ../.;

  # Flake-parts-side inputs of the deferred `config.darwin.modules.home`
  # module below. Bound here, outside the lambda, so that naming `config` in
  # its arguments can never shadow them with the nix-darwin config.
  homeFragments = lib.attrValues config.home.modules;
  homePrograms = self.homeModules;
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
  # `host` and `user` are the only module arguments this takes; everything
  # flake-level it needs is bound in the `let` above.
  config.darwin.modules.home =
    { host, user, ... }:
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
          ++ map (f: rootPath + "/hosts/${host.name}/${f}") host.homeModules
          # Identity fragments (`homeFragments`, i.e. config.home.modules) and
          # the auto-discovered programs (flake.homeModules) minus this host's
          # `excludePrograms` — all programs by default, no per-program listing
          # anywhere.
          ++ homeFragments
          ++ lib.attrValues (removeAttrs homePrograms host.excludePrograms);
        };
      };
    };
}
