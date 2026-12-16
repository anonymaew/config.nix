# output — flake outputs (deploy-rs only)
# nix-darwin and NixOS configurations are built by modules/hosts.nix from the
# host registry in hosts/default.nix
{
  self,
  inputs,
  config,
  lib,
  ...
}:
let
  # x86_64-linux: deploy-rs' activation scripts run on the (Linux) targets, so
  # the overlay has to come from a Linux nixpkgs regardless of the host platform.
  deployPkgs = (inputs.nixpkgs.legacyPackages.x86_64-linux).extend (
    final: prev: {
      deploy-rs = {
        inherit (prev) deploy-rs;
        lib = inputs.deploy-rs.lib.x86_64-linux;
      };
    }
  );

  # Per-node deploy facts (hostname, sshUser, user, interactiveSudo, sshOpts)
  # live in the host registry in hosts/default.nix — this only projects them
  # into deploy-rs node records. A registry entry with `deploy = null` is not
  # deployed remotely and gets no node (the `deploy != null` test short-circuits
  # before the class guard, so undeployed darwin hosts evaluate fine).
  deployNodes =
    lib.mapAttrs'
      (
        name: host:
        lib.nameValuePair name (
          {
            inherit (host.deploy) hostname interactiveSudo;
            # sshUser/user describe the remote profile, so they nest inside
            # profiles.system rather than sitting at the node level.
            profiles.system = {
              inherit (host.deploy) sshUser user;
              path = deployPkgs.deploy-rs.lib.activate.nixos self.nixosConfigurations.${name};
            };
          }
          # sshOpts defaults to [ ]: emit the key only when the registry sets
          # options, so hosts without sshOpts carry no key in the node record.
          // lib.optionalAttrs (host.deploy.sshOpts != [ ]) {
            inherit (host.deploy) sshOpts;
          }
        )
      )
      (
        lib.filterAttrs (
          name: host:
          host.deploy != null
          # Fail loudly instead of with "attribute 'nixosConfigurations.<name>' missing":
          # the node's activation path is resolved from self.nixosConfigurations, so
          # a deploy record on a non-NixOS host cannot work.
          && lib.throwIf (host.class != "nixos") (
            "hosts/default.nix: host '${name}' has class = \"${host.class}\" but sets `deploy`; "
            + "output.nix derives deploy nodes from self.nixosConfigurations.${name}, "
            + "so only NixOS hosts can be deployed"
          ) true
        ) config.hosts
      );
in
{
  perSystem = { pkgs, ... }: {
    formatter = pkgs.nixfmt;
  };

  flake = {
    deploy.nodes = deployNodes;
  };
}
