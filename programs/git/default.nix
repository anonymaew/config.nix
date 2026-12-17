# git — version control
# Owns the git identity (user.name, user.email, signing key) from options.user
{ ... }:
{
  flake.homeModules.git =
    {
      lib,
      pkgs,
      config,
      user,
      ...
    }:
    let
      # Self-hosted forge (Gitea/Forgejo on git.napatsc.com). Authenticated
      # over HTTPS with a personal access token — never SSH.
      forgeHost = "git.napatsc.com";
      forgeUser = "ns";
      # sops-nix decrypts the token at login to this path; the credential
      # helper reads it on demand so the plaintext token never enters the nix
      # store and there is no keychain dependency.
      forgeTokenFile = "${config.xdg.configHome}/sops-nix/secrets/git-napatsc-token";
    in
    {
      home.packages = with pkgs; [ delta ];

      sops.secrets.git-napatsc-token = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        sopsFile = ../../secrets/hosts/macair/macair.yaml;
        key = "git-napatsc-token";
        format = "yaml";
      };

      programs.git = {
        enable = true;
        # Identity comes from options.user (declared in modules/identity.nix)
        # and is merged into `settings`, which must stay an attrset so future
        # modules can still merge into it.
        # The credential helper is a LIST, which toGitINI renders as two
        # `helper` lines in order: the empty one resets any inherited helpers
        # (nixpkgs wires up osxkeychain on darwin) for this host, then the `!`
        # helper supplies the sops-backed token, so a stale keychain item can
        # never win. See gitcredentials(7).
        settings = {
          user = {
            name = user.fullName;
            email = user.email;
          };
          # git syntax highlight via delta
          core.pager = "delta";
          interactive.diffFilter = "delta --color-only";
          delta = {
            navigate = true; # use n and N to move between diff sections
            dark = true; # or light = true, or omit for auto-detection
            # VS Code "Dark+" palette. delta embeds bat's themes at compile
            # time, so only the bundled list is valid — check it with
            # `delta --list-syntax-themes` (arbitrary .tmTheme files are not
            # loadable: "[bat warning] Unknown theme, using default").
            syntax-theme = "Visual Studio Dark+";
          };
          merge.conflictStyle = "zdiff3";
          credential."https://${forgeHost}".helper = [
            ""
            "!f() { test \"$1\" = get && printf 'username=%s\\npassword=%s\\n' '${forgeUser}' \"$(cat ${forgeTokenFile})\"; }; f"
          ];
        };
        lfs.enable = true;
        signing = {
          key = user.pgpKey;
          signByDefault = true;
        };
      };
    };
}
