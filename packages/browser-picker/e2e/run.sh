#!/usr/bin/env bash
# Drives the nix-built browser-picker in headless sway against a fake niri socket.
# usage (from the flake root): packages/browser-picker/e2e/run.sh [OUT_DIR]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
flake=$(cd "$here/../../.." && pwd)
out=${1:-$(mktemp -d /tmp/browser-picker-e2e.XXXXXX)}
mkdir -p "$out"

tool() { nix build --no-link --print-out-paths --inputs-from "$flake" "nixpkgs#$1" | head -1; }
picker=$(nix build --no-link --print-out-paths "$flake#browser-picker")/bin/browser-picker
export PATH="$(tool sway)/bin:$(tool grim)/bin:$(tool wtype)/bin:$out/bin:$PATH"
export VK_ICD_FILENAMES="$(tool mesa)/share/vulkan/icd.d/lvp_icd.x86_64.json"

export XDG_RUNTIME_DIR="$out/run"
mkdir -p -m 700 "$XDG_RUNTIME_DIR" "$out/bin"
unset WAYLAND_DISPLAY DISPLAY

cat >"$out/bin/brave" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$out/brave.log"
EOF
chmod +x "$out/bin/brave"

pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true' EXIT

printf 'output HEADLESS-1 resolution 1280x800\n' >"$out/sway.conf"
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
  sway -c "$out/sway.conf" >"$out/sway.log" 2>&1 &
pids+=($!)
until [ -S "$XDG_RUNTIME_DIR/wayland-1" ]; do sleep 0.1; done
export WAYLAND_DISPLAY=wayland-1

fail=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: expected [$2] got [$3]"; fail=1; fi
}

# scenario NAME FIXTURE KEYS...: runs the picker, screenshots it, types KEYS, waits for exit.
scenario() {
  local name=$1 fixture=$2
  shift 2
  : >"$out/$name.actions"
  rm -f "$out/brave.log"
  export NIRI_SOCKET="$out/$name.sock"
  python3 -I "$here/fake_niri.py" "$NIRI_SOCKET" "$here/$fixture" "$out/$name.actions" "$out/brave.log" &
  local niri=$!
  until [ -S "$NIRI_SOCKET" ]; do sleep 0.1; done
  "$picker" "https://example.com/some/long/path?with=query&and=more" >"$out/$name.log" 2>&1 &
  local app=$!
  if [ $# -gt 0 ]; then
    sleep 3
    grim "$out/$name.png"
    # wtype's virtual keyboard swaps the keymap on its first key, and sway drops that
    # first press; spend it on an unbound key.
    wtype -k F13 -s 500 "$@"
  fi
  local waited=0
  while kill -0 "$app" 2>/dev/null && [ $waited -lt 100 ]; do sleep 0.1; waited=$((waited + 1)); done
  kill "$app" 2>/dev/null && echo "picker did not exit in $name"
  sleep 0.3
  kill "$niri"
}

# FocusWindow logs as "<id>", FocusWorkspace as "ws<id>".
ids() {
  python3 -c '
import json, sys
def fmt(a):
    return str(a["FocusWindow"]["id"]) if "FocusWindow" in a else "ws%d" % a["FocusWorkspace"]["reference"]["Id"]
print(" ".join(fmt(json.loads(l)) for l in open(sys.argv[1])))' "$1"
}

# Default is Brave 1 (left, distance 1). Down 2, Down 3, Up 2, Enter on 2.
scenario confirm fixture.json -k Down -s 300 -k Down -s 300 -k Up -s 300 -k Return
check "confirm focus sequence" "1 2 3 2 2" "$(ids "$out/confirm.actions")"
check "confirm brave argv" "https://example.com/some/long/path?with=query&and=more" "$(cat "$out/brave.log" 2>/dev/null)"

# Up from the default reaches New window; Enter refocuses the source, opens a new window and focuses it.
scenario new-window fixture.json -k Up -s 300 -k Up -s 300 -k Return
check "new-window focus sequence" "1 10 10 100" "$(ids "$out/new-window.actions")"
check "new-window brave argv" "--new-window https://example.com/some/long/path?with=query&and=more" "$(cat "$out/brave.log" 2>/dev/null)"

scenario cancel fixture.json -k Down -s 300 -k Escape
check "cancel focus sequence" "1 2 10" "$(ids "$out/cancel.actions")"
check "cancel opens nothing" "" "$(cat "$out/brave.log" 2>/dev/null)"

# Nothing focused on an empty workspace: New window is the default and returns to that
# workspace after previewing a window elsewhere.
scenario no-source fixture-no-source.json -k Down -s 300 -k Up -s 300 -k Return
check "no-source focus sequence" "ws1 4 ws1 ws1 100" "$(ids "$out/no-source.actions")"
check "no-source brave argv" "--new-window https://example.com/some/long/path?with=query&and=more" "$(cat "$out/brave.log" 2>/dev/null)"

scenario no-brave fixture-no-brave.json
check "no-brave focus sequence" "100" "$(ids "$out/no-brave.actions")"
check "no-brave opens a new window" "--new-window https://example.com/some/long/path?with=query&and=more" "$(cat "$out/brave.log" 2>/dev/null)"

echo "artifacts: $out"
exit $fail
