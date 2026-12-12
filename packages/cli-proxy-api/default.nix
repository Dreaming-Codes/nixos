# CLIProxyAPIPlus with a complete Grok Build model list: Claude rows use the
# messages backend, rows carry output limits and backend search, and image or
# video generators stay out of the picker.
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
    patches = (old.patches or []) ++ [./grok-models.patch];
    meta =
      old.meta
      // {
        inherit homepage;
        changelog = "${homepage}/releases";
      };
  })
