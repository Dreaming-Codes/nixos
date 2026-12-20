#!/usr/bin/env bash
set -euo pipefail

dir="$XDG_RUNTIME_DIR/voxtype"
state="$dir/state"

# Serialize shortcut presses with the timer's idle check and shutdown.
exec 9>"$XDG_RUNTIME_DIR/voxtype-control.lock"
flock 9

case "$1" in
  toggle)
    systemctl --user start voxtype.service
    # Type=exec returns before Parakeet loads. Voxtype writes idle after preload.
    deadline=$((SECONDS + 30))
    until [[ -s $state && -s $dir/pid && ! $dir/pid -nt $state ]]; do
      if (( SECONDS >= deadline )); then
        echo "Timed out waiting for Voxtype to load" >&2
        exit 1
      fi
      sleep 0.05
    done
    exec voxtype record toggle
    ;;
  cancel)
    systemctl --user is-active --quiet voxtype.service || exit 0
    exec voxtype record cancel
    ;;
  idle)
    [[ -s $state && $(<"$state") == idle ]] || exit 0
    [[ ! -e $dir/start_requested && ! -e $dir/meeting_start ]] || exit 0
    last=$(stat -c %Y "$state")
    if [[ -e $dir/meeting_state ]]; then
      [[ $(<"$dir/meeting_state") == idle ]] || exit 0
      if [[ $dir/meeting_state -nt $state ]]; then
        last=$(stat -c %Y "$dir/meeting_state")
      fi
    fi

    # Linux PSI "some": tasks stalled on memory for >=10% of the last 10s.
    timeout=600
    if [[ -r /proc/pressure/memory ]]; then
      read -r _ avg10 _ < /proc/pressure/memory
      percent=${avg10#avg10=}
      if (( ${percent%.*} >= 10 )); then
        timeout=30
      fi
    fi
    (( EPOCHSECONDS - last >= timeout )) || exit 0
    exec systemctl --user stop voxtype.service
    ;;
  *) exit 2 ;;
esac
