"""Run two local Godot peers, optionally delaying packets equally in both directions."""
import collections
import os
from pathlib import Path
import select
import socket
import subprocess
import sys
import tempfile
import time


def run(delay_ms):
    if not 0 <= delay_ms <= 500:
        raise ValueError("Expected 0 to 500 ms of one-way delay")
    with tempfile.TemporaryDirectory() as folder, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as relay:
        relay.bind(("127.0.0.1", 0))
        clients = []
        logs = []
        try:
            for role in ("host", "guest"):
                log = open(Path(folder, role + ".log"), "w+")
                logs.append(log)
                clients.append(subprocess.Popen([
                    "godot", "--headless", "--max-fps", "120", "--path", "game",
                    "--script", "../tests/combat_peers.gd", "--", role, folder,
                    str(relay.getsockname()[1]),
                ], stdout=log, stderr=subprocess.STDOUT,
                    env=dict(os.environ, XDG_DATA_HOME=str(Path(folder, role)))))
            queue = collections.deque()
            guest = host = None
            deadline = time.monotonic() + 50
            while time.monotonic() < deadline and any(p.poll() is None for p in clients):
                while queue and queue[0][0] <= time.monotonic():
                    _, data, destination = queue.popleft()
                    relay.sendto(data, destination)
                wait = min(0.02, max(0, queue[0][0] - time.monotonic())) if queue else 0.02
                if select.select([relay], [], [], wait)[0]:
                    data, source = relay.recvfrom(65535)
                    if host is None:
                        host = ("127.0.0.1", int(Path(folder, "port").read_text()))
                        guest = source
                    if source in (guest, host):
                        queue.append((time.monotonic() + delay_ms / 1000, data, host if source == guest else guest))
        finally:
            for process in clients:
                if process.poll() is None:
                    process.kill()
                    process.wait()
            bad_log = False
            for log in logs:
                log.seek(0)
                result = log.read()
                print(result)
                log.close()
                if "ERROR:" in result or "DONE" not in result:
                    bad_log = True
        return bad_log or any(p.returncode for p in clients)


if __name__ == "__main__":
    sys.exit(run(float(sys.argv[1]) if len(sys.argv) > 1 else 0))
