# nixos — NixOS host configurations.
#
# Every NixOS host is derived from the registry in hosts/default.nix by
# modules/hosts.nix: its own directory `hosts/<name>/`, sops-nix, Determinate
# Nix, the shared `config.nixos.modules.base` (modules/nixos-base.nix) and
# `config.nixos.modules.identity` (modules/identity.nix), plus whatever
# `extraModules` the registry entry adds. Nothing host-specific belongs here.
#
# Notes that used to sit next to the hardcoded host list:
#  - Determinate Nix replaces the upstream nix package + nix-daemon on every
#    NixOS host (enabled by default; nix.custom.conf keeps the NixOS-generated
#    settings).
#  - homelab-n150's k8s node name matches its OS name (--node-name). The
#    local-path PVs were recreated with nodeAffinity=homelab-n150 when the node
#    was renamed; see homelab-helm/services/local-path-storage/
#    migrate-pvs-node-name.sh.
#  - homelab-3070's disko module only partitions on the nixos-anywhere install;
#    on a deployed system it is inert (its fileSystems come from
#    hosts/homelab-3070/disk-config.nix).
{ ... }:
{
}
