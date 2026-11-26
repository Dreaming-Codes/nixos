{
  config,
  lib,
  pkgs,
  ...
}: let
  wallpaper = ../config/wallpaper/neuralink-4k.png;
  wallpaperDest = "${config.home.homeDirectory}/Pictures/neuralink-4k.png";

  cpa = config.dreaming.cliProxyApi;
  defaultModel = "work/claude-opus-5-5";
in {
  # Stock OpenCode binary (cli.nix); work models go through CLIProxyAPI.
  programs.opencode.settings = {
    enabled_providers = ["cpa-work"];
    provider.cpa-work = {
      npm = "@ai-sdk/openai-compatible";
      name = "CLIProxyAPI work";
      options = {
        baseURL = "${cpa.url}/v1";
        apiKey = "{file:${cpa.keyFile}}";
      };
    };
    model = lib.mkDefault "cpa-work/${defaultModel}";
  };

  dreaming.cliProxyApi.defaultModel = defaultModel;

  # Zed reads CPA_WORK_API_KEY, which cli-proxy-api writes into environment.d.
  programs.zed-editor.userSettings.language_models.openai_compatible.cpa-work.api_url = "${cpa.url}/v1";

  home.file."Pictures/neuralink-4k.png".source = wallpaper;

  # Pin wallpaper on work hosts. Runs after dmsDefaults (when present) so the
  # merge of shared session defaults cannot override the work path.
  home.activation.setWorkWallpaper = lib.hm.dag.entryAfter ["writeBoundary" "dmsDefaults"] ''
    wallpaper="${wallpaperDest}"
    session="$HOME/.local/state/DankMaterialShell/session.json"

    if [ -f "$session" ]; then
      tmp="$(mktemp)"
      if ${pkgs.jq}/bin/jq \
        --arg path "$wallpaper" \
        '.wallpaperPath = $path | .wallpaperCyclingEnabled = false' \
        "$session" > "$tmp"
      then
        mv "$tmp" "$session"
      else
        rm -f "$tmp"
      fi
    fi

    # Live session: DMS on Linux work hosts (niri).
    if command -v dms >/dev/null 2>&1; then
      dms ipc call wallpaper set "$wallpaper" >/dev/null 2>&1 || true
    fi
  '';
}
