{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.dreaming.work;
in {
  options.dreaming.work.enable = lib.mkEnableOption "work (Neuralink) tooling: AI gateway + internal CA";

  config = lib.mkIf cfg.enable {
    home-manager.users.dreamingcodes.imports = [../../home/work.nix];

    # Work repos commit .claude/settings.json that targets the AI gateway
    # directly; managed settings keep Claude Code on CPA's prefixed models.
    environment.etc."claude-code/managed-settings.json".source =
      config.home-manager.users.dreamingcodes.dreaming.cliProxyApi.claudeManagedSettings;

    # Neuralink Internal Root CA. The cert lives in this repo under
    # secrets/certs/ encrypted at rest with git-crypt; the working tree holds
    # the decrypted PEM, so security.pki bakes it into the system CA bundle at
    # build time (no --impure needed).
    # The git-crypt'd secrets/work/system.nix is imported per host in
    # flake-modules/hosts.nix, never here: every host evaluates this file,
    # and hosts without the git-crypt key would fail to parse the ciphertext.
    security.pki.certificateFiles = [
      ../../secrets/certs/neuralink-internal-root-ca.crt
    ];

    services.tailscale = {
      enable = true;
      extraSetFlags = ["--operator=dreamingcodes"];
    };

    # Keychron: hidraw access for VIA / Keychron Launcher (vendor 3434).
    hardware.keyboard.qmk.enable = true;
    services.udev.packages = [pkgs.keychron-udev-rules];
  };
}
