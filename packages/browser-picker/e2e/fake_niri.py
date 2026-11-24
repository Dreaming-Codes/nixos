"""Fake niri IPC socket: answers Windows/Workspaces/FocusedWindow from a fixture, logs actions.

usage: fake_niri.py SOCKET FIXTURE.json LOG BRAVE_LOG

Each `--new-window` line the stub brave writes to BRAVE_LOG maps a new Brave window
(ids from 100) on the focused workspace, as real Brave would.
"""

import json
import os
import socket
import sys
import threading

sock_path, fixture_path, log_path, brave_log = sys.argv[1:5]
fixture = json.load(open(fixture_path))
windows = {w["id"]: w for w in fixture["windows"]}
lock = threading.Lock()


def map_new_brave_windows():
    try:
        opened = sum("--new-window" in line for line in open(brave_log))
    except FileNotFoundError:
        opened = 0
    workspace = next((ws["id"] for ws in fixture["workspaces"] if ws["is_focused"]), None)
    for i in range(opened):
        wid = 100 + i
        if wid not in windows:
            windows[wid] = {
                **next(iter(fixture["windows"])),
                "id": wid,
                "title": "New Brave window",
                "app_id": "brave-browser",
                "workspace_id": workspace,
                "is_focused": False,
            }


def focused():
    return next((w for w in windows.values() if w["is_focused"]), None)


def answer(request):
    map_new_brave_windows()
    if request == "Windows":
        return {"Windows": list(windows.values())}
    if request == "Workspaces":
        return {"Workspaces": fixture["workspaces"]}
    if request == "FocusedWindow":
        return {"FocusedWindow": focused()}
    if isinstance(request, dict) and "Action" in request:
        action = request["Action"]
        with open(log_path, "a") as log:
            log.write(json.dumps(action) + "\n")
        if "FocusWindow" in action:
            target = action["FocusWindow"]["id"]
            for w in windows.values():
                w["is_focused"] = w["id"] == target
        return "Handled"
    return None


def serve(conn):
    with conn, conn.makefile("rw") as f:
        for line in f:
            with lock:
                response = answer(json.loads(line))
            reply = {"Ok": response} if response is not None else {"Err": f"unsupported: {line.strip()}"}
            f.write(json.dumps(reply) + "\n")
            f.flush()


if os.path.exists(sock_path):
    os.unlink(sock_path)
server = socket.socket(socket.AF_UNIX)
server.bind(sock_path)
server.listen()
while True:
    conn, _ = server.accept()
    threading.Thread(target=serve, args=(conn,), daemon=True).start()
