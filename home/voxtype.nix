{
  pkgs,
  lib,
  ...
}: let
  model = "parakeet-tdt-0.6b-v3-int8";
  package = pkgs.voxtype-onnx;
  control = pkgs.writeShellApplication {
    name = "voxtype-control";
    runtimeInputs = [pkgs.coreutils pkgs.util-linux pkgs.systemd package];
    text = builtins.readFile ../scripts/voxtype-control.sh;
  };
in {
  home.packages = [control];

  services.voxtype = {
    enable = true;
    inherit package;
    loadModels = [model];
    environment = {
      # The OSD needs qs and voxtype-audio-bridge on the service's PATH.
      PATH = lib.makeBinPath [pkgs.coreutils pkgs.which pkgs.quickshell package];
      VOXTYPE_OSD_QML_PATH = "${package.src}/quickshell";
    };
    settings = {
      engine = "parakeet";
      state_file = "auto";
      audio.max_duration_secs = 600;
      osd = {
        enabled = true;
        frontend = "quickshell";
        palette = "fallback";
        plugin_path = "${../config/voxtype-osd}";
      };
      hotkey = {
        enabled = false; # Niri handles toggle and cancel.
        mode = "toggle";
      };
      parakeet = {
        inherit model;
        model_type = "tdt";
        streaming = false;
        on_demand_loading = false;
      };
      output = {
        mode = "clipboard";
        notification.on_transcription = true;
      };
    };
  };

  # Parakeet has no model-only eviction timer. Check only while the daemon runs.
  systemd.user.services.voxtype.Unit.Wants = ["voxtype-idle.timer"];
  systemd.user.timers.voxtype-idle = {
    Unit = {
      Description = "Check for idle Voxtype sessions";
      PartOf = ["voxtype.service"];
    };
    Timer = {
      OnActiveSec = "30s";
      OnUnitActiveSec = "30s";
      AccuracySec = "2s";
    };
  };
  systemd.user.services.voxtype-idle = {
    Unit.Description = "Release Voxtype memory when idle";
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe control} idle";
    };
  };
}
