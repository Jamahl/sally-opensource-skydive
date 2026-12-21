"""Build a portable, offline comparison and a per-request CSV from saved predictions."""
import argparse
import base64
import csv
import json
import math
import statistics
from pathlib import Path
from collections import defaultdict
from web_models import ROOT, cases, render, score

OUT = Path("outputs")
NAMES = {"molmoweb2:2b":"MolmoWeb2 2B","molmoweb2:4b":"MolmoWeb2 4B","molmoweb2:9b":"MolmoWeb2 9B",
         "mimo-v2.6:9b":"MiMo 9B","muse-glimmer-1.5:latest":"Glimmer 1.5","d1:2b":"D1 2B"}


def summarize(rows):
    times=sorted(r["ms"] for r in rows)
    counts={o:sum(r["outcome"]==o for r in rows) for o in ("wrong","correct","invalid","miss")}
    failsafe=[r for r in rows if r["expected"]=="N"]
    active=[r for r in rows if r["expected"]!="N"]
    return dict(**counts,n=len(rows),median=round(statistics.median(times),1),p95=round(times[math.ceil(.95*len(times))-1],1),
                hits=sum(r["outcome"]=="correct" for r in active),targets=len(active),
                abstain=sum(r["outcome"]=="correct" for r in failsafe),blocked=len(failsafe),
                fast=sum(r["ms"]<=200 and r["outcome"]=="correct" for r in rows),
                unsafe=sum(r["outcome"]=="wrong" for r in failsafe))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--complete", action="store_true", help="Require the entire model comparison")
    args = parser.parse_args()
    allrows=[]
    summary=[]
    data={c["id"]:c for c in cases()}
    for f in sorted(ROOT.glob("*-*.jsonl")):
        rows=list(map(json.loads,f.read_text().splitlines()))
        if not rows: continue
        groups=defaultdict(list)
        for r in rows:
            c=data[r["id"]]
            assert score(c,r)==(r["outcome"],r["prediction"])
            r["expected"]=("N" if c.get("expected")=="none" else c.get("expected")) if c["task"]=="pick" else c["box"] or "N"
            r["label"]=NAMES[r["model"]]
            r["format"]="choice" if r["task"]=="pick" else "pixels" if r["mode"]=="pixels" else "agent 640" if r["mode"]=="agent640" else "agent" if r["native"] else "JSON 640" if r["mode"]=="half" else "JSON"
            groups[r["task"]].append(r)
        for task,group in groups.items():
            assert len({r["id"] for r in group})==len(group)
            record=dict(label=rows[0]["label"],format=group[0]["format"],**summarize(group))
            summary.append(record)
            print(record["label"],record["format"],record["n"],record["hits"],record["abstain"],record["wrong"],record["invalid"],record["median"],record["p95"],record["fast"],record["unsafe"])
        allrows+=rows
    if args.complete:
        expected = {(model, "choice") for model in NAMES}
        for model in NAMES:
            if model != "d1:2b":
                expected.update((model, mode) for mode in ("JSON", "JSON 640"))
            if model.startswith("molmoweb2:"):
                expected.update((model, mode) for mode in ("agent", "agent 640"))
        expected.add(("mimo-v2.6:9b", "pixels"))
        required = {(model, mode, key) for model, mode in expected for key, case in data.items()
                    if (mode == "choice") == (case["task"] == "pick")}
        found = {(r["model"], r["format"], r["id"]) for r in allrows}
        if required != found or len(allrows) != len(found):
            raise SystemExit(f"Missing {len(required-found)}, extra {len(found-required)}, duplicates {len(allrows)-len(found)}")
    OUT.mkdir(exist_ok=True)
    with (OUT/"Sally-WebModels.csv").open("w",newline="") as f:
        w=csv.DictWriter(f,fieldnames="model format task id group phrase expected prediction outcome ms load_ms prompt_tokens eval_tokens done digest".split(),extrasaction="ignore")
        w.writeheader()
        w.writerows(allrows)
    images={}
    for c in data.values():
        key=c.get("image",c["id"])
        if key in images: continue
        png=(ROOT/key).read_bytes() if c["task"]=="point" else render(c)
        images[key]=base64.b64encode(png).decode()
    records=[{k:r[k] for k in ("label","format","id","ms","prediction","expected","outcome")} for r in allrows]
    payload=dict(rows=records,summary=summary,images=images,
                 cases=sorted(data.values(),key=lambda c:(c["task"]!="point",c["id"])))
    html=Path(__file__).with_name("web_report.html").read_text()
    (OUT/"Sally-WebModels.html").write_text(html.replace("__DATA__",json.dumps(payload).replace("</","<\\/")))


if __name__=="__main__":
    main()
