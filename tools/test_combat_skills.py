"""Exercise skill damage, dodging and protection through the real TCP room."""
from contextlib import ExitStack
from dataclasses import dataclass
import socket
import subprocess
import time

from test_encounter import Client, ROOT


@dataclass
class Player:
    hp: int
    facing: int
    evade: int
    skill_cd: int
    evade_cd: int
    invincible: bool


@dataclass
class Enemy:
    x: float
    hp: int
    attacks: int
    shock: bool
    windup: int
    root_ticks: int
    stagger_ticks: int


@dataclass
class Effect:
    id: int
    kind: str
    x: float
    direction: int
    age: int


class Frame:
    def __init__(self, client):
        world = client.until(lambda row: row.startswith("WORLD ")).split()
        effects = client.reader.readline().decode("ascii").split()
        assert effects[0] == "FX"
        self.phase = int(world[1])
        self.players = []
        self.enemies = []
        self.effects = []
        for record in world[3:6]:
            _, hp, facing, evade, skill_cd, evade_cd, invincible = record.split(":")
            self.players.append(Player(int(hp), int(facing), int(evade), int(skill_cd),
                                       int(evade_cd), invincible == "1"))
        for record in world[6:]:
            x, _, hp, _, attacks, _, shock, windup, root, stagger = record.split(":")
            self.enemies.append(Enemy(float(x), int(hp), int(attacks), shock == "1",
                                      int(windup), int(root), int(stagger)))
        for record in effects[1:]:
            id_, kind, x, _, facing, age, _, _ = record.split(":")
            self.effects.append(Effect(int(id_), kind, float(x), int(facing), int(age)))


def wait(client, predicate, seconds=7):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        frame = Frame(client)
        if predicate(frame):
            return frame
    raise AssertionError("Expected combat snapshot did not arrive")


def scenario(stack, port):
    mage = Client(stack, port, 1)
    warrior = Client(stack, port, 2)
    mage.send("K")
    mage.until(lambda row: row == "NO_TARGET")
    assert Frame(mage).players[0].skill_cd == 0

    warrior.send("WLKK")
    for viewer in (mage, warrior):
        viewer.until(lambda row: row == "CAST 2 W -1")
        frame = wait(viewer, lambda f: bool(f.effects))
        assert len(frame.effects) == 1 and frame.effects[0].direction == -1
        assert frame.effects[0].x < 2.05

    warrior.send("EE")
    warrior.until(lambda row: row == "ROOM M:0 W:-17 -")
    frame = wait(warrior, lambda f: f.players[1].evade == 0)
    assert frame.players[1].evade_cd > 0

    mage.send("I" + "R"*35)
    wait(mage, lambda f: f.phase == 1 and f.players[0].invincible and f.players[1].skill_cd == 0)
    warrior.send("RKK")
    mage.until(lambda row: row == "CAST 2 W 1")
    frame = wait(mage, lambda f: [e.hp for e in f.enemies] == [10, 10])
    assert len(frame.effects) == 1 and frame.effects[0].direction == 1
    # Neither target takes another hit while the same blade crosses its body.
    wait(mage, lambda f: not f.effects and [e.hp for e in f.enemies] == [10, 10])

    mage.send("J")
    time.sleep(0.42)
    mage.send("J")
    wait(mage, lambda f: f.phase == 3)
    mage.send("KK")
    mage.until(lambda row: row == "CAST 1 M 1")
    sigil = wait(mage, lambda f: any(e.kind == "S" for e in f.effects)).effects[0]
    third = Client(stack, port, 3)
    joined = wait(third, lambda f: any(e.id == sigil.id for e in f.effects))
    assert joined.players[0].invincible
    pulses = set()
    while True:
        frame = Frame(mage)
        runes = [e for e in frame.effects if e.kind == "S"]
        if not runes:
            break
        assert len(runes) == 1 and runes[0].id == sigil.id
        rune = runes[0]
        assert abs(rune.x - frame.enemies[0].x) < 0.08, "sigil lost its moving target"
        pulse = rune.age // 15
        assert frame.enemies[0].root_ticks == 0
        assert frame.enemies[0].hp == 300 - 15*pulse
        pulses.add(pulse)
    assert pulses == set(range(7))

    # The boss faces P1 on its left. P2 and P3 wait behind it on the right.
    frame = wait(mage, lambda f: f.enemies[0].attacks == 1)
    assert not frame.enemies[0].shock
    warrior.send("R"*44)
    third.send("R"*43)
    moves = {1: False}
    dodged = False
    survived_pulse = False
    end = time.monotonic() + 20
    while time.monotonic() < end:
        frame = Frame(mage)
        boss = frame.enemies[0]
        moves[boss.attacks] = boss.shock
        rings = [fx for fx in frame.effects if fx.kind == "P"]
        if rings and not dodged and rings[0].age >= 2:
            warrior.send("<")  # Cross the expanding front during the evade window.
            dodged = True
        if dodged and not survived_pulse and rings and rings[0].age == 24:
            assert [p.hp for p in frame.players] == [100, 100, 82]
            mage.send("I")
            survived_pulse = True
        if survived_pulse and len(moves) >= 5 and frame.players[0].hp < 100:
            assert not frame.players[0].invincible
            break
    else:
        raise AssertionError("Missing shock, toggle-off damage or five attacks")
    assert sum(moves[n] for n in range(1, 6)) == 1


def root_scenario(stack, port):
    mage = Client(stack, port, 1)
    warrior = Client(stack, port, 2)
    warrior.send("W")
    mage.send("R" * 33)
    wait(mage, lambda f: f.phase == 1)
    mage.send("K")
    frame = wait(mage, lambda f: f.enemies and f.enemies[0].root_ticks == 30)
    first = frame.enemies[0]
    assert first.hp == 40 and frame.enemies[1].root_ticks == 0
    steps = round((first.x - 0.45 - 2.25) / 0.2)
    warrior.send("R" * steps)
    late = Client(stack, port, 3)
    joined = wait(late, lambda f: any(enemy.root_ticks > 0 for enemy in f.enemies))
    assert joined.enemies[0].x == first.x

    counter = 30
    attacked_in_place = False
    while counter > 0:
        assert frame.enemies[0].root_ticks == counter
        assert frame.enemies[0].x == first.x
        if counter == 15:
            assert frame.enemies[0].hp == 30   # Second pulse deals damage without renewing the root.
        if frame.players[1].hp < 100 and not attacked_in_place:
            attacked_in_place = True
            warrior.send("L" * steps)
        frame = Frame(mage)
        counter -= 1
    assert attacked_in_place
    assert frame.enemies[0].root_ticks == 0 and frame.enemies[0].x < first.x
    wait(mage, lambda f: f.enemies[0].hp == 10 and f.enemies[0].root_ticks == 0)


def stagger_scenario(stack, port):
    mage = Client(stack, port, 1)
    warrior = Client(stack, port, 2)
    warrior.send("W" + "R" * 13)
    wait(mage, lambda f: f.phase == 1 and f.enemies[0].windup >= 8)
    warrior.send("K")
    for viewer in (mage, warrior):
        frame = wait(viewer, lambda f: f.phase == 1 and f.enemies[0].stagger_ticks == 6)
        x = frame.enemies[0].x
        for remaining in range(6, 0, -1):
            scout = frame.enemies[0]
            assert scout.stagger_ticks == remaining and scout.windup == 0
            assert scout.x == x and scout.hp == 10
            assert frame.players[1].hp == 100
            frame = Frame(viewer)
        assert frame.enemies[0].stagger_ticks == 0
        wait(viewer, lambda f: f.enemies[0].windup > 0)
    wait(warrior, lambda f: f.players[1].hp < 100)


def area_scenario(stack, port):
    mage = Client(stack, port, 1)
    mage.send("I" + "R" * 33)
    wait(mage, lambda f: f.phase == 1 and abs(f.enemies[0].x - f.enemies[1].x) < 0.4)
    mage.send("K")
    frame = wait(mage, lambda f: all(e.root_ticks == 30 for e in f.enemies))
    assert [e.hp for e in frame.enemies] == [40, 40]
    mage.send("J")
    frame = wait(mage, lambda f: any(e.hp == 15 for e in f.enemies))
    assert all(e.stagger_ticks == 0 and e.root_ticks > 0 for e in frame.enemies)


def run_room(test):
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    server = subprocess.Popen([str(ROOT / "build/room.exe"), "--port", str(port)], stdout=subprocess.PIPE)
    try:
        assert server.stdout.readline().startswith(b"Waiting")
        with ExitStack() as stack:
            test(stack, port)
        assert server.wait(timeout=5) == 0
        print(f"PASS {test.__name__}")
    finally:
        if server.poll() is None:
            server.terminate()
            server.wait()


if __name__ == "__main__":
    for test in (root_scenario, stagger_scenario, area_scenario, scenario):
        run_room(test)
