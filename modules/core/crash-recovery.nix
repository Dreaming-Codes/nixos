{
  config,
  lib,
  ...
}: let
  cfg = config.dreaming.core.crashRecovery;
in {
  options.dreaming.core.crashRecovery.enable =
    lib.mkEnableOption "crash capture and recovery (pstore, hard-lockup panic, hardware watchdog)"
    // {
      default = true;
    };

  config = lib.mkIf cfg.enable {
    # CachyOS kernels build with CONFIG_EFI_VARS_PSTORE_DEFAULT_DISABLE=y, so
    # without this the EFI backend never stores panic logs and systemd-pstore
    # never has anything to archive.
    boot.kernelParams = ["efi_pstore.pstore_disable=0"];

    boot.kernel.sysctl = {
      # hardlockup_panic is a no-op unless the NMI hard-lockup detector runs.
      "kernel.nmi_watchdog" = 1;
      "kernel.hardlockup_panic" = 1;
    };

    systemd.services.systemd-pstore.enable = true;

    systemd.settings.Manager.RuntimeWatchdogSec = "60s";
  };
}
