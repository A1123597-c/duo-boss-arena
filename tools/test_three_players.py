"""Start room.exe first, then run this test against an empty room."""
import argparse
import socket
from contextlib import ExitStack

parser = argparse.ArgumentParser()
parser.add_argument("--port", type=int, default=19740)
args = parser.parse_args()


def join(stack, seat):
    sock = stack.enter_context(socket.create_connection(("127.0.0.1", args.port), timeout=4))
    assigned = sock.recv(1)
    assert assigned == str(seat).encode(), (assigned, seat)
    reader = stack.enter_context(sock.makefile("rb"))
    return sock, reader


def expect(readers, slots):
    expected = f"ROOM {slots}".encode()
    for reader in readers:
        # Joins and protocol subscriptions can each publish an intermediate roster.
        for _ in range(15):
            state = reader.readline().strip()
            if state == expected:
                break
            assert state.startswith(b"ROOM "), state
        else:
            raise AssertionError(f"Missing snapshot {expected!r}, last was {state!r}")


with ExitStack() as room:
    first, a = join(room, 1)
    first.sendall(b"V")
    second, b = join(room, 2)
    second.sendall(b"V")
    first.sendall(b"R")
    expect((a, b), "W:1 M:0 -")

    with ExitStack() as visitor:
        third, c = join(visitor, 3)
        third.sendall(b"V")
        expect((a, b, c), "W:1 M:0 W:0")
        third.sendall(b"ML")
        expect((a, b, c), "W:1 M:0 M:-1")
        third.sendall(b"W")
        expect((a, b, c), "W:1 M:0 W:-1")
        with ExitStack() as full:
            join(full, 0)
    expect((a, b), "W:1 M:0 -")
    second.sendall(b"R")
    expect((a, b), "W:1 M:1 -")
    with ExitStack() as visitor:
        replacement, c = join(visitor, 3)
        replacement.sendall(b"V")
        expect((a, b, c), "W:1 M:1 W:0")
print("OK: late join, both classes, shared positions, full room, departure and seat reuse")
