{
  pkgs,
  inputs,
  lib,
  config,
  ...
}: let
  # Use config.nixpkgs.hostPlatform (not pkgs.stdenv) to gate overlays, otherwise
  # referencing pkgs while defining nixpkgs.overlays causes infinite recursion.
  isX86 = config.nixpkgs.hostPlatform.isx86_64;
  cfg = config.dreaming.programs.packages;
  llmAgents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
  cliProxyApi = import ../../packages/cli-proxy-api {inherit inputs pkgs;};
  t3code = llmAgents.t3code.override {
    providerPackages = with llmAgents; [claude-code codex grok opencode2];
  };
  # Upstream wrapper hard-sets AGENT_BROWSER_EXECUTABLE_PATH to chromium, so wrap the inner binary.
  agentBrowser = pkgs.runCommand "agent-browser-brave" {nativeBuildInputs = [pkgs.makeBinaryWrapper];} ''
    makeWrapper ${llmAgents.agent-browser}/bin/.agent-browser-wrapped $out/bin/agent-browser \
      --set AGENT_BROWSER_EXECUTABLE_PATH ${pkgs.brave}/bin/brave
  '';
  # Browser handler: the BrowserWindowPicker DMS plugin asks which Brave window gets the link.
  # Without DMS or the plugin, the link opens in Brave as usual.
  browserPicker = pkgs.symlinkJoin {
    name = "browser-picker";
    paths = [
      (pkgs.writeShellApplication {
        name = "browser-picker";
        runtimeInputs = [config.programs.dux-shell.package pkgs.coreutils];
        text = ''
          target=$1
          # DMS launches Brave from its own working directory, so local paths must be absolute.
          if [ -e "$target" ]; then
            target=$(realpath -- "$target")
          fi
          # dms ipc call exits 0 even when the target is missing, so check the reply.
          if [ "$(dms ipc call browserWindowPicker open "$target" 2>/dev/null)" != ok ]; then
            exec brave "$target"
          fi
        '';
      })
      (pkgs.makeDesktopItem {
        name = "browser-picker";
        desktopName = "Browser Window Picker";
        comment = "Choose which Brave window opens a link or file";
        exec = "browser-picker %u";
        icon = "brave-browser";
        noDisplay = true;
        mimeTypes = (import ../../lib/mimes.nix).browserMimes;
      })
    ];
  };
  signalDesktop = pkgs.symlinkJoin {
    name = "signal-desktop";
    paths = [pkgs.signal-desktop];
    buildInputs = [pkgs.makeWrapper];
    postBuild = ''
      wrapProgram $out/bin/signal-desktop \
        --prefix LD_PRELOAD " " "${pkgs.boringssl}/lib/libcrypto.so ${pkgs.boringssl}/lib/libssl.so"
    '';
  };
  # Discord's VA-API encoder reads Mesa's compressed Xe2+ buffers as zeros, so viewers see green frames.
  discord = pkgs.symlinkJoin {
    name = "discord";
    paths = [pkgs.discord];
    buildInputs = [pkgs.makeWrapper];
    postBuild = ''
      for bin in discord Discord; do
        wrapProgram $out/bin/$bin --set INTEL_DEBUG noccs
      done
    '';
  };
in {
  options.dreaming.programs.packages.enable =
    lib.mkEnableOption "common system packages and program defaults"
    // {
      default = true;
    };

  config = lib.mkIf cfg.enable {
    programs.fish = {
      enable = true;
      generateCompletions = false;
    };

    programs.appimage = {
      enable = true;
      binfmt = true;
    };

    programs.wireshark = {
      enable = true;
      package = pkgs.wireshark;
    };

    programs.weylus = {
      enable = true;
      openFirewall = true;
    };

    programs.virt-manager.enable = true;
    virtualisation.libvirtd.enable = true;

    programs.ydotool.enable = true;

    services = {
      usbmuxd = {
        enable = true;
        package = pkgs.usbmuxd; # classic: mode-switch + reliable ASR restore; usbmuxd2 lacks Apple USB modes
      };
      acpid.enable = true;
      power-profiles-daemon.enable = true;
      mullvad-vpn.enable = true;
      fwupd.enable = true;
    };

    environment.systemPackages = with pkgs;
      [
        wl-clipboard-rs
        wl-clip-persist
        wget
        awscli2
        any-nix-shell
        inputs.nix-alien.packages.${stdenv.hostPlatform.system}.nix-alien
        agentBrowser
        llmAgents.agent-desktop
        llmAgents.agent-slack
        cliProxyApi
        llmAgents.claude-code
        llmAgents.codex
        llmAgents.grok
        llmAgents.opencode2
        llmAgents.grok-bot
        llmAgents.cursor-agent
        t3code
        t3code.desktop
        adw-gtk3
        kdePackages.qt6ct
        libsForQt5.qt5ct
        gcc
        gnumake
        openssl
        pkg-config
        powertop
        kdePackages.kdialog
        unzip
        # Ark dep
        unrar
        # bottles
        libcamera

        android-tools

        hplipWithPlugin

        uv

        zed-editor
        clang
        clang-tools

        signalDesktop

        libimobiledevice
        ifuse

        socat

        (pantheon.switchboard-with-plugs.override {
          useDefaultPlugs = false;
          plugs = [
            pantheon.switchboard-plug-network
            pantheon.switchboard-plug-sound
            pantheon.switchboard-plug-printers
          ];
        })

        gimp3-with-plugins

        neothesia

        fvm

        lurk
        cartero

        rustscan

        brave
        browserPicker

        playerctl
        brightnessctl
        alsa-utils
        libnotify
        termscp

        lldb
        # required to build a lot of rust crates
        protobuf

        # Jupyter Notebook with Rust kernel
        jupyter
        evcxr

        # Git worktree manager from crates.io
        cargo-edit
        gh
        glab
        forgejo-cli

        # Not sure what caused this but now this is needed to make bash work
        bashInteractive

        mission-center

        xwayland-satellite

        mullvad-vpn
        frida-tools

        zig
        (python311.withPackages (
          ps:
            with ps; [
              pyserial
              psutil
            ]
        ))
        node-gyp

        ripgrep
        ripgrep-all
        jq

        nps

        distrobox
        boxbuddy

        typescript-language-server
        jdt-language-server

        pwvucontrol
        crosspipe

        scrcpy

        # kdl formatter
        kdlfmt
        # Nix LSP
        nil
        # Nix fmt
        alejandra

        ffmpeg

        # better diffs
        difftastic

        # From https://gitlab.com/garuda-linux/garuda-nix-subsystem/-/blob/main/internal/modules/dr460nized/apps.nix?ref_type=heads
        ffmpegthumbnailer
        kdePackages.kdegraphics-thumbnailers
        kdePackages.kimageformats
        kdePackages.kio-admin
        libinput-gestures
        resvg
        sshfs
        xdg-desktop-portal

        uutils-coreutils-noprefix

        # certs for node and other binaries
        cacert

        # Packages moved from home-manager (shared by all users)
        telegram-desktop
        beeper
        rbw
        btop
        bun
        nodejs
        bintools
        rustup
        kdePackages.kleopatra
        gnupg
        pinentry-qt
        bitwarden-desktop
        just

        # Secrets management
        sops
        git-crypt
      ]
      # x86_64-only apps with no native aarch64 build.
      ++ lib.optionals isX86 [
        zoom-us
        slack
        discord
        spotify
        zapfast
        mullvad-browser
        tor-browser
        saleae-logic-2
      ];

    nixpkgs.config.permittedInsecurePackages = [
      # bitwarden still uses this
      "electron-39.8.10"
    ];

    environment.variables = {
      PKG_CONFIG_PATH = "${pkgs.openssl.dev}/lib/pkgconfig";
      # Fix for some app that rely on env to choose audio driver
      SDL_AUDIODRIVER = "pipewire";

      EDITOR = "hx";
      VISUAL = "hx";
      TERMINAL = "zellij-terminal";
      # Hint Electron apps to use Wayland:
      NIXOS_OZONE_WL = "1";
      GTK_THEME = "adw-gtk3-dark";
      QT_QPA_PLATFORMTHEME = "kde";
      QT_QPA_PLATFORMTHEME_QT6 = "kde";

      # sops-nix: point to age identity for encrypting/decrypting secrets
      SOPS_AGE_KEY_FILE = "/home/dreamingcodes/.nixos/secrets/identity.age";
    };

    environment.sessionVariables = {
      NIX_PACKAGE_SEARCH_EXPERIMENTAL = "true";
    };
  };
}
