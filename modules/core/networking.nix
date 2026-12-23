{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.dreaming.networking;

  # Must be plain HTTP so captive portals can intercept it.
  connectivityUri = "http://cp.cloudflare.com/";

  captivePortalNotify = pkgs.writeShellApplication {
    name = "captive-portal-notify";
    runtimeInputs = [
      config.networking.networkmanager.package
      pkgs.libnotify
      pkgs.curl
      pkgs.xdg-utils
      pkgs.gawk
    ];
    text = builtins.readFile ../../scripts/captive-portal-notify.sh;
  };
in {
  options.dreaming.networking = {
    enable =
      lib.mkEnableOption "core networking (NetworkManager/resolved/firewall/WARP)"
      // {
        default = true;
      };
    wpaSupplicant.enable = lib.mkEnableOption "wpa_supplicant with enterprise WiFi (eduroam/WPA-Enterprise) tuning";
    intelWifi.enable = lib.mkEnableOption "Intel iwlwifi power-saving tweaks";
  };

  config = lib.mkIf cfg.enable {
    boot.kernel.sysctl."net.ipv4.ip_forward" = 1;

    # Intel AX210 WiFi optimizations - disable power saving for better stability
    boot.extraModprobeConfig = lib.mkIf cfg.intelWifi.enable ''
      options iwlwifi power_save=0
      options iwlmvm power_scheme=1
    '';

    # Use geoclue to automatically set regulatory domain based on location
    location.provider = "geoclue2";

    services.resolved = {
      enable = true;
      # Use opportunistic DoT so WARP can intercept DNS when connected,
      # while still encrypting DNS when WARP is off
      settings = {
        Resolve = {
          DNSOverTLS = "opportunistic";
          # Resolve single-label names (e.g. `go/`) via upstream DNS
          ResolveUnicastSingleLabel = "yes";
          # .local A/AAAA only; no DNS-SD browse (avahi stays off by default)
          MulticastDNS = "resolve";
          FallbackDNS = [
            "1.1.1.1#cloudflare-dns.com"
            "1.0.0.1#cloudflare-dns.com"
            "2606:4700:4700::1111#cloudflare-dns.com"
            "2606:4700:4700::1001#cloudflare-dns.com"
          ];
        };
      };
    };
    networking = {
      nameservers = [
        "1.1.1.1#cloudflare-dns.com"
        "1.0.0.1#cloudflare-dns.com"
        "2606:4700:4700::1111#cloudflare-dns.com"
        "2606:4700:4700::1001#cloudflare-dns.com"
      ];
      useDHCP = false;
      dhcpcd.enable = false; # NetworkManager handles DHCP, don't run dhcpcd separately
      wireless = lib.mkIf cfg.wpaSupplicant.enable {
        enable = true;
        # Enterprise WiFi (eduroam/WPA-Enterprise) optimizations
        extraConfig = ''
          # More aggressive background scanning for better roaming
          # Format: bgscan="<module>:<short_interval>:<signal_threshold>:<long_interval>"
          # Scan every 15s when signal < -65dBm, otherwise every 120s
          bgscan="simple:15:-65:120"

          # Enable Opportunistic Key Caching for faster roaming
          okc=1

          # Enable Protected Management Frames (required by some enterprise networks)
          pmf=1

          # Faster reconnection
          fast_reauth=1

          # Roaming improvements
          # Only roam if new AP is at least 8dB better than current
          bss_transition=1

          # Prefer scanning current frequency first (faster roaming)
          scan_cur_freq=1

          # Auth timeout - default is 10s, Android uses 30s
          # 15s is a reasonable middle ground for enterprise networks
          auth_timeout=15
        '';
      };
      networkmanager = {
        enable = true;
        unmanaged = [
          "lo"
          "docker0"
          "virbr0"
        ];
        dns = "systemd-resolved";
        connectionConfig = {
          # Keep DHCP/internal DNS on plain DNS; global resolved DNS still uses DoT.
          "connection.dns-over-tls" = "no";
          # Allow DHCP DNS as fallback, 1.1.1.1 remains primary via networking.nameservers.
          "ipv4.ignore-auto-dns" = false;
          "ipv6.ignore-auto-dns" = false;
        };
        wifi = {
          powersave = false;
          macAddress = "stable-ssid";
        };
        settings.connectivity = {
          uri = connectivityUri;
          # Empty means "expect HTTP 204 / empty body".
          response = "";
          interval = 300;
        };
      };
    };
    systemd.network.wait-online.enable = false;
    systemd.services.NetworkManager-wait-online.enable = false;

    systemd.user.services.captive-portal-notify = {
      description = "Notify when the network requires captive portal login";
      wantedBy = ["graphical-session.target"];
      partOf = ["graphical-session.target"];
      after = ["graphical-session.target"];
      serviceConfig = {
        ExecStart = "${lib.getExe captivePortalNotify} ${connectivityUri}";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    services.cloudflare-warp.enable = !config.dreaming.work.enable;

    hardware.wirelessRegulatoryDatabase = true;

    networking.firewall = {
      checkReversePath = "loose";
      allowedTCPPortRanges = [
        {
          from = 1714;
          to = 1764;
        } # KDE Connect
      ];
      allowedUDPPortRanges = [
        # KDE Connect
        {
          from = 1714;
          to = 1764;
        }
        # chromecast
        {
          from = 32768;
          to = 60999;
        }
      ];
    };
  };
}
