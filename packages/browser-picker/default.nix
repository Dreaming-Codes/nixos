{
  lib,
  rustPlatform,
  pkg-config,
  fontconfig,
  freetype,
  libxkbcommon,
  wayland,
  vulkan-loader,
  libGL,
  makeDesktopItem,
  copyDesktopItems,
}:
rustPlatform.buildRustPackage {
  pname = "browser-picker";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [./Cargo.toml ./Cargo.lock ./src];
  };

  cargoHash = "sha256-1aNWVanE3orO8I5pW95NGsqTk5ZgEpGrRox2imHm4R8=";

  nativeBuildInputs = [pkg-config copyDesktopItems];
  buildInputs = [fontconfig freetype libxkbcommon wayland];

  desktopItems = [
    (makeDesktopItem {
      name = "browser-picker";
      desktopName = "Browser Window Picker";
      comment = "Choose which Brave window opens a link";
      exec = "browser-picker %u";
      icon = "brave-browser";
      noDisplay = true;
      mimeTypes = ["x-scheme-handler/http" "x-scheme-handler/https"];
    })
  ];

  # wgpu and the wayland client are dlopened at runtime.
  postFixup = ''
    patchelf $out/bin/browser-picker --add-rpath ${lib.makeLibraryPath [libGL vulkan-loader wayland libxkbcommon]}
  '';

  meta = {
    description = "Pick which Brave window opens a link, via a niri layer-shell popup";
    license = lib.licenses.mit;
    mainProgram = "browser-picker";
    platforms = lib.platforms.linux;
  };
}
