{
  config,
  lib,
  pkgs,
  ...
}:
{
  home = {
    username = "napatsc";
    stateVersion = "26.05";
  };

  xdg.enable = true;

  home.packages =
    with pkgs;
    [
      ansible
      bun
      go
      nodejs_latest
      pandoc
      php
      phpstan
      php84Packages.composer
      rustup
      typst
      uv
      btop
      curlFull
      docker-compose
      eza
      fastfetch
      ffmpeg
      fzf
      imagemagick
      inetutils
      just
      kubectl
      kubernetes-helm
      lazygit
      parallel
      podman
      ripgrep
      rsync
      smartmontools
      uutils-coreutils-noprefix
      wget
      wireguard-tools
      yt-dlp
      android-tools
    ]
    ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin (
      with pkgs;
      [
        # Fonts
        inter
        jetbrains-mono
        nerd-fonts.jetbrains-mono
        nerd-fonts.symbols-only
        noto-fonts

        # GUI apps via brew-nix
        brewCasks.audacity
        brewCasks.bitwarden
        brewCasks.comfy
        brewCasks.gimp
        brewCasks.helium-browser
        inkscape
        libreoffice-bin
        localsend
        brewCasks.markdown-preview
        mpv-unwrapped
        brewCasks.obs
        brewCasks.stats
        steam-unwrapped
        # brewCasks.tailscale-app

        brewCasks.slack
        brewCasks.zen
        zoom-us
        # zotero
      ]
    );

  # SMB mount for k3s network storage (SMB NodePort 30445 -> pod port 445) at
  # a hidden, purpose-built mount root. Credentials: user `samba`, password
  # from sops (no keychain dependency; mount_smbfs -N does not consult it on
  # this macOS, so the script injects the password itself). The agent polls
  # continuously so a mount lost to sleep/wake or a k3s restart is
  # re-established, not just retried once at login.
  launchd.agents.smb-code-stash = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      Label = "com.napatsc.smb-code-stash";
      ProgramArguments = [
        "/bin/sh"
        "-c"
        ''
          mountpoint="${config.home.homeDirectory}/.mnt/code-stash"
          secret="${config.home.homeDirectory}/.config/sops-nix/secrets/smb-password"
          log="/tmp/smb-code-stash.log"
          mkdir -p "$mountpoint"
          last_state=""
          while :; do
            if mount | grep -q "$mountpoint"; then
              if [ "$last_state" != "up" ]; then
                echo "$(date +%F_%T) mount UP" >> "$log"
                last_state=up
              fi
            else
              pw="$(/bin/cat "$secret" 2>/dev/null | /usr/bin/tr -d "\n")"
              # Pinned to the stable tailnet IP: a bare `homelab` could fall
              # through to the old Alpine box (192.168.1.194).
              if [ -n "$pw" ] && /sbin/mount_smbfs "//samba:''${pw}@100.89.132.36:30445/code-stash" "$mountpoint"; then
                if [ "$last_state" != "up" ]; then
                  echo "$(date +%F_%T) mounted" >> "$log"
                  last_state=up
                fi
              else
                if [ "$last_state" != "down" ]; then
                  echo "$(date +%F_%T) code-stash host unreachable, retrying..." >> "$log"
                  last_state=down
                fi
              fi
            fi
            sleep 30
          done
        ''
      ];
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/tmp/smb-code-stash.log";
      StandardErrorPath = "/tmp/smb-code-stash.log";
    };
  };

  sops.secrets.smb-password = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    sopsFile = ../../secrets/hosts/macair/macair.yaml;
  };

  sops.age.keyFile = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "${config.home.homeDirectory}/.config/sops/age/keys.txt";
}
