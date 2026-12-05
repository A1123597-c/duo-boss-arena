"""Run the same TCP departure checks against the Windows or Linux room binary."""
import argparse
from contextlib import ExitStack
from pathlib import Path
import socket
import struct
import subprocess
import sys
import time


def join(port, seat):
    sock = socket.create_connection(("127.0.0.1", port), timeout=4)
    assert sock.recv(1) == str(seat).encode(), "Unexpected seat"
    return sock


def until(reader, predicate, seconds=3, heartbeat=None):
    end = time.monotonic() + seconds
    next_beat = time.monotonic()
    while time.monotonic() < end:
        if heartbeat and time.monotonic() >= next_beat:
            heartbeat.sendall(b"H")
            next_beat += 2
        line = reader.readline()
        assert line, "Observer lost its connection"
        if predicate(line.rstrip()):
            return
    raise AssertionError("Expected room state did not arrive")


def exercise(port):
    with ExitStack() as stack:
        host = stack.enter_context(join(port, 1))
        host.sendall(b"CHWIR")
        observer = stack.enter_context(join(port, 2))
        reader = stack.enter_context(observer.makefile("rb"))
        observer.sendall(b"CHM")
        until(reader, lambda row: row == b"ROOM W:1 M:0 -")
        until(reader, lambda row: row.startswith(b"WORLD ") and row.split()[3].endswith(b":1"))
        host.sendall(b"QRR")  # Keep the socket open: the quit message alone must free P1.
        vacant = b"ROOM - M:0 -"
        until(reader, lambda row: row == vacant)

        abrupt = join(port, 1)
        with abrupt:
            abrupt.sendall(b"CW")
            until(reader, lambda row: row == b"ROOM W:0 M:0 -")
            until(reader, lambda row: row.startswith(b"WORLD ") and row.split()[3] == b"0:100:1:0:0:0:0")
            form = "HH" if sys.platform == "win32" else "ii"
            abrupt.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack(form, 1, 0))
        until(reader, lambda row: row == vacant)

        silent = stack.enter_context(join(port, 1))
        silent.sendall(b"CHW")
        legacy = stack.enter_context(join(port, 3))
        legacy.sendall(b"V")
        until(reader, lambda row: row == b"ROOM W:0 M:0 W:0")
        # P1 stops sending; P2 stays idle but sends heartbeats; P3 uses the old protocol.
        start = time.monotonic()
        until(reader, lambda row: row == b"ROOM - M:0 W:0", seconds=20, heartbeat=observer)
        elapsed = time.monotonic() - start
        assert 13 <= elapsed <= 20, elapsed
        replacement = stack.enter_context(join(port, 1))
        replacement.sendall(b"CM")
        until(reader, lambda row: row == b"ROOM M:0 M:0 W:0")
        legacy.close()
        until(reader, lambda row: row == b"ROOM M:0 M:0 -")
        print("PASS quit, TCP reset, ordinary close, silent peer ({:.1f}s), idle and legacy peers, fresh seat".format(elapsed))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--server", default=str(Path(__file__).resolve().parents[1] / "build" / "room.exe"))
    args = parser.parse_args()
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    server = subprocess.Popen([args.server, "--port", str(port)], stdout=subprocess.PIPE)
    try:
        assert server.stdout.readline().startswith(b"Waiting")
        exercise(port)
        assert server.wait(timeout=5) == 0
    finally:
        if server.poll() is None:
            server.kill()
            server.wait()
