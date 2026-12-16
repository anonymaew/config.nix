# AGENTS.md

Guide for AI agents working on this Nix configuration repository.

## Quick Start

This is a **dendritic Nix configuration** using **flake-parts**. Shared values flow through `config.*`. The only module arguments injected from outside the module system are `user` and `host`, both wired in `modules/hosts.nix` — see [Boundary rule](#boundary-rule).

```sh
# Validate configuration
nix flake check

# Apply changes on macair
sudo darwin-rebuild switch --flake .

# Deploy to remote hosts (root SSH, non-interactive)
nix run github:serokell/deploy-rs -- .#homelab-n150
nix run github:serokell/deploy-rs -- .#homelab-3070
nix run github:serokell/deploy-rs -- .#linode-us
```

**Important:** Always `git add` new/modified files before running `darwin-rebuild`. Nix flakes read from the Git index, not the working tree.

## Architecture

```text
.
├── flake.nix              # Entry point — imports ./hosts (registry), ./modules, ./output.nix, ./programs
├── output.nix             # deploy-rs nodes derived from the host registry
├── modules/               # Feature modules (flake-parts)
│   ├── identity.nix       # User identity options + deferredModule for HM/nixos
│   ├── nixos-base.nix     # Shared NixOS base (config.nixos.modules.base)
│   ├── darwin.nix         # Shared nix-darwin modules + home-manager user wiring
│   ├── hosts.nix          # Derives flake.darwinConfigurations / flake.nixosConfigurations from config.hosts
│   └── default.nix        # Imports all modules
├── programs/              # Program modules (auto-discovered, each exports flake.homeModules.<name>)
│   ├── default.nix        # Auto-discovers all program directories
│   ├── git/               # Git tool config (identity + signing, delta, pager, merge style, lfs)
│   ├── shell/             # Zsh + conditional aliases/session vars
│   ├── skills/            # Agent skills (has own flake.nix, consumed as input)
│   └── … (17 active program dirs)
├── hosts/                 # Host registry + host configurations
│   ├── default.nix        # THE host registry — the only list of machines (pure data)
│   ├── macair/default.nix               # Darwin config (nix, launchd, PAM, hostname)
│   ├── macair/mac.nix                   # macOS System Settings via nix-plist-manager (user scope, HM)
│   ├── macair/plist-options.nix         # bare options tree, for `--against` diffs
│   ├── macair/snapshots/                # dock contents, menu bar layout, wallpaper plists
│   ├── homelab-n150/default.nix         # NixOS config (k3s server, podman, tailscale)
│   ├── homelab-3070/default.nix         # NixOS config (k3s agent, disko layout)
│   ├── homelab-3070/disk-config.nix     # disko partitioning (destructive, nixos-anywhere only)
│   └── linode-us/default.nix            # NixOS config (nftables ingress proxy)
├── users/napatsc/         # HM core (packages, SMB mount, sops)
└── secrets/               # SOPS-nix secrets
```

## Key Concepts

### Dendritic Pattern

Values share through **let bindings** and **flake-parts options**. The only exceptions are `user` and `host`, injected as module arguments at the boundary (see [Boundary rule](#boundary-rule)).

- User identity → `modules/identity.nix` defines `options.user.*`; the git identity is owned by `programs/git/default.nix` (it reads the `user` argument)
- Lower-level modules use `deferredModule` type
- Configurations read from `config.*`

### Host Registry

`hosts/default.nix` is the **single source of truth** for machines: `options.hosts`
(`attrsOf` submodule) declares per-host `class` (`darwin`|`nixos`), `system`,
`tags`, `excludePrograms`, `homeModules`, `extraModules`, and `deploy` (`null`
or `{ hostname, sshUser, user, interactiveSudo, sshOpts }`). `config.hosts` holds
all four machines as pure data — nothing else names a host.

`modules/hosts.nix` derives `flake.darwinConfigurations` and
`flake.nixosConfigurations` from `config.hosts` (one small `mkDarwin`, one small
`mkNixos`) and injects `host` = `{ name; class; system; tags; excludePrograms;
homeModules; }` plus `user` into every host configuration via `_module.args`, so
both system modules and home-manager modules can take `host`. `output.nix`
derives `flake.deploy.nodes` from the registry's `deploy` records (filtering out
`null`) and only supplies the `profiles.system.path` activation path.

Per-host program opt-out: `modules/darwin.nix` imports `self.homeModules` minus
the host's `excludePrograms` (via `removeAttrs`; empty on all four hosts today,
so every program lands everywhere by default). To keep a program off one machine,
add its name to that host's `excludePrograms` in `hosts/default.nix`.

### Boundary rule

Shared values live in flake-parts `config.*`. `user` and `host` reach system and
home-manager modules as module arguments injected in `modules/hosts.nix`: `user`
via `_module.args` for system modules and via `extraSpecialArgs` for
home-manager modules (`host` is added to the home-manager user module's
`_module.args` in `modules/darwin.nix`). Nothing else should use `specialArgs`
or `extraSpecialArgs`.

### flake-parts Modules

Every file is a flake-parts module. Programs export `flake.homeModules.<name>` which are automatically merged by flake-parts.

### Auto-Discovery

`programs/default.nix` automatically discovers all program directories. To add a new program:

1. Create `programs/<name>/default.nix`
2. Export `flake.homeModules.<name>` (see existing programs for structure)
3. Done — auto-discovery picks it up

To keep a program off a machine, add its name to that host's `excludePrograms` in
`hosts/default.nix`; every other host still gets it.

Exception: `programs/skills/` has its own `flake.nix` and is consumed as a flake input, not a direct import.

## Adding a New Program

Create `programs/myprogram/default.nix`:

```nix
{ ... }: {
  flake.homeModules.myprogram = { pkgs, ... }: {
    # Home Manager options here
    programs.myprogram = {
      enable = true;
      # ...
    };
  };
}
```

Then `git add` and test with `nix flake check` + `darwin-rebuild switch --flake .`.

## Hosts

| Host | Type | Description |
| ------ | ------ | ------------- |
| macair | Darwin | macOS laptop — 17 programs (desktop + dev + k8s) |
| homelab-n150 | NixOS | Home server — k3s server (k8s node name `homelab-n150`), podman, tailscale |
| homelab-3070 | NixOS | Home server — k3s agent/worker, NVMe box (install process: docs/install-nixos-on-homelab-3070.md) |
| linode-us | NixOS | Linode VPS — minimal hardened server (install process: docs/install-nixos-on-linode.md) |

**k3s node names match the OS names.** `homelab-n150` runs kubelet with
`--node-name=homelab-n150`; `kubectl get nodes` shows `homelab-n150` and
`homelab-3070`. The embedded etcd member name (`homelab-36fb7d02`) is stored in
`/var/lib/rancher/k3s/server/db/etcd/name` and is independent of the node name.

## Adding a New Host

1. Create `hosts/<name>/default.nix` (plus `hardware-configuration.nix` for a NixOS host).
2. Add ONE entry to `config.hosts` in `hosts/default.nix`: `class` (`darwin` or
   `nixos`), `system`, optional `tags`, and — for a remote host — the `deploy`
   record (`hostname`, `sshUser`, `user`, `interactiveSudo`, plus `sshOpts` when
   needed). Extra system modules go in `extraModules` (e.g. disko on
   `homelab-3070`); extra home-manager files go in `homeModules` (e.g. `mac.nix`
   on `macair`).
3. `git add`, `nix flake check`, then `darwin-rebuild` / `deploy-rs`.

Nothing else needs editing: `modules/hosts.nix` derives both
`flake.darwinConfigurations` and `flake.nixosConfigurations` from the registry,
and `output.nix` derives `flake.deploy.nodes` from the `deploy` records.

## Common Tasks

### Disable a program

Add its name to `excludePrograms` on the host entry in `hosts/default.nix` (keeps
it for the other hosts). To remove it everywhere, delete the directory or remove
it from `programs/default.nix` — auto-discovery won't pick it up.

### Update a program

Edit `programs/<name>/default.nix`. Run `darwin-rebuild switch --flake .` to apply.

### Add host-specific config

Edit `hosts/<name>/default.nix`. Host configs read from `config.*` (dendritic pattern).

### Change a macOS System Setting (macair)

System Settings are declared in `hosts/macair/mac.nix` through `nix-plist-manager`
(home-manager/user scope) — `system.defaults` was removed on purpose, so there is
a single writer per plist. Options are named after the System Settings UI; see
`docs/macos-plist.md` for the migration map, snapshot workflow and rollback.

```sh
# what differs from the file after a change in System Settings
nix run github:SushyDev/nix-plist-manager/v3.0.0#current -- \
  --scope user --against hosts/macair/plist-options.nix
# re-capture an arranged snapshot (dock / menu bar / wallpaper)
nix run github:SushyDev/nix-plist-manager/v3.0.0#capture -- applications.systemSettings.menuBar.layout hosts/macair/snapshots/layout
```

`--against` takes `plist-options.nix`, not `mac.nix`: it imports its argument
and reads option paths from the root, and `mac.nix` is a home-manager module
where that tree lives under `programs.nix-plist-manager.options`. Handing it
`mac.nix` makes every lookup miss, so it reports all ~126 readable settings as
differing.

Key repeat, input sources and the menu bar layout only take effect in a new session.
`system.keyboard.remapCapsLockToEscape` is *not* covered upstream and stays in
`hosts/macair/default.nix`.

### Debug issues

```sh
# Check for syntax/evaluation errors
nix flake check

# See what the flake produces
nix flake show

# Build a specific output (dry run)
nix build .#darwinConfigurations.macair.system
```

## Common Errors

| Error | Cause | Fix |
| ------- | ------- | ----- |
| `Path '...' does not exist in Git repository` | File not `git add`ed | `git add <path>` |
| `option ... was accessed but has no value defined` | Module accesses unset config | Check option deps, provide default |
| `option defined multiple times` | Same undeclared flake output | Use declared option (like `flake.homeModules`) |
| `attribute 'pkgs' missing` | `pkgs` outside `perSystem` | Keep `pkgs`-dependent logic inside HM module args |

## File Conventions

- **Programs**: Each directory has `default.nix` exporting `flake.homeModules.<name>`
- **Modules**: Each file is a flake-parts module in `modules/` (there is no `modules/nixos.nix`; config sets come from `modules/hosts.nix`)
- **Hosts**: `hosts/default.nix` is the registry — one entry per machine; each host also has `hosts/<name>/default.nix`
- **Secrets**: SOPS-nix in `secrets/`, referenced via `../../secrets` in host configs

## Tips

- `nix flake check` validates Nix expressions but doesn't build or activate
- Always test with `darwin-rebuild switch --flake .` on the actual machine
- The skills directory (`programs/skills/`) is special — it's a flake input, not a regular program
- `sketchybar` is deactivated but kept in `programs/sketchybar/` — uncomment to reactivate
