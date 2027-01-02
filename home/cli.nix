{
  pkgs,
  lib,
  config,
  inputs,
  ...
}: let
  llmAgents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
in {
  imports = [inputs.agent-skills.homeManagerModules.default];

  home.stateVersion = "26.05";

  home.shell.enableShellIntegration = true;
  programs.home-manager.enable = true;

  home.packages = [
    pkgs.git-spice
  ];

  # T3 Code writes t3code.service itself, so only a drop-in can add to it.
  xdg.configFile."systemd/user/t3code.service.d/telemetry.conf".text = ''
    [Service]
    Environment=T3CODE_TELEMETRY_ENABLED=false
  '';

  home.activation.gitSigningIfAvailable = lib.hm.dag.entryAfter ["writeBoundary"] ''
    signing_config="${config.xdg.configHome}/git/signing-if-available"
    mkdir -p "$(dirname "$signing_config")"

    if ${pkgs.gnupg}/bin/gpg --batch --list-secret-keys 1FE3A3F18110DDDD >/dev/null 2>&1; then
      printf '[commit]\n\tgpgSign = true\n' > "$signing_config"
    else
      printf '[commit]\n\tgpgSign = false\n' > "$signing_config"
    fi
  '';

  # Comma integration with nix-index (cross-platform)
  programs.nix-index-database.comma.enable = true;

  # Config file links shared by all users (portable)
  home.file."./.config/zellij" = {
    source = ../config/zellij;
    recursive = true;
  };

  home.file."./.config/helix" = {
    source = ../config/helix;
    recursive = true;
  };

  # Ensure the SSH ControlPath socket directory exists for connection multiplexing.
  home.file.".ssh/sockets/.keep".text = "";

  programs.agent-skills = {
    enable = true;
    sources = {
      # Ardia's own installer can't keep a skill in these synced folders.
      ardia.path = pkgs.runCommand "ardia-skills" {} ''
        export HOME=$TMPDIR ARDIA_TELEMETRY=0
        ${inputs.ardia.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/ardia-cli skills install --project --no-cua
        # Without Ardia's ownership marker, `ardia skills refresh` leaves the synced copy alone.
        rm .agents/skills/ardia/.ardia-skill
        cp -r .agents/skills $out
      '';
      agent-desktop = {
        path = llmAgents.agent-desktop.src;
        subdir = "skills";
      };
      agent-slack = {
        path = llmAgents.agent-slack.src;
        subdir = "skills";
      };
      # https://github.com/cursor/plugins/tree/main/pstack
      pstack = {
        path = pkgs.applyPatches {
          name = "pstack-local-swarm";
          src = inputs.cursor-plugins;
          patches = [./pstack-local-swarm.patch];
          postPatch = ''
            grep -rlF '~/.cursor/rules/pstack-models.mdc' pstack | while read -r f; do
              substituteInPlace "$f" --replace-fail '~/.cursor/rules/pstack-models.mdc' '~/.config/pstack-models.mdc'
            done
            # Cursor model slugs are not valid model ids for Claude Code's API.
            substituteInPlace pstack/agents/poteto-agent.md \
              --replace-fail 'model: claude-opus-5-5-xhigh-fast' 'model: inherit'
          '';
        };
        subdir = "pstack/skills";
        subagentsSubdir = "pstack/agents";
      };
      cursor-team-kit = {
        path = inputs.cursor-plugins;
        subdir = "cursor-team-kit/skills";
      };
      anthropic = {
        path = inputs.anthropic-skills;
        subdir = "skills";
      };
      rea = {
        path = inputs.rea-skills;
        subdir = "skills/rea-core";
      };
    };
    skills.enable = ["ardia" "agent-desktop" "agent-desktop-linux" "agent-slack" "frontend-design" "deslop" "control-cli" "control-ui" "reverse-engineer-anything"];
    # Cursor gets pstack skills and subagents exclusively through the plugin below.
    skills.explicit = lib.mapAttrs (_: skill: {
      from = "pstack";
      path = skill.relPath;
      agents = ["claude" "codex"];
    }) (lib.filterAttrs (_: skill: skill.source == "pstack") config.programs.agent-skills.catalog);
    subagents.enableAll = ["pstack"];
    # Claude Code and OpenCode scan ~/.claude/skills.
    # Codex loads $CODEX_HOME/skills.
    targets.claude.enable = true;
    targets.codex.enable = true;
    targets.cursor = {
      enable = true;
      structure = "copy-tree";
      subagentsDest = null;
    };
  };

  # Cursor needs the full plugin, including its manifest, and rejects links into the Nix store.
  home.activation.cursorPstack = let
    sync = inputs.agent-skills.lib.agent-skills.mkSyncProgram {
      inherit pkgs;
      programName = "sync-cursor-pstack";
      bundle = "${config.programs.agent-skills.sources.pstack.path}/pstack";
      targets.cursor = {
        dest = "$HOME/.cursor/plugins/local/pstack";
        structure = "copy-tree";
      };
    };
  in
    lib.hm.dag.entryAfter ["linkGeneration"] "run ${lib.getExe sync}";

  programs.opencode = {
    enable = true;
    package = null;
    context = ../config/opencode/AGENTS.md;
    agents.git-detective = ../config/opencode/agent/git-detective.md;
    settings = {
      permission = {
        "*" = "allow";
        external_directory = "allow";
        bash = {
          "*" = "allow";
          "git push *" = "ask";
          "git push" = "ask";
          "gh pr create *" = "ask";
          "gh pr edit *" = "ask";
          "gh pr merge *" = "ask";
          "gh pr close *" = "ask";
          "glab mr create *" = "ask";
          "glab mr update *" = "ask";
          "glab mr merge *" = "ask";
          "glab mr close *" = "ask";
          "terraform apply*" = "ask";
          "terraform destroy*" = "ask";
          "terraform import*" = "ask";
        };
      };
      plugin = [];
      # Keeps project skills when OPENCODE_DISABLE_PROJECT_CONFIG=1.
      skills = [".claude/skills" ".agents/skills" ".opencode/skills"];
      lsp.rust = {
        command = ["rust-analyzer"];
        initialization.rust-analyzer.check.command = "clippy";
      };
    };
  };

  programs = {
    # Shell and CLI tools
    helix.enable = true;

    lazygit.enable = true;
    gitui.enable = true;

    zellij = {
      enable = true;
      enableFishIntegration = false;
    };

    # Shared git config. Host-specific bits (e.g. the libsecret credential
    # helper) are merged in from the per-host home configs via additional
    # `programs.git.settings` blocks.
    git = {
      enable = true;
      package = pkgs.gitFull;
      lfs.enable = true;
      signing = {
        key = "1FE3A3F18110DDDD";
      };
      settings = {
        include = {
          path = "${config.xdg.configHome}/git/signing-if-available";
        };
        user = {
          name = "DreamingCodes";
          email = "me@dreaming.codes";
        };
        core = {
          editor = "hx";
        };
        init = {
          defaultBranch = "master";
        };
        pull = {
          rebase = true;
        };
        push = {
          autoSetupRemote = true;
        };
        diff = {
          external = "difft";
        };
        lfs = {
          sshtransfer = "never";
          ssh.automultiplex = false;
        };
        alias = {
          fc = "!git fetch && git checkout";
        };
        # Nested gs under shell aliases inherits GIT_SPICE=1 and often a non-TTY
        # stdin from command substitution, so force --prompt and read from /dev/tty.
        "spice.branchCreate" = {
          commit = false;
        };
        "spice.shorthand" = {
          wtadd = "!${pkgs.writeShellScript "gs-wtadd" ''
            path="''${1:?worktree path required}"
            branch="''${2-}"
            flag="''${3-}"
            target="''${4-}"

            if [[ -z $branch ]]; then
              branch=$(gs bco -n --prompt </dev/tty)
              git worktree add "$path" "$branch"
              exit
            fi

            if [[ $flag == -t ]]; then
              base=''${target:-$(git branch --show-current)}
            else
              base=$(gs trunk -n)
            fi

            git worktree add -b "$branch" "$path" "$base"
            gs -C "$path" branch track --base "$base"
          ''} \"$@\"";
        };
      };
    };

    yazi = {
      enable = true;
      enableFishIntegration = true;
    };

    btop = {
      enable = true;
    };

    fzf = {
      enable = true;
      enableFishIntegration = true;
    };

    nix-your-shell = {
      enable = true;
      enableFishIntegration = true;
    };

    fish = {
      enable = true;
      generateCompletions = false;
      interactiveShellInit = ''
        set fish_greeting # Disable greeting

        # t3code strips ZELLIJ from terminal env, so match TERM_PROGRAM instead.
        # Without a TTY (e.g. t3code's `fish -ilc` env probe) zellij launches its GUI desktop app.
        if isatty stdin; and isatty stdout; and test "$TERM" != dumb; and not set -q ZELLIJ; and not contains -- "$TERM_PROGRAM" t3code zed
          ${lib.getExe config.programs.zellij.package}
          kill $fish_pid
        end

        # Dimmer direnv output
        set -gx DIRENV_LOG_FORMAT (printf '\033[22m\033[2mdirenv: %%s\033[0m\033[22m')

        # Remap fzf keybindings to avoid zellij conflicts
        bind --erase \ct  # Remove Ctrl+T
        bind \et fzf-file-widget  # Alt+T for file search
        # Use bat as cat replacement in interactive shell
        function cat --wraps bat --description 'Use bat instead of cat'
          ${pkgs.bat}/bin/bat $argv
        end
        abbr -a dockertui oxker
      '';
      shellAliases = {
        htop = "btop";
        shutdown = "systemctl poweroff";
      };
      functions = {
        binds = ''
          echo "╔═══════════════════════════════════════════════════════════════╗"
          echo "║                      KEYBINDINGS                              ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  FISH SHELL                                                   ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  Alt+T          File search (fzf)                             ║"
          echo "║  Ctrl+R         Command history (fzf)                         ║"
          echo "║  Alt+C          cd into directory (fzf)                       ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  COMPOSITOR (niri)                                           ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  Super+Space    Open terminal (zellij)                        ║"
          echo "║  Super+W        Open browser (ardia)                          ║"
           echo "║  Super+X        Open DMS Spotlight                            ║"
          echo "║  Super+Q        Close window                                  ║"
          echo "║  Super+F        Fullscreen                                    ║"
          echo "║  Super+O        Toggle floating                               ║"
          echo "║  Super+C        Clipboard (DMS)                               ║"
          echo "║  Super+L        Lock screen                                   ║"
          echo "║  Super+Tab      Overview                                      ║"
          echo "║  Super+Slash    Keybinds overlay                              ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  APPS                                                         ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  Super+T        Telegram                                      ║"
          echo "║  Super+D        Discord                                       ║"
          echo "║  Super+S        Signal                                        ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  SCREENSHOTS                                                  ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  Print          Screenshot active window                      ║"
          echo "║  Shift+Print    Screenshot region                             ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  WINDOW MANAGEMENT                                            ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  Super+Arrow/hjkl   Move focus                               ║"
          echo "║  Super+Shift+Arrow  Move window/column                       ║"
          echo "║  Super+Ctrl+Arrow   Focus monitor                            ║"
          echo "║  Super+R            Cycle column width preset                ║"
          echo "║  Super+-/=          Shrink/grow column width                 ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  WORKSPACES                                                   ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  Super+1-0      Switch to workspace 1-10                      ║"
          echo "║  Super+Shift+1-0  Move column to workspace 1-10               ║"
          echo "║  Super+U/I      Focus workspace down/up                       ║"
          echo "║  Super+Page Dn/Up  Focus workspace down/up                    ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  WALLPAPER                                                    ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
           echo "║  Super+.        Next wallpaper                                ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  MEDIA                                                        ║"
          echo "╠═══════════════════════════════════════════════════════════════╣"
          echo "║  XF86AudioPlay  Play/Pause                                    ║"
          echo "║  XF86AudioPrev  Previous track                                ║"
          echo "║  XF86AudioNext  Next track                                    ║"
          echo "║  XF86AudioMicMute  Toggle microphone                          ║"
          echo "╚═══════════════════════════════════════════════════════════════╝"
        '';
      };
    };

    starship = {
      enable = true;
      presets = ["nerd-font-symbols"];
      settings = {
        aws.disabled = true;
        cmd_duration = {
          disabled = false;
          format = "took [$duration]($style)";
          min_time = 1;
        };
        directory = {
          read_only = " 󰌾";
          style = "purple";
          truncate_to_repo = true;
          truncation_length = 0;
          truncation_symbol = "repo: ";
        };
        hostname = {
          disabled = false;
          format = "[$hostname]($style) in ";
          ssh_only = false;
          ssh_symbol = " ";
          style = "bold dimmed red";
        };
        scan_timeout = 10;
        status = {
          disabled = false;
          map_symbol = true;
        };
        sudo.disabled = false;
        username = {
          format = " [$user]($style)@";
          show_always = true;
          style_root = "bold red";
          style_user = "bold red";
        };
      };
    };

    carapace = {
      enable = true;
      enableFishIntegration = true;
    };

    bash.enable = true;

    eza = {
      enable = true;
      enableFishIntegration = true;
      extraOptions = [
        "-al"
        "--icons=auto"
      ];
    };

    bat.enable = true;

    direnv = {
      enable = true;
      nix-direnv.enable = true;
      # Silence the "taking too long" warning when flakes re-evaluate.
      config.global.warn_timeout = "0";
    };

    # Reuse a single SSH connection within a short window so rapid successive
    # git operations skip repeated TCP/TLS/auth handshakes
    ssh = {
      enable = true;
      enableDefaultConfig = false;
      # Marker the sw repo's nix develop shellHook greps for to decide whether
      # to nag about running nlk_sw_setup.sh. The useful bits are already
      # replicated declaratively, so this comment alone silences the banner.
      extraConfig = "# nlk_speed_up_git";
      extraOptionOverrides = {
        WarnWeakCrypto = "no";
      };
      matchBlocks = {
        "*" = {};
        elysiumcraft = {
          hostname = "ssh.elysiumcraft.it";
          proxyCommand = "${pkgs.cloudflared}/bin/cloudflared access ssh --hostname ssh.elysiumcraft.it";
        };
      };
    };

    zoxide = {
      enable = true;
      enableFishIntegration = true;
      options = ["--cmd cd"];
    };
  };
}
