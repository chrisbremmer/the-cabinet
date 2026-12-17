"""Exercise scaffolding and publication in a temporary local project."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

CREATE = Path(__file__).resolve().parents[1] / "scripts/new-game"


def fixture(marker=0):
    data = bytearray(32768)
    data[0x104:0x134] = bytes.fromhex(
        "ceed6666cc0d000b03730083000c000d0008111f8889000e"
        "dccc6ee6ddddd999bbbb67636e0eecccdddc999fbbb9333e"
    )
    data[0x143] = 0xc0
    data[0x150] = marker
    data[0x14d] = (-sum(data[0x134:0x14d]) - 25) & 255
    data[0x14e:0x150] = (sum(data) & 65535).to_bytes(2, "big")
    return bytes(data)


class StarterTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.folder = Path(directory.name) / "moon"
        self.command = [str(CREATE), "moon", 'Moon "Post"', str(self.folder)]
        subprocess.run(self.command, capture_output=True, check=True)
        self.manifest = self.folder / "cabinet.json"
        self.source = self.folder / "candidate.gbc"
        self.source.write_bytes(fixture())

    def publish(self, *arguments, ok=True):
        if "--sha256" not in arguments:
            arguments += ("--sha256", hashlib.sha256(self.source.read_bytes()).hexdigest())
        command = [sys.executable, "tools/publish.py", "candidate.gbc", "--version",
                   "1.0.0", "--tests", "Synthetic validator fixture", *arguments]
        result = subprocess.run(command, cwd=self.folder, capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, ok, result.stderr)

    def test_new_game(self):
        self.assertEqual(json.loads(self.manifest.read_bytes())["title"], 'Moon "Post"')
        self.assertTrue((self.folder / ".git").is_dir())
        self.assertNotIn("CABINET_REVISION", (self.folder / ".github/workflows/cabinet.yml").read_text())
        self.assertNotEqual(subprocess.run(self.command, capture_output=True).returncode, 0)
        self.command[1] = "../escape"
        self.command[-1] += "-new"
        self.assertNotEqual(subprocess.run(self.command, capture_output=True).returncode, 0)

    def test_publication(self):
        digest = hashlib.sha256(fixture()).hexdigest()
        self.publish("--sha256", "", ok=False)
        self.publish("--sha256", digest)
        target = self.folder / json.loads(self.manifest.read_bytes())["builds"][0]["rom"]
        self.assertEqual(target.read_bytes(), fixture())
        self.source.write_bytes(fixture(1))
        self.publish("--sha256", digest, ok=False)
        self.source.write_bytes(fixture(1)[:-1])
        self.publish(ok=False)
        self.assertEqual(target.read_bytes(), fixture())
        self.source.write_bytes(fixture(1))
        self.publish("--channel", "stable")
        manifest = json.loads(self.manifest.read_bytes())
        self.assertEqual(manifest["status"], "released")
        self.assertEqual(len(manifest["builds"]), 2)
        self.source.write_bytes(fixture(2))
        self.publish("--channel", "stable", ok=False)
        self.assertEqual((self.folder / "dist/moon-v1.0.0.gbc").read_bytes(), fixture(1))
        self.assertEqual(json.loads(self.manifest.read_bytes()), manifest)

    def test_interrupted_development_publish_preserves_last_good_build(self):
        self.publish()
        old = self.manifest.read_bytes()
        first = self.folder / json.loads(old)["builds"][0]["rom"]
        self.source.write_bytes(fixture(1))
        self.publish()
        second = self.folder / json.loads(self.manifest.read_bytes())["builds"][0]["rom"]
        self.assertNotEqual(first, second)
        # Recreate a crash after the new file landed but before manifest rename.
        self.manifest.write_bytes(old)
        self.assertEqual(first.read_bytes(), fixture())
        self.assertEqual(second.read_bytes(), fixture(1))
        subprocess.run([sys.executable, "tools/check.py", "--strict"], cwd=self.folder, check=True)
        self.publish()
        self.source.write_bytes(fixture(2))
        self.publish()
        builds = json.loads(self.manifest.read_bytes())["builds"]
        self.assertEqual(len(builds), 1)
        self.assertEqual((self.folder / builds[0]["rom"]).read_bytes(), fixture(2))
        self.assertEqual(second.read_bytes(), fixture(1))

    def test_rejects_redirected_development_directory(self):
        (self.folder / "dist").mkdir(exist_ok=True)
        (self.folder / "dist/development").symlink_to(self.folder / "src")
        self.publish(ok=False)
        self.assertFalse(list((self.folder / "src").glob("*.gbc")))


if __name__ == "__main__":
    if not os.environ.get("CABINET_VALIDATOR"):
        sys.exit("Set CABINET_VALIDATOR to the trusted validator executable.")
    unittest.main()
