"""Compare normalized command text and partial revisions, never execute actions."""
import csv
import statistics
import sys
from pathlib import Path


def rows(path):
    with path.open(encoding="utf-8") as stream:
        return list(csv.reader(stream, delimiter="\t", quoting=csv.QUOTE_NONE))


cases = rows(Path("cases.tsv"))
for name in sys.argv[1:]:
    data = rows(Path(name))
    assert [row[:2] for row in data] == cases, "Incomplete or mismatched test corpus"
    hits = [r[4] == "true" for r in data]
    times = [int(r[3]) for r in data if int(r[3]) > 0]
    print(name, f"{sum(hits)}/{len(data)}", "median ms", statistics.median(times),
          "p90 ms", statistics.quantiles(times, n=10, method="inclusive")[8])
    for voice in sorted({r[0].split("-")[0] for r in data}):
        group = [hit for r, hit in zip(data, hits) if r[0].startswith(voice + "-")]
        print(voice, f"{sum(group)}/{len(group)}")
    for r, hit in zip(data, hits):
        if not hit:
            print("  ", r[0], r[1], "=>", r[2] or "(missing)",
                  "correct preview" if r[5] == "true" else "")
