"""Fake niri IPC socket: answers Windows/Workspaces/FocusedWindow from a fixture, logs actions.

usage: fake_niri.py SOCKET FIXTURE.json LOG
"""

import json
import os
import socket
import sys
import threading

sock_path, fixture_path, log_path = sys.argv[1:4]
fixture = json.load(open(fixture_path))
windows = {w["id"]: w for w in fixture["windows"]}
lock = threading.Lock()


def focused():
    return next((w for w in windows.values() if w["is_focused"]), None)


def answer(request):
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
