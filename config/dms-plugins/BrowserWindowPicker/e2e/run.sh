#!/usr/bin/env bash
# Drives the real DMS with the BrowserWindowPicker plugin in headless sway, against a fake niri socket.
# DMS, the plugin and the browser-picker script all come from the DreamingBlade config.
# usage (from the flake root): config/dms-plugins/BrowserWindowPicker/e2e/run.sh [OUT_DIR]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
flake=$(cd "$here/../../../.." && pwd)
out=${1:-$(mktemp -d /tmp/browser-window-picker-e2e.XXXXXX)}
mkdir -p "$out"

host=".#nixosConfigurations.DreamingBlade.config"
tool() { nix build --no-link --print-out-paths --inputs-from "$flake" "nixpkgs#$1" | head -1; }
system() { (cd "$flake" && nix build --no-link --print-out-paths "$host.$1" | head -1); }
dms=$(system programs.dux-shell.package)
plugin=$(cd "$flake" && nix eval --raw "$host.environment.etc.\"xdg/quickshell/dms-plugins/BrowserWindowPicker\".source")
picker=$(nix build --no-link --print-out-paths --impure --expr "
  builtins.head (builtins.filter (p: (p.name or \"\") == \"browser-picker\")
    (builtins.getFlake \"$flake\").nixosConfigurations.DreamingBlade.config.environment.systemPackages)")
sway=$(tool sway-unwrapped)/bin/sway

export XDG_RUNTIME_DIR="$out/run" XDG_CONFIG_HOME="$out/config" XDG_STATE_HOME="$out/state"
export XDG_CACHE_HOME="$out/cache" XDG_DATA_HOME="$out/data" XDG_DATA_DIRS="$out/share"
mkdir -p -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$out/bin" "$out/compositor" "$out/share/applications" "$XDG_CONFIG_HOME/dms/plugins"
export PATH="$picker/bin:$dms/bin:$(tool grim)/bin:$(tool wtype)/bin:$(tool wl-clipboard)/bin:$(tool dbus)/bin:$out/bin:$PATH"
unset WAYLAND_DISPLAY DISPLAY NIRI_SOCKET
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 LIBGL_ALWAYS_SOFTWARE=1

rm -rf "$XDG_CONFIG_HOME/dms/plugins/BrowserWindowPicker"
cp -r --no-preserve=mode "$plugin" "$XDG_CONFIG_HOME/dms/plugins/BrowserWindowPicker"
# Skips the first-launch welcome and What's New windows.
touch "$XDG_CONFIG_HOME/dms/.firstlaunch"
version=$(dms version | grep -o '[0-9]\+\.[0-9]\+' | head -1)
echo "$version" >"$XDG_CONFIG_HOME/dms/.changelog-$version"

cat >"$out/bin/ardia-browser" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$out/ardia.log"
EOF
# DMS launches Ardia through its desktop entry; the stub stands in for it.
printf '[Desktop Entry]\nType=Application\nName=Ardia\nExec=ardia-browser %%U\n' >"$out/share/applications/ardia.desktop"
# `niri msg -j outputs` and friends; DMS tolerates empty answers.
printf '#!/bin/sh\necho "{}"\n' >"$out/bin/niri"
chmod +x "$out/bin/ardia-browser" "$out/bin/niri"

pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true' EXIT

# DMS picks its compositor backend from the Wayland socket owner's process name.
ln -sf "$sway" "$out/compositor/niri"
printf 'output HEADLESS-1 resolution 1280x800 position 0 0\noutput HEADLESS-2 resolution 1280x800 position 1280 0\n' >"$out/sway.conf"
"$out/compositor/niri" -c "$out/sway.conf" >"$out/sway.log" 2>&1 &
pids+=($!)
until [ -S "$XDG_RUNTIME_DIR/wayland-1" ]; do sleep 0.1; done
export WAYLAND_DISPLAY=wayland-1
# The picker shows on every output, so every scenario runs with two.
SWAYSOCK=$(echo "$XDG_RUNTIME_DIR"/sway-ipc.*.sock) "$(dirname "$sway")/swaymsg" create_output >/dev/null

fail=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: expected [$2] got [$3]"; fail=1; fi
}

url="https://example.com/some/long/path?with=query&and=more"

# scenario NAME FIXTURE KEYS...: starts DMS on a fresh fake niri, opens the link, screenshots, types KEYS.
# PLUGIN=off starts DMS with the plugin disabled. LINK overrides the opened URL.
# PASTE=1 saves the clipboard to NAME.clipboard before DMS exits.
scenario() {
  local name=$1 fixture=$2 ready="Daemon plugin loaded: browserWindowPicker" enabled=true
  shift 2
  if [ "${PLUGIN:-on}" = off ]; then ready="Detected niri" enabled=false; fi
  echo "{\"browserWindowPicker\": {\"enabled\": $enabled}}" >"$XDG_CONFIG_HOME/dms/plugin_settings.json"
  : >"$out/$name.actions"
  rm -f "$out/ardia.log"
  export NIRI_SOCKET="$out/$name.sock"
  python3 -I "$here/fake_niri.py" "$NIRI_SOCKET" "$here/$fixture" "$out/$name.actions" "$out/ardia.log" &
  local niri=$!
  until [ -S "$NIRI_SOCKET" ]; do sleep 0.1; done
  local shell waited attempt
  for attempt in 1 2 3 4 5; do
    setsid dbus-run-session -- dms run >"$out/$name.dms.log" 2>&1 &
    shell=$!
    waited=0
    until grep -q "$ready" "$out/$name.dms.log" || [ $waited -ge 150 ]; do
      sleep 0.1; waited=$((waited + 1))
    done
    # DMS sometimes drops the plugin at startup; start it again.
    if grep -q "$ready" "$out/$name.dms.log" || [ $attempt = 5 ]; then break; fi
    kill -- "-$shell" 2>/dev/null || true
    while pgrep -g "$shell" >/dev/null; do sleep 0.1; done
    : >"$out/$name.actions"
  done
  sleep 2
  browser-picker "${LINK:-$url}" >"$out/$name.picker.log" 2>&1
  if [ $# -gt 0 ]; then
    sleep 2
    grim -o HEADLESS-1 "$out/$name.png"
    grim -o HEADLESS-2 "$out/$name.2.png"
    # wtype's virtual keyboard swaps the keymap on its first key, and sway drops that
    # first press; spend it on an unbound key.
    wtype -k F13 -s 500 "$@"
  fi
  sleep 2
  if [ "${PASTE:-}" = 1 ]; then timeout 5 wl-paste -n >"$out/$name.clipboard" || true; fi
  # dms detaches from dbus-run-session; its process group takes it down too.
  kill -- "-$shell" "$niri" 2>/dev/null || true
  while pgrep -g "$shell" >/dev/null; do sleep 0.1; done
}

# FocusWindow logs as "<id>", FocusWorkspace as "ws<id>". Other DMS actions are ignored.
ids() {
  python3 -c '
import json, sys
def fmt(a):
    return str(a["FocusWindow"]["id"]) if "FocusWindow" in a else "ws%d" % a["FocusWorkspace"]["reference"]["Id"]
actions = (json.loads(l) for l in open(sys.argv[1]))
print(" ".join(fmt(a) for a in actions if "FocusWindow" in a or "FocusWorkspace" in a))' "$1"
}

# Default is Ardia 1 (left, distance 1). Down 2, Down 3, Up 2, Enter on 2.
scenario confirm fixture.json -k Down -s 300 -k Down -s 300 -k Up -s 300 -k Return
check "confirm focus sequence" "1 2 3 2 2" "$(ids "$out/confirm.actions")"
check "confirm ardia argv" "$url" "$(cat "$out/ardia.log" 2>/dev/null)"

# Up from the default reaches New window; Enter refocuses the source, opens a new window and focuses it.
scenario new-window fixture.json -k Up -s 300 -k Up -s 300 -k Return
check "new-window focus sequence" "1 10 10 100" "$(ids "$out/new-window.actions")"
check "new-window ardia argv" "--new-window $url" "$(cat "$out/ardia.log" 2>/dev/null)"

scenario cancel fixture.json -k Down -s 300 -k Escape
check "cancel focus sequence" "1 2 10" "$(ids "$out/cancel.actions")"
check "cancel opens nothing" "" "$(cat "$out/ardia.log" 2>/dev/null)"

# Ctrl+C copies the link and closes like cancel.
PASTE=1 scenario copy fixture.json -k Down -s 300 -M ctrl -k c -m ctrl
check "copy focus sequence" "1 2 10" "$(ids "$out/copy.actions")"
check "copy opens nothing" "" "$(cat "$out/ardia.log" 2>/dev/null)"
check "copy clipboard" "$url" "$(cat "$out/copy.clipboard" 2>/dev/null)"

# Nothing focused on an empty workspace: New window is the default and returns to that
# workspace after previewing a window elsewhere.
scenario no-source fixture-no-source.json -k Down -s 300 -k Up -s 300 -k Return
check "no-source focus sequence" "ws1 4 ws1 ws1 100" "$(ids "$out/no-source.actions")"
check "no-source ardia argv" "--new-window $url" "$(cat "$out/ardia.log" 2>/dev/null)"

scenario no-ardia fixture-no-ardia.json
check "no-ardia focus sequence" "100" "$(ids "$out/no-ardia.actions")"
check "no-ardia starts Ardia plainly" "$url" "$(cat "$out/ardia.log" 2>/dev/null)"

# A local file given as a relative path reaches Ardia as an absolute path.
touch "$out/doc.pdf"
LINK=$(realpath --relative-to=. "$out/doc.pdf") scenario file fixture.json -k Return
check "file ardia argv" "$out/doc.pdf" "$(cat "$out/ardia.log" 2>/dev/null)"

LINK="mailto:a@example.com?subject=hi&body=x" scenario mailto fixture.json -k Return
check "mailto opens Gmail" "https://mail.google.com/mail/?extsrc=mailto&url=mailto%3Aa%40example.com%3Fsubject%3Dhi%26body%3Dx" "$(cat "$out/ardia.log" 2>/dev/null)"

# Without the plugin, `dms ipc call` fails and the link opens in Ardia directly.
PLUGIN=off scenario no-plugin fixture.json
check "no-plugin focus sequence" "" "$(ids "$out/no-plugin.actions")"
check "no-plugin opens the link" "$url" "$(cat "$out/ardia.log" 2>/dev/null)"

echo "artifacts: $out"
exit $fail
