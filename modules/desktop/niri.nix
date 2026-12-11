{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.dreaming.desktop.niri;
in {
  options.dreaming.desktop.niri.enable =
    lib.mkEnableOption "Niri compositor + DankMaterialShell"
    // {
      default = true;
    };

  config = lib.mkIf cfg.enable {
    # Clicks and focus-follows-mouse focus a window without scrolling the view to it.
    nixpkgs.overlays = [
      (_final: prev: {
        niri = prev.niri.overrideAttrs (old: {
          patches = (old.patches or []) ++ [./niri-activate-in-place.patch];
        });
      })
    ];

    programs.niri = {
      enable = true;
      useNautilus = false;
    };

    environment.systemPackages = with pkgs; [
      niri
      niriswitcher
      xwayland-satellite
    ];
  };
}
