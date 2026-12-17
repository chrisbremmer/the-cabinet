"""Run with the optional council environment. No ROMs, devices or real user data."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2]/"Skills/cabinet-council/scripts"))
from assemble import collect
from replay import check_route


class ReproductionTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.name = "a"*64 + ".trace.json"
        self.route = dict(gameID="moon", sha256="a"*64, inputs=[[2,""], [8,"a"]], snapshots=[2,10])
        self.trace = dict(**self.route, emulator="Fixture", frames=10, captures=[dict(frame=f) for f in [2,10]])
        self.trace.pop("snapshots")
        directory = self.root/"reviews"
        directory.mkdir()
        (directory/self.name).write_text(json.dumps(self.trace))
        note = dict(sha256="a"*64, outcome="finished", summary="Example", coverage="Example run")
        (directory/"notes.json").write_text(json.dumps(dict(moon=note)))
        for role in ("Feel","Depth","Replay"):
            path = self.root/role.lower()
            (path/"variants").mkdir(parents=True)
            (path/self.name).write_text(json.dumps(self.trace))
            vote = dict(score=8, reason=role + " evidence", judge=role, sha256="a"*64)
            (path/"votes.json").write_text(json.dumps(dict(moon=vote)))
            trial = dict(self.trace, inputs=[[2,""],[8,"b"]])
            (path/"variants"/self.name).write_text(json.dumps(trial))

    def test_full_and_distinct_input_required(self):
        ballots = collect(self.root)["reviews"][0]["votes"]
        self.assertEqual(len(ballots), 3)
        self.assertTrue(all(len(v["variantSHA256"]) == 64 for v in ballots))
        trial = dict(self.trace, inputs=[[2,""],[4,"a"],[4,"a"]])
        (self.root/"depth"/"variants"/self.name).write_text(json.dumps(trial))
        with self.assertRaisesRegex(ValueError, "change a button"):
            collect(self.root)

    def test_replay_mismatch(self):
        (self.root/"feel"/self.name).write_text("{}")
        with self.assertRaisesRegex(ValueError, "Reproduction failed"):
            collect(self.root)

    def test_feedback_attaches_to_the_build_without_changing_votes(self):
        path = self.root/"reviews"/"notes.json"
        notes = json.loads(path.read_text())
        baseline = collect(self.root)["reviews"][0]
        plan = dict(keep="Fast retry", change="Signal the gate", test="Compare two routes")
        notes["moon"]["experiment"] = plan
        path.write_text(json.dumps(notes))
        self.assertEqual(collect(self.root)["reviews"], [dict(baseline, experiment=plan)])
        for bad in (None, {}, dict(plan, score=10), dict(plan, keep=" "), dict(plan, change="x"*321),
                    dict(plan, test="two\nlines"), dict(plan, test=5)):
            notes["moon"]["experiment"] = bad
            path.write_text(json.dumps(notes))
            with self.assertRaises(ValueError):
                collect(self.root)

    def test_route_bounds(self):
        check_route(self.route)
        for bad in (dict(snapshots=[2,8]), dict(inputs=[[10,"save"]]), dict(inputs=[[1_000_001,"a"]]),
                    dict(gameID="../other"), dict(sha256="0")):
            with self.assertRaises(ValueError):
                check_route(dict(self.route, **bad))


if __name__ == "__main__":
    unittest.main()
