"""Replay controller input from a fresh boot. Never open emulator or cartridge saves."""
import argparse
from hashlib import sha256
from importlib.metadata import version
from io import BytesIO
import json
import os
from pathlib import Path
import re
import stat

from PIL import Image, ImageDraw
from pyboy import PyBoy

ROOT = Path.home() / "Library/Application Support/The Cabinet"
BUTTONS = {"a", "b", "start", "select", "left", "right", "up", "down"}


def read_file(path, limit):
    if path.resolve(strict=True) != path.absolute():
        raise ValueError("Linked paths are excluded")
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as file:
        if not stat.S_ISREG(os.fstat(file.fileno()).st_mode):
            raise ValueError("Use a regular file")
        data = file.read(limit + 1)
        if not 0 < len(data) <= limit:
            raise ValueError("File empty or over limit")
        return data


def check_route(route):
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", route["gameID"]) or not re.fullmatch(r"[0-9a-f]{64}", route["sha256"]):
        raise ValueError("Invalid game or digest")
    frames = 0
    for count, buttons in route["inputs"]:
        if type(count) is not int or count <= 0 or not set(buttons.split()) <= BUTTONS:
            raise ValueError("Expected positive frame count and known buttons")
        frames += count
    shots = route["snapshots"]
    if (not 2 <= len(shots) <= 96 or any(type(f) is not int for f in shots)
            or sorted(set(shots)) != shots or shots[0] <= 0 or shots[-1] != frames or frames > 1_000_000):
        raise ValueError("Provide 2–96 distinct increasing frames, including the final frame (limit 1M)")


def load_rom(route):
    digest = route["sha256"]
    prefs = ROOT / "preferences.json"
    settings = json.loads(read_file(prefs, 4 << 20)) if prefs.exists() or prefs.is_symlink() else {}
    hidden = settings.get("hidden", [])
    pin = settings.get("pinned", {}).get(route["gameID"])
    games = json.loads(read_file(ROOT / "library.json", 64 << 20))["games"]
    builds = next((g["builds"] for g in games if g["id"] == route["gameID"]), [])
    selected = next((b for b in builds if pin is None or pin == b["sha256"]), None)
    if route["gameID"] in hidden or not selected or selected["sha256"] != digest:
        raise ValueError("Build absent or hidden")
    for ext in ("gbc", "gb"):
        path = ROOT / "ROMs" / (digest + "." + ext)
        if path.exists():
            data = read_file(path, 8 << 20)
            if sha256(data).hexdigest() == digest:
                return data
    raise ValueError("No verified copy in the vault")


def replay(route, data, output):
    targets = iter(route["snapshots"])
    target = next(targets)
    captures = []
    sheet = Image.new("RGB", (168 * 4, 168 * ((len(route["snapshots"]) + 3) // 4)), "#151619")
    draw = ImageDraw.Draw(sheet)
    player = PyBoy(BytesIO(data), window="null", sound_emulated=False)
    try:
        player.set_emulation_speed(0)
        pressed = set()
        frame = 0
        for count, buttons in route["inputs"]:
            changed = set(buttons.split())
            for key in sorted(pressed - changed):
                player.button_release(key)
            for key in sorted(changed - pressed):
                player.button_press(key)
            pressed = changed
            while count:
                step = min(target - frame, count)
                if not player.tick(step, frame + step == target):
                    raise ValueError("Emulation ended before the declared endpoint")
                frame += step
                count -= step
                if frame == target:
                    shot = player.screen.image.convert("RGB")
                    x, y = 4 + 168 * (len(captures) % 4), 4 + 168 * (len(captures) // 4)
                    sheet.paste(shot, (x, y))
                    draw.text((x + 2, y + 145), f"Frame {frame}", fill="#ffe7b4")
                    captures.append(dict(frame=frame, rgb=sha256(shot.tobytes()).hexdigest()))
                    target = next(targets, None)
    finally:
        player.stop(save=False)
    trace = dict(gameID=route["gameID"], sha256=route["sha256"], emulator="PyBoy " + version("pyboy"),
                 inputs=route["inputs"], captures=captures, frames=frame)
    encoded = json.dumps(trace, separators=(",", ":")).encode()
    output.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (output / (route["sha256"] + ".trace.json")).open("xb") as file:
        file.write(encoded)
    with (output / (route["sha256"] + ".png")).open("xb") as file:
        sheet.save(file, "PNG")
    return sha256(encoded).hexdigest()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("route", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    plan = json.loads(read_file(args.route, 8 << 20))
    check_route(plan)
    print(plan["gameID"], replay(plan, load_rom(plan), args.output))
