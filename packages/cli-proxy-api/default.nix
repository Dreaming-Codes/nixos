# Label work and personal models and hide media generators in Codex and Claude Code.
{
  inputs,
  pkgs,
}: let
  base = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.cli-proxy-api;
  version = "8.1.20-0";
  homepage = "https://github.com/kaitranntt/CLIProxyAPIPlus";
in
  base.overrideAttrs (old: {
    inherit version;
    src = pkgs.fetchFromGitHub {
      owner = "kaitranntt";
      repo = "CLIProxyAPIPlus";
      tag = "v${version}";
      hash = "sha256-pozPSylYTG+lNEdMcnNEjY+UKvLur+XaOysce4EJlpI=";
    };
    vendorHash = "sha256-Z0FKOc6tCBhfOxbGyAMaR2N6U+pY6KlmeRKrIS2J6QQ=";
    ldflags = map (builtins.replaceStrings ["main.Version=${old.version}"] ["main.Version=${version}"]) old.ldflags;
    patches = (old.patches or []) ++ [./model-pickers.patch];
    meta =
      old.meta
      // {
        inherit homepage;
        changelog = "${homepage}/releases";
      };
  })
