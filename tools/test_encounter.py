"""Run the development room and verify multiplayer encounter state end to end."""
from contextlib import ExitStack
from pathlib import Path
import socket
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]


class Client:
    def __init__(self, stack, port, seat):
        self.sock = stack.enter_context(socket.create_connection(("127.0.0.1", port), timeout=5))
        assert self.sock.recv(1) == str(seat).encode()
        self.reader = stack.enter_context(self.sock.makefile("rb"))
        self.send("CM")
        self.until(lambda row: row.startswith("LEVEL "))

    def send(self, text):
        self.sock.sendall(text.encode("ascii"))

    def until(self, predicate, limit=7):
        end = time.monotonic() + limit
        while time.monotonic() < end:
            raw = self.reader.readline()
            assert raw, "room closed"
            line = raw.decode("ascii").strip()
            if predicate(line):
                return line
        raise AssertionError("Timed out waiting for snapshot/event")

    def world(self, test):
        line = self.until(lambda s: s.startswith("WORLD ") and test(s.split()))
        return line.split()


def height(row, index):
    return float(row[3 + index].split(":")[0])


def run(port):
    with ExitStack() as stack:
        first = Client(stack, port, 1)
        second = Client(stack, port, 2)
        initial = first.world(lambda row: row[1] == "0")
        assert len(initial) == 6
        first.send("R" * 21 + "U")
        first.world(lambda row: height(row, 0) > 1.9)
        first.world(lambda row: height(row, 0) == 1.25)
        time.sleep(0.2)
        first.send("R" * 14)
        first.world(lambda row: row[1] == "1" and len(row) == 8)
        first.send("LJ")
        second.until(lambda line: line == "ATK 1 -1")
        row = second.world(lambda r: r[1] == "1")
        assert all(int(enemy.split(":")[2]) == 50 for enemy in row[6:])
        first.send("R")
        for _ in range(4):
            time.sleep(0.42)
            first.send("J")
        for client in (first, second):
            client.until(lambda line: line == "REWARD 1 5")
            client.until(lambda line: line == "REWARD 2 5")
            client.world(lambda row: row[1:3] == ["2", "5"])
        third = Client(stack, port, 3)
        third.world(lambda row: row[2] == "5")
        third.send("R" * 42)
        third.world(lambda row: abs(height(row, 2) - 0.63) < 0.02)
        third.world(lambda row: row[1] == "3" and int(row[6].split(":")[2]) == 300)
        third.world(lambda row: int(row[6].split(":")[4]) > 0)
        third.world(lambda row: int(row[5].split(":")[1]) < 100)
        for _ in range(10):
            third.send("J")
            time.sleep(0.42)
        for client in (first, second, third):
            client.world(lambda row: row[1] == "4")


if __name__ == "__main__":
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    proc = subprocess.Popen([str(ROOT / "build/room.exe"), "--port", str(port)], stdout=subprocess.PIPE)
    try:
        assert proc.stdout.readline().startswith(b"Waiting")
        run(port)
        assert proc.wait(timeout=5) == 0
        print("PASS: platform landing, slope, empty entrance, facing, wave, team rewards, late join, boss attacks and victory")
    finally:
        if proc.poll() is None:
            proc.terminate()
            proc.wait()
