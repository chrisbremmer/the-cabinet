"""Run the trusted Cabinet validator. Never interpret build commands from metadata."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def validate(folder=ROOT, strict=False):
    binary = os.getenv("CABINET_VALIDATOR") or shutil.which("cabinet-validate")
    if binary:
        command = [binary]
    else:
        sibling = ROOT.parent / "the-cabinet"
        if not (sibling / "Package.swift").is_file():
            raise SystemExit("Set CABINET_VALIDATOR to the absolute path of your trusted cabinet-validate executable.")
        command = ["swift", "run", "--package-path", str(sibling), "cabinet-validate"]
    if strict:
        command.append("--strict")
    subprocess.run(command + [str(folder)], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict", action="store_true", help="Require all declared assets")
    validate(strict=parser.parse_args().strict)
