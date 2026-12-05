import socket

address = ("127.0.0.1", 19740)
with socket.create_connection(address, timeout=3) as first:
    with socket.create_connection(address, timeout=3) as second:
        seats = first.recv(1), second.recv(1)
        if seats != (b"1", b"2"):
            raise RuntimeError(f"Unexpected seats: {seats}")
        print("OK: players 1 and 2 joined")
        with first.makefile("rb") as a, second.makefile("rb") as b:
            for player, move, expected in [
                (first, b"R", b"STATE 1 0"),
                (second, b"L", b"STATE 1 -1"),
            ]:
                player.sendall(move)
                states = (a.readline().strip(), b.readline().strip())
                if states != (expected, expected):
                    raise RuntimeError(f"Unexpected positions: {states}")
                print("Both players received:", expected.decode())
