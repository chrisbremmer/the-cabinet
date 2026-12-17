"""Bind three independently replayed ballots to a local, build-specific review batch."""
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
import unicodedata
from replay import check_route, read_file


def require(condition, message):
    if not condition:
        raise ValueError(message)


def variant_digest(path, primary):
    data = read_file(path, 16 << 20)
    variant = json.loads(data)
    require(all(variant[k] == primary[k] for k in ("gameID", "sha256", "emulator")), "Wrong variant build")
    check_route(dict(variant, snapshots=[shot["frame"] for shot in variant["captures"]]))

    def presses(trace):
        for frames, held in trace["inputs"]:
            buttons = frozenset(held.split())
            for _ in range(frames):
                yield buttons

    changed = any(a != b for a, b in zip(presses(primary), presses(variant)))
    if not changed and variant["frames"] > primary["frames"]:
        # A second run after reaching the ending may use entirely new inputs.
        changed = any(keys for n, keys in enumerate(presses(variant)) if n >= primary["frames"])
    require(changed, "Variant must change a button, not just shorten the replay")
    return sha256(data).hexdigest()


def collect(root):
    directory = root / "reviews"
    notes = json.loads(read_file(directory / "notes.json", 2 << 20))
    reviews = []
    for game_id, item in notes.items():
        digest = item["sha256"]
        require(re.fullmatch("[0-9a-f]{64}", digest), "Invalid digest")
        name = digest + ".trace.json"
        trace = read_file(directory / name, 16 << 20)
        run = json.loads(trace)
        require(run["gameID"] == game_id and run["sha256"] == digest, "Mismatched playthrough")
        require(item["outcome"] in ("partial", "finished", "arcade"), "Describe coverage")
        votes = []
        if item["outcome"] != "partial":
            for seat in ("Feel", "Depth", "Replay"):
                path = root / seat.lower()
                require(read_file(path / name, 16 << 20) == trace, "Reproduction failed for " + seat)
                alternate = variant_digest(path / "variants" / name, run)
                vote = json.loads(read_file(path / "votes.json", 2 << 20))[game_id]
                require(vote["judge"] == seat and vote["sha256"] == digest, "Mismatched ballot")
                require(type(vote["score"]) is int and 1 <= vote["score"] <= 10, "Score outside 1–10")
                votes.append(dict(judge=seat, score=vote["score"], reason=vote["reason"], variantSHA256=alternate))
            require(len({v["reason"] for v in votes}) == 3, "Duplicated reasons")
        review = dict(gameID=game_id, sha256=digest, traceSHA256=sha256(trace).hexdigest(),
                      outcome=item["outcome"], summary=item["summary"], coverage=item["coverage"],
                      votes=votes)
        # Older runs can still be checked from their unchanged original notes.
        if "experiment" in item:
            plan = item["experiment"]
            require(isinstance(plan, dict) and set(plan) == {"keep", "change", "test"},
                    "Specify what to keep, change and test")
            for text in plan.values():
                require(isinstance(text, str) and text.strip() and len(text) <= 320
                        and not any(unicodedata.category(c) in {"Cc", "Cf", "Zl", "Zp"} for c in text),
                        "Use a single line of up to 320 characters per design note")
            review["experiment"] = plan
        reviews.append(review)
    require(reviews, "Empty batch")
    return dict(schemaVersion=1, reviews=reviews)


if __name__ == "__main__":
    root = Path(sys.argv[1]).resolve(strict=True)
    batch = collect(root)
    with (root / "reviews" / "batch.json").open("x") as file:
        json.dump(batch, file, ensure_ascii=False, indent=2)
    print(len(batch["reviews"]), "reviews ready to publish locally")
