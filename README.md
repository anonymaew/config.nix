# `config.nix`

Declarative Nix, nix-darwin and NixOS configuration for my machines — a
**dendritic flake** built on **flake-parts**.

## Hosts

| Host | System | Role |
| --- | --- | --- |
| `macair` | `aarch64-darwin` | macOS laptop — desktop + dev + k8s tooling |
| `homelab-n150` | `x86_64-linux` | home server — k3s single-node server (node name stays `homelab`), podman, tailscale |
| `homelab-3070` | `x86_64-linux` | home server — k3s agent/worker on the NVMe box |
| `linode-us` | `x86_64-linux` | public VPS — nftables DNAT ingress proxy to the homelab traefik over tailscale |

## Architecture

The repository follows the **dendritic pattern**: there is no central
`configuration.nix` that wires everything together. Instead **every `.nix` file
is a flake-parts module** that publishes options and reads them back through
`config.*`. Within the flake, shared values travel through `config.*`; `user`
and `host` reach modules as module arguments wired at the boundary —
`modules/hosts.nix` injects both via `_module.args` for system configurations,
and for home-manager modules `modules/darwin.nix` passes `user` via
`extraSpecialArgs` and `host` via `_module.args`.

```text
.
├── flake.nix              # entry point — inputs + flake-parts.mkFlake
│                          #   imports home-manager.flakeModules.home-manager,
│                          #   ./hosts, ./modules, ./output.nix, ./programs
├── output.nix             # deploy-rs nodes derived from the registry
├── modules/               # feature modules (each is a flake-parts module)
│   ├── default.nix        # imports identity.nix, nixos-base.nix,
│   │                      #   darwin.nix, hosts.nix
│   ├── identity.nix       # single source of truth for config.user.*
│   ├── nixos-base.nix     # shared NixOS settings → config.nixos.modules.base
│   ├── darwin.nix         # shared nix-darwin modules + home-manager user wiring
│   └── hosts.nix          # derives flake.darwinConfigurations /
│                          #   flake.nixosConfigurations from config.hosts
├── programs/              # Home Manager modules, auto-discovered
│   ├── default.nix        # discovers programs/*/default.nix
│   ├── git/default.nix    # each exports flake.homeModules.<name>
│   ├── shell/default.nix
│   └── …                  # (git, shell, neovim, tmux, direnv, starship, …)
├── hosts/                 # the host registry + per-host config + hardware
│   ├── default.nix        # the registry — the ONLY list of machines (pure data)
│   ├── macair/
│   │   ├── default.nix    # hostname, nix/determinate, launchd, PAM, keyboard
│   │   ├── mac.nix        # macOS System Settings via nix-plist-manager (user scope)
│   │   └── snapshots/     # dock / menu bar / wallpaper plists
│   ├── homelab-n150/      # NixOS — k3s single-node server, podman, tailscale
│   ├── homelab-3070/      # NixOS — k3s agent, disko layout (installed by nixos-anywhere)
│   └── linode-us/         # NixOS — nftables DNAT ingress proxy
├── users/                 # Home Manager core for the primary user
│   └── napatsc/default.nix
├── secrets/               # SOPS-encrypted secrets, one dir per host (see secrets/README.md)
└── docs/                  # field guides and migration records
```

### How the pieces fit

- **`flake.nix`** evaluates everything with
  `flake-parts.lib.mkFlake`, pulls in `./hosts` (the registry), `./modules`,
  `./output.nix` and `./programs`, and declares the supported `systems`
  (`aarch64-darwin`, `x86_64-linux`).

- **The host registry is the single source of truth for machines.**
  `hosts/default.nix` declares `options.hosts` (`attrsOf` submodule: `class`
  `darwin`|`nixos`, `system`, `tags`, `excludePrograms`, `homeModules`,
  `extraModules`, and `deploy` = `null` or `{ hostname, sshUser, user,
  interactiveSudo, sshOpts }`) and holds all four machines as pure data.
  `modules/hosts.nix` derives `flake.darwinConfigurations` and
  `flake.nixosConfigurations` from `config.hosts` — one small `mkDarwin` and one
  small `mkNixos`, no host names in either — and injects the module arguments
  `host` (`name`, `class`, `system`, `tags`, `excludePrograms`, `homeModules`)
  and `user` into every host configuration, so nix-darwin/NixOS modules and
  home-manager modules can both take `host`. `output.nix` derives
  `flake.deploy.nodes` from the registry's `deploy` records (filtering out
  `null`); it only supplies the `profiles.system.path` activation path.

- **Identity** lives in exactly one place: `modules/identity.nix` declares
  `options.user` (`username`, `fullName`, `email`, `pgpKey`, `sshKey`). Every
  other layer consumes `config.user` (or the injected `user` argument) instead
  of repeating the values. The git identity (`programs.git.settings.user` and
  `programs.git.signing`) is owned by `programs/git/default.nix`, reading
  `user`.

- **Programs are auto-discovered.** Each program directory holds a
  `default.nix` exporting `flake.homeModules.<name>`. `programs/default.nix`
  uses `builtins.readDir` to find every directory that has a `default.nix`
  (skipping `skills`, which is consumed as a flake input) and imports it. The
  home-manager wiring in `modules/darwin.nix` pulls all of `self.homeModules`
  minus the host's `excludePrograms` into the home-manager user, so a new
  program needs **no edit anywhere else**. Every home-manager host gets every
  program by default; only the darwin hosts run home-manager today, so
  `excludePrograms` is a silent no-op on the three NixOS hosts. Excluding a
  program whose options a host's own files set (e.g. `services.comfyui.enableMlx`
  in `hosts/macair/mac.nix`, declared by `programs/comfyui/default.nix`) also
  means removing those references — otherwise `home-manager` evaluation fails
  with a missing-option error.

- **Shared NixOS boilerplate** lives in `modules/nixos-base.nix` and is exposed
  as the flake-parts option `config.nixos.modules.base` — nix settings,
  automatic garbage collection / store optimisation, locale, and the common
  server packages. Every server host includes it, so they stay consistent
  without copy-paste.

- **macOS System Settings** are declared in `hosts/macair/mac.nix` through
  [nix-plist-manager](https://github.com/SushyDev/nix-plist-manager) at **user
  (home-manager) scope**. `system.defaults` was removed on purpose so there is a
  single writer per plist. See [`docs/macos-plist.md`](docs/macos-plist.md) for
  the option map, snapshot workflow and rollback.

- **Per-host wiring** stays in `hosts/<name>/`. `modules/darwin.nix` keeps
  only the host-agnostic nix-darwin modules (`config.darwin.modules.identity`)
  and the home-manager wiring as the deferred module
  `config.darwin.modules.home`; each host's home-manager files come from the
  registry's `homeModules` field (e.g. `mac.nix` on `macair`). The remote
  hosts' deploy facts (hostname, ssh user, sudo) live in the registry's
  `deploy` record, not in `output.nix`.
  `programs/<name>/` modules can read `host.tags`, `host.class`,
  `host.excludePrograms` and `host.homeModules` directly.

- **k3s node names match the OS names.** `homelab-n150` runs kubelet with
  `--node-name=homelab-n150`, so `kubectl get nodes` shows `homelab-n150` and
  `homelab-3070`. (Before the rename the node was pinned to `homelab` because
  local-path PV `nodeAffinity` is immutable; the PVs were recreated with
  `services/local-path-storage/migrate-pvs-node-name.sh` in homelab-helm.)

## Adding a program

1. Create `programs/myprogram/default.nix` exporting
   `flake.homeModules.myprogram`:

   ```nix
   { ... }: {
     flake.homeModules.myprogram =
       { pkgs, ... }: {
         # Home Manager options here
         programs.myprogram = {
           enable = true;
           # ...
         };
       };
   }
   ```

2. `git add programs/myprogram/default.nix`

That's it — `programs/default.nix` discovers it and the home-manager wiring in
`modules/darwin.nix` imports the module automatically. To keep it off a machine,
add its name to that host's `excludePrograms` in `hosts/default.nix` — every
other home-manager host still gets it with no edit. Only darwin hosts run
home-manager today (the NixOS hosts have none, so `excludePrograms` does nothing
there), and excluding a program also means removing references to its options
from that host's own files under `hosts/<name>/` — e.g. `hosts/macair/mac.nix`
sets `services.comfyui.enableMlx`, which `programs/comfyui/default.nix` declares,
so excluding `comfyui` on macair without deleting that line breaks evaluation.
Validate with `nix flake check` and apply with `sudo darwin-rebuild switch --flake .`.

> `programs/skills/` is the exception: it has its own `flake.nix` and is
> consumed as the `agent-skills` flake input, not imported directly.

## Adding a host

1. Create the host directory, e.g. `hosts/myhost/default.nix` (plus
   `hardware-configuration.nix` for a NixOS host).
2. Add ONE entry to `config.hosts` in `hosts/default.nix`: `class` (`darwin` or
   `nixos`), `system`, optional `tags`. Extra system modules go in
   `extraModules` (e.g. disko on `homelab-3070`); extra home-manager files go
   in `homeModules` (e.g. `mac.nix` on `macair`). A `deploy` record
   (`hostname`, `sshUser`, `user`, `interactiveSudo`, plus `sshOpts` when
   needed) is for **NixOS** hosts today: `output.nix` resolves the deploy-rs
   activation path from `flake.nixosConfigurations.<name>`, so a darwin host
   must leave `deploy = null` (macair is rebuilt locally with `darwin-rebuild`;
   a deploy record on a darwin host fails to evaluate).
3. `git add` the new/changed files, run `nix flake check`, then deploy.

Nothing else needs editing: `modules/hosts.nix` derives
`flake.darwinConfigurations` and `flake.nixosConfigurations` from the registry,
and `output.nix` derives `flake.deploy.nodes` from the `deploy` records.

A new **darwin** host inherits all 17 home-manager programs, so its
`hosts/<name>/default.nix` must set `brew-nix.enable = true` (the `brewCasks`
overlay used by `programs/ghostty` and `programs/herdr`) and
`nixpkgs.config.allowUnfree = true` (`steam-unwrapped` and friends in
`users/napatsc/default.nix`) — both are set in `hosts/macair/default.nix`.
Without them evaluation fails inside a program/user module with an error that
points at `programs/*`, not at the missing host setting.

## Deployment

Always `git add` new or modified files first — Nix flakes read from the Git
index, not the working tree.

On macair (apply locally):

```sh
sudo darwin-rebuild switch --flake .
```

Deploy to the remote hosts with deploy-rs:

```sh
nix run github:serokell/deploy-rs -- .#homelab-n150
nix run github:serokell/deploy-rs -- .#homelab-3070
nix run github:serokell/deploy-rs -- .#linode-us
```

Validate the tree without building or activating anything:

```sh
nix flake check
```

## Install on darwin from scratch

1. install determinate-nix
2. change hostname
3. install xcode (getting git)
4. first `darwin-rebuild switch`

   <details>
   <summary>Linux builder: upstream <code>linux-builder-vz</code> (no bootstrap builder needed)</summary>

   [`darwin.linux-builder-vz`](https://github.com/NixOS/nixpkgs/blob/master/doc/packages/darwin-builder.section.md) (nixpkgs [PR #544193](https://github.com/NixOS/nixpkgs/pull/544193), Hydra-cached)
   runs the NixOS builder guest on Apple's Virtualization.framework via
   [pkgs.vzvm](https://github.com/applicative-systems/vzvm): `aarch64-linux` natively,
   `x86_64-linux` via Rosetta (with a working `/dev/kvm` via nested virtualization, so
   `nixos-test` still works). Since it's cached, a fresh install needs no intermediate
   builder — the old cpick/nix-rosetta-builder bootstrap dance is gone.

   **Prereq**: Rosetta 2 — check with `/usr/bin/arch -x86_64 /usr/bin/true` or install
   with `softwareupdate --install-rosetta`. (macOS 27 includes Linux-VM Intel translation
   natively, so on 27 the check always passes.)

   Enablement in `hosts/macair/default.nix` — Determinate's module wires up the launchd
   daemon, the `ssh_config.d` alias and the `/etc/nix/machines` entry itself (nix-darwin's
   own `nix.linux-builder` would require `nix.enable = true`):

   ```nix
   determinateNix = {
     enable = true;
     distributedBuilds = true;
     nixosVmBasedLinuxBuilder = {
       enable = true;
       hostName = "linux-builder";           # ssh alias + machines hostname
       package = pkgs.darwin.linux-builder-vz;
       systems = [ "aarch64-linux" "x86_64-linux" ];
       maxJobs = 8;
       speedFactor = 1;
       supportedFeatures = [ "benchmark" "big-parallel" "kvm" "nixos-test" ];
     };
   };
   ```

   Then `git add` everything and switch:

   ```sh
   sudo darwin-rebuild switch --flake .
   ```

   Verify both platforms route to `ssh-ng://builder@linux-builder`:

   ```sh
   nix build --impure --expr 'with builtins.getFlake "nixpkgs";
     legacyPackages.x86_64-linux.runCommand "probe" { } "uname -m > \"$out\""' && cat result
   # expect: x86_64   (also verify `aarch64-linux` -> aarch64)
   ```

   **VMs are on-demand**: the repo adds an `org.nixos.linux-builder-idle-stop`
   launchd timer that bootouts the builder daemon after 15 minutes without a
   connection, and an ssh `ProxyCommand` that re-bootstraps it on the next build
   (the first build after idle pays a ~30–60s cold boot).

   **Migrating from cpick/nix-rosetta-builder**: remove the flake input, its
   module entry in `modules/hosts.nix` (the shared darwin module list) and the old
   `nix-rosetta-builder` block, then switch
   (the old launchd daemon plist is removed by the switch). Leftover state to clean up:

   ```sh
   sudo rm -rf /var/lib/rosetta-builder
   # service account created by the old module:
   sudo dscl . -delete /Users/_nixrosettabuilder   # if present
   sudo dscl . -delete /Groups/nixrosettabuilder   # if present
   ```

   </details>

5. uninstall xcode

## Migration checklist

- **Important**: secret keys
  - [ ] sops keys in `~/.config/sops`
  - [ ] GPG keys (export as ascii and reimport)
  - [ ] SSH key `~/.ssh/`
  - [ ] kube config `~/.kube`
- **Data**
  - [ ] Zen history/sessions/cookies
  - [ ] pi-coding-agent sessions at `~/.local/share/pi/agent/sessions` (pi's
        `PI_CODING_AGENT_DIR`, see `programs/pi/default.nix`)
  - [ ] tmux (resurrect) sessions at `~/.local/share/tmux/resurrect/last`

## Docs

- [`AGENTS.md`](AGENTS.md) — working notes for AI agents on this repo
- [`docs/macos-plist.md`](docs/macos-plist.md) — macOS System Settings → nix-plist-manager migration
- [`docs/install-nixos-on-linode.md`](docs/install-nixos-on-linode.md) — in-place NixOS install on the Linode VPS
- [`docs/control-plane-migration.md`](docs/control-plane-migration.md) — k3s control-plane move (hetzner → homelab; the host is now `homelab-n150`)
- [`docs/install-nixos-on-homelab-3070.md`](docs/install-nixos-on-homelab-3070.md) — disko + nixos-anywhere install of the second k3s node
