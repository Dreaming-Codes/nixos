{
  config,
  pkgs,
  lib,
  nix-index-database,
  inputs,
  ...
}: {
  options.dreaming.users.dreamingcodes.enable =
    lib.mkEnableOption "primary user 'dreamingcodes' and Home Manager wiring"
    // {
      default = true;
    };

  config = lib.mkIf config.dreaming.users.dreamingcodes.enable {
    # Ensure flatpak group exists even on systems without flatpak enabled
    users.groups.flatpak = {};
    # Group for non-admin users to access nix
    users.groups.nix = {};

    security = {
      # auto unlock kwallet on boot
      pam = {
        services = {
          "dreamingcodes" = {
            kwallet = {
              enable = true;
              package = pkgs.kdePackages.kwallet-pam;
            };
          };
        };
      };
    };

    users.users.dreamingcodes = {
      isNormalUser = true;
      description = "DreamingCodes";
      extraGroups = [
        "networkmanager"
        "docker"
        "kvm"
        "adbusers"
        "input"
        "plugdev"
        "pipewire"
        "wireshark"
        "dialout"
        "video"
        "flatpak"
        "nix"
        "ydotool"
        "wheel"
        "libvirtd"
      ];
      shell = pkgs.fish;
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAVaA+L9bwCFPsPztLCjPa8V/vYgTuXVeEP55LcXS/vi"
      ];
    };

    # Home Manager configuration
    home-manager.useGlobalPkgs = true;
    home-manager.useUserPackages = true;
    home-manager.extraSpecialArgs = {inherit inputs;};
    home-manager.backupFileExtension = "hm-backup";
    home-manager.overwriteBackup = true;

    home-manager.users.dreamingcodes = {
      imports = [
        nix-index-database.homeModules.nix-index
        ../../home/common.nix
        ../../home/dreamingcodes.nix
      ];
    };
  };
}
