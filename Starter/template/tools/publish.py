"""Publish a tested local build atomically. Never executes the game or writes to hardware."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile

from check import ROOT, validate


def atomic(path, data):
    with tempfile.NamedTemporaryFile(prefix=".cabinet-", dir=path.parent, delete=False) as stream:
        temp = Path(stream.name)
        try:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
            os.replace(temp, path)
        finally:
            temp.unlink(missing_ok=True)


def publish(args):
    target = ROOT / "cabinet.json"
    before = target.read_bytes()
    manifest = json.loads(before)
    if "rom" in manifest:
        raise SystemExit("Convert the single rom property to a builds array first.")
    if (ROOT / "dist").is_symlink() or target.is_symlink():
        raise SystemExit("Refusing a symlinked manifest or dist directory.")
    # Validate the current project before reading or deriving any manifest paths.
    validate(strict=True)
    if target.read_bytes() != before or not re.fullmatch("[a-z0-9]+(-[a-z0-9]+)*", manifest["id"]):
        raise SystemExit("Invalid or changing game identity.")
    with args.input.open("rb") as stream:
        blob = stream.read((8 << 20) + 1)
    if len(blob) > 8 << 20:
        raise SystemExit("The input exceeds 8 MiB.")
    digest = hashlib.sha256(blob).hexdigest()
    if args.sha256 is not None and digest != args.sha256.lower():
        raise SystemExit("The input differs from the tested SHA-256.")
    suffix = args.input.suffix.lower()
    if suffix != "." + manifest["platform"]:
        raise SystemExit("Use a .gb or .gbc extension matching the manifest platform.")
    version = args.version
    label = "dev" if args.channel == "development" else "v" + version
    name = f"dist/{manifest['id']}-{label}{suffix}"
    new = dict(rom=name, version=version, channel=args.channel, tests=args.tests, sha256=digest)
    if args.commit:
        new["commit"] = args.commit
    if args.save_compatibility:
        new["saveCompatibility"] = args.save_compatibility
    previous = manifest.get("builds", [])
    path = ROOT / name
    if path.is_symlink():
        raise SystemExit("Refusing a symbolic link.")
    if args.channel != "development" and path.exists() and path.read_bytes() != blob:
        raise SystemExit("A released artifact is immutable. Bump its version.")
    manifest["builds"] = [new] + [old for old in previous if old["rom"] != name]
    if args.channel == "stable":
        manifest.update(status="released", version=version)
    elif manifest.get("status") != "released":
        manifest["version"] = version
    encoded = (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode()
    # Reuse the application's exact validator on the bytes about to be published.
    # Optional files have already passed strict validation in the source project.
    with tempfile.TemporaryDirectory(prefix="cabinet-stage-") as temp:
        candidate = Path(temp) / name
        candidate.parent.mkdir()
        candidate.write_bytes(blob)
        (Path(temp) / "cabinet.json").write_bytes(encoded)
        validate(Path(temp))
    if target.read_bytes() != before:
        raise SystemExit("Metadata changed during validation. Review it before publishing.")
    path.parent.mkdir(exist_ok=True)
    atomic(path, blob)
    atomic(target, encoded)
    print(f"Published {name} locally. SHA-256 {digest}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--channel", choices=["development", "prerelease", "stable"], default="development")
    parser.add_argument("--tests", required=True, help="Concise factual record of checks already performed")
    parser.add_argument("--sha256", help="Reject a changed file after tests")
    parser.add_argument("--commit", help="Git revision of the tested source")
    parser.add_argument("--save-compatibility", help="Game-specific save format identifier")
    args = parser.parse_args()
    if not re.fullmatch("[0-9][0-9A-Za-z.+-]{0,63}", args.version):
        parser.error("Use a numeric version without a leading v")
    if not args.input.is_file() or args.input.is_symlink():
        parser.error("Choose a regular, built ROM")
    with (ROOT / ".cabinet-publish.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        publish(args)
