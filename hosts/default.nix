# hosts — the host registry: the ONLY list of machines in this repo.
#
# This file is pure data. Everything else is derived from it:
#   - modules/hosts.nix  → flake.darwinConfigurations / flake.nixosConfigurations
#   - output.nix         → flake.deploy.nodes (from `deploy`)
#   - modules/darwin.nix → per-host home-manager module list (from `homeModules`
#                          and `excludePrograms`)
#
# Adding a machine = one entry here + one directory `hosts/<name>/`.
{ lib, inputs, ... }:
let
  deployType = lib.types.submodule {
    options = {
      hostname = lib.mkOption {
        type = lib.types.str;
        description = "Address deploy-rs connects to (stable tailnet/public IP).";
      };
      sshUser = lib.mkOption {
        type = lib.types.str;
        description = "User deploy-rs SSHes as.";
      };
      user = lib.mkOption {
        type = lib.types.str;
        description = "User deploy-rs activates the profile as on the target.";
      };
      interactiveSudo = lib.mkOption {
        type = lib.types.bool;
        description = "Whether the remote activation needs an interactive sudo prompt.";
      };
      sshOpts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Extra ssh(1) options passed to deploy-rs.";
      };
    };
  };

  hostType = lib.types.submodule (
    { name, ... }: {
      options = {
        class = lib.mkOption {
          type = lib.types.enum [
            "darwin"
            "nixos"
          ];
          description = "Which system configuration set ${name} belongs to.";
        };
        system = lib.mkOption {
          type = lib.types.str;
          description = "Nix system string for ${name} (e.g. aarch64-darwin, x86_64-linux).";
        };
        tags = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "Free-form host capabilities/roles (\"gui\", \"server\", \"k8s\", …).";
        };
        excludePrograms = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            Auto-discovered home-manager programs (flake.homeModules.<name>) this
            host must NOT get. Empty = every program (the zero-touch default).
          '';
        };
        homeModules = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            File names relative to hosts/${name}/ imported into the host's
            home-manager user module (e.g. "mac.nix").
          '';
        };
        extraModules = lib.mkOption {
          type = lib.types.listOf lib.types.deferredModule;
          default = [ ];
          description = "Extra system modules appended to ${name}'s configuration.";
        };
        deploy = lib.mkOption {
          type = lib.types.nullOr deployType;
          default = null;
          description = "deploy-rs node record; null = not deployed remotely.";
        };
      };
    }
  );
in
{
  options.hosts = lib.mkOption {
    type = lib.types.attrsOf hostType;
    default = { };
    description = "Every machine this flake builds, as data.";
  };

  config.hosts = {
    macair = {
      class = "darwin";
      system = "aarch64-darwin";
      tags = [
        "gui"
        "dev"
        "laptop"
      ];
      # macOS System Settings live in the home-manager user module.
      homeModules = [ "mac.nix" ];
      # Rebuilt locally with darwin-rebuild, never deployed.
      deploy = null;
    };

    # NOTE: homelab-n150's k8s node name matches its OS name (--node-name).
    # The local-path PVs were recreated with nodeAffinity=homelab-n150 when the
    # node was renamed; see homelab-helm/services/local-path-storage/
    # migrate-pvs-node-name.sh.
    homelab-n150 = {
      class = "nixos";
      system = "x86_64-linux";
      tags = [
        "server"
        "k8s"
      ];
      deploy = {
        # Stable tailnet IP, not MagicDNS: `homelab`/`homelab-n150` name
        # resolution must not be in the path when the box is redeployed.
        hostname = "100.89.132.36";
        interactiveSudo = false;
        # Root key auth is declared in hosts/homelab-n150/default.nix and is
        # installed on the live box; this removes the sudo prompt from deploys.
        sshUser = "root";
        user = "root";
      };
    };

    # Second k3s node. Installed by nixos-anywhere; the tailnet IP is stable
    # per node key, so no MagicDNS dependency is needed to reach it.
    homelab-3070 = {
      class = "nixos";
      system = "x86_64-linux";
      tags = [
        "server"
        "k8s"
      ];
      # disko only partitions on the nixos-anywhere install; on a deployed
      # system it is inert (the host's fileSystems come from
      # hosts/homelab-3070/disk-config.nix).
      extraModules = [ inputs.disko.nixosModules.disko ];
      # excludePrograms is for deliberate host choices; darwin-only programs no-op on Linux.
      excludePrograms = [ "k9s" ];
      deploy = {
        hostname = "100.83.20.73";
        interactiveSudo = false;
        sshOpts = [
          "-o"
          "StrictHostKeyChecking=accept-new"
        ];
        sshUser = "root";
        user = "root";
      };
    };

    # No DNS name yet — deploy against the Linode's public IP.
    linode-us = {
      class = "nixos";
      system = "x86_64-linux";
      tags = [
        "server"
        "ingress"
      ];
      excludePrograms = [ "k9s" ];
      deploy = {
        hostname = "45.33.39.244";
        interactiveSudo = true;
        # Deploy as root (declared in hosts/linode-us/default.nix): napatsc has
        # no password/sudo setup, so non-interactive deploy-rs can't su to
        # root. Switch to "napatsc" only if sudo access is configured for it.
        sshUser = "root";
        user = "root";
      };
    };
  };
}
