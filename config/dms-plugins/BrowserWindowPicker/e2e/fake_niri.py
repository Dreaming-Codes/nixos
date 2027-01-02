"""Fake niri IPC socket: serves a fixture, streams events, logs actions.

usage: fake_niri.py SOCKET FIXTURE.json LOG ARDIA_LOG

Each `--new-window` line the stub ardia writes to ARDIA_LOG, and any line while no Ardia
window exists, maps a new Ardia window (ids from 100) on the focused workspace and streams
it, as real Ardia would.
"""

import json
import os
import socket
import sys
import threading
import time

sock_path, fixture_path, log_path, ardia_log = sys.argv[1:5]
fixture = json.load(open(fixture_path))
windows = {w["id"]: w for w in fixture["windows"]}
workspaces = {ws["id"]: ws for ws in fixture["workspaces"]}
lock = threading.Lock()
subscribers = []


def broadcast(event):
    line = json.dumps(event) + "\n"
    for f in list(subscribers):
        try:
            f.write(line)
            f.flush()
        except OSError:
            subscribers.remove(f)


def focused_workspace():
    return next((ws for ws in workspaces.values() if ws["is_focused"]), None)


def focus_workspace(ws_id, window_id):
    for ws in workspaces.values():
        ws["is_focused"] = ws["is_active"] = ws["id"] == ws_id
    workspaces[ws_id]["active_window_id"] = window_id
    for w in windows.values():
        w["is_focused"] = w["id"] == window_id
    broadcast({"WorkspaceActivated": {"id": ws_id, "focused": True}})
    broadcast({"WindowFocusChanged": {"id": window_id}})


cold_start = not any(w["app_id"] == "ardia" for w in fixture["windows"])


def map_new_ardia_windows():
    try:
        opened = sum(cold_start or "--new-window" in line for line in open(ardia_log))
    except FileNotFoundError:
        return
    for i in range(opened):
        wid = 100 + i
        if wid in windows:
            continue
        windows[wid] = {
            **next(iter(fixture["windows"])),
            "id": wid,
            "title": "New Ardia window",
            "app_id": "ardia",
            "workspace_id": focused_workspace()["id"],
            "is_focused": False,
        }
        broadcast({"WindowOpenedOrChanged": {"window": windows[wid]}})


def watch_ardia():
    while True:
        with lock:
            map_new_ardia_windows()
        time.sleep(0.05)


def answer(request, f):
    if request == "EventStream":
        subscribers.append(f)
        return "Handled"
    if request == "Windows":
        return {"Windows": list(windows.values())}
    if request == "Workspaces":
        return {"Workspaces": list(workspaces.values())}
    if request == "FocusedWindow":
        return {"FocusedWindow": next((w for w in windows.values() if w["is_focused"]), None)}
    if isinstance(request, dict) and "Action" in request:
        action = request["Action"]
        with open(log_path, "a") as log:
            log.write(json.dumps(action) + "\n")
        if "FocusWindow" in action:
            w = windows[action["FocusWindow"]["id"]]
            focus_workspace(w["workspace_id"], w["id"])
        elif "FocusWorkspace" in action:
            ws = workspaces[action["FocusWorkspace"]["reference"]["Id"]]
            focus_workspace(ws["id"], ws["active_window_id"])
        return "Handled"
    return None


def serve(conn):
    with conn, conn.makefile("rw") as f:
        for line in f:
            request = json.loads(line)
            with lock:
                response = answer(request, f)
                reply = {"Ok": response} if response is not None else {"Err": f"unsupported: {line.strip()}"}
                f.write(json.dumps(reply) + "\n")
                if request == "EventStream":
                    f.write(json.dumps({"WorkspacesChanged": {"workspaces": list(workspaces.values())}}) + "\n")
                    f.write(json.dumps({"WindowsChanged": {"windows": list(windows.values())}}) + "\n")
                f.flush()


if os.path.exists(sock_path):
    os.unlink(sock_path)
server = socket.socket(socket.AF_UNIX)
server.bind(sock_path)
server.listen()
threading.Thread(target=watch_ardia, daemon=True).start()
while True:
    conn, _ = server.accept()
    threading.Thread(target=serve, args=(conn,), daemon=True).start()
