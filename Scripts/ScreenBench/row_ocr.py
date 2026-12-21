"""Compare local text recognition against the saved, identical D1 panels."""
import json
import subprocess
from pathlib import Path
from rows import CASES, panel
from report import summarise

root = Path("work/decision")
rows = [r for r in map(json.loads, (root / "rows.jsonl").read_text().splitlines()) if r["focused"]]
assert len(rows) == len({r["id"] for r in rows}) == 48
inputs = []
for row in rows:
    index, order = row["id"].split("-")
    verb, label, names, _ = CASES[int(index)]
    inputs.append(json.dumps(dict(image=panel(verb, names.split("|"), order), label=label, order=order)))
# Warm both recognition levels once. Exclude the first result.
run = subprocess.run([root / "row-ocr"], input="\n".join([inputs[0], *inputs]), text=True,
                     capture_output=True, check=True)
predictions = {"fast": [], "accurate": [], "retry": [], "agreement": []}
for row, result in zip(rows, run.stdout.splitlines()[1:], strict=True):
    fast_raw, t_fast, accurate_raw, t_accurate = result.split()
    fast = "none" if fast_raw == "ambiguous" else fast_raw
    accurate = "none" if accurate_raw == "ambiguous" else accurate_raw
    predictions["fast"].append(dict(row, choice=fast, ms=float(t_fast)))
    predictions["accurate"].append(dict(row, choice=accurate, ms=float(t_accurate)))
    if fast_raw == "none":
        predictions["retry"].append(dict(row, choice=accurate, ms=float(t_fast) + float(t_accurate)))
    else:
        predictions["retry"].append(dict(row, choice=fast, ms=float(t_fast)))
    same = accurate if accurate == row["choice"] else "none"
    predictions["agreement"].append(dict(row, choice=same, ms=row["ms"] + float(t_accurate)))
for name, data in predictions.items():
    print(name, *summarise(data))
    print("misses", [r["id"] for r in data if r["expected"] != r["choice"]])
