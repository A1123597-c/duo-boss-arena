"""Check room chat framing and seat attribution with three TCP clients."""
from contextlib import ExitStack
import socket
import subprocess
from test_encounter import Client, ROOT


def frame(body):
    return "T" + body.encode("utf-8").hex() + "\n"


def check(port):
    with ExitStack() as stack:
        speakers = [Client(stack, port, seat) for seat in (1, 2, 3)]
        for index, body in enumerate(("集合！去光圈 🟡", "J / A / D / V", "收到 [b]P3[/b]")):
            packet = frame(body)
            sender = speakers[index]
            sender.send(packet[:5])
            sender.send(packet[5:] + "R")
            for reader in speakers:
                received = reader.until(lambda line: line.startswith("CHAT "))
                assert received == f"CHAT {index + 1} {packet[1:-1]}"
        # An oversized frame must be discarded completely, then parsing resumes.
        speakers[0].send("T" + "a" * 970 + "JR\n" + frame("正常"))
        for reader in speakers:
            assert reader.until(lambda line: line.startswith("CHAT ")) == "CHAT 1 " + "正常".encode().hex()


if __name__ == "__main__":
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    server = subprocess.Popen([str(ROOT / "build/room.exe"), "--port", str(port)], stdout=subprocess.PIPE)
    try:
        assert server.stdout.readline().startswith(b"Waiting")
        check(port)
        assert server.wait(timeout=5) == 0
        print("PASS three-way chat, UTF-8, split frames, oversized frame recovery")
    finally:
        if server.poll() is None:
            server.terminate()
            server.wait()
