{inputs, ...}: let
  # gpui from zed main needs zed's pinned toolchain (rust-toolchain.toml at the gpui rev).
  browserPicker = pkgs: let
    toolchain = (inputs.rust-overlay.lib.mkRustBin {} pkgs).stable."1.100.0".minimal;
  in
    pkgs.callPackage ../packages/browser-picker {
      rustPlatform = pkgs.makeRustPlatform {
        cargo = toolchain;
        rustc = toolchain;
      };
    };
in {
  perSystem = {pkgs, ...}: {
    packages.nix-file-overlay = pkgs.callPackage ../packages/nix-file-overlay {};
    packages.co2mon = pkgs.callPackage ../packages/co2mon {};
    packages.browser-picker = browserPicker pkgs;
  };

  flake.overlays.default = final: _prev: {
    nix-file-overlay = final.callPackage ../packages/nix-file-overlay {};
    co2mon = final.callPackage ../packages/co2mon {};
    browser-picker = browserPicker final;
  };
}
