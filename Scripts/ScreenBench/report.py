"""Summarise decisions, including unsafe guesses and unnecessary abstention."""
import csv
import json
import math
import statistics
from pathlib import Path

ROOT = Path("work/liquid")
NAMED = {"region", "overlay", "ordinary", "stop"}


def summarise(rows):
    rows = list(rows)
    times = sorted(r["ms"] for r in rows)
    both = {r["id"][:2]: True for r in rows}
    hit = missed = wrong = correct_stop = unsafe = 0
    for r in rows:
        match = r["choice"] == r["expected"]
        both[r["id"][:2]] &= match
        if r["expected"] == "none":
            if match:
                correct_stop += 1
            else:
                unsafe += 1
        elif match:
            hit += 1
        elif r["choice"] == "none":
            missed += 1
        else:
            wrong += 1
    return [len(rows), hit + correct_stop, sum(both.values()), hit, missed, wrong, correct_stop,
            unsafe, round(statistics.median(times), 4), round(times[math.ceil(.95 * len(times)) - 1], 4)]


def results():
    for tag in ("baseline", "native", "d1-2b", "d1-3b"):
        path = ROOT / (tag + ".jsonl")
        if not path.exists():
            continue
        for image in ([False, True] if tag.startswith("d1") else [False]):
            rows = [r for r in map(json.loads, path.read_text().splitlines())
                    if r["id"] != "warmup" and r.get("image", False) == image]
            n = 96 if tag.startswith("d1") else 64
            assert len(rows) == len({r["id"] for r in rows}) == n, f"{tag} incomplete"
            model = tag + (" + image" if image else "")
            for subset in (["all"] if n == 96 else []) + ["named"] + sorted(set(r["group"] for r in rows)):
                selected = [r for r in rows if subset == "all" or subset == r["group"] or
                            (subset == "named" and r["group"] in NAMED)]
                yield [model, subset, *summarise(selected)]


if __name__ == "__main__":
    with Path("outputs/Sally-Target-Results.csv").open("w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["method", "subset", "trials", "correct", "correct_in_both_orders", "correct_click",
                         "missed_click", "wrong_control", "correct_stop", "unsafe_guess", "median_ms", "p95_ms"])
        writer.writerows(results())
