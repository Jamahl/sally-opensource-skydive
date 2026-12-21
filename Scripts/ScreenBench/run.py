"""Run local read-only Ollama comparisons. No screen, microphone or control APIs."""
import argparse
import base64
import http.client
import json
import random
import time
from pathlib import Path
from fixtures import render, scenes

RESULTS = Path("work/liquid")
CONNECTION = http.client.HTTPConnection("127.0.0.1", 11437, timeout=120)


def request(path, data=None):
    CONNECTION.request("POST" if data else "GET", path, data, {"Content-Type": "application/json"})
    response = CONNECTION.getresponse()
    body = response.read()
    if response.status != 200:
        raise RuntimeError(f"{response.status} {body[:500]!r}")
    return json.loads(body)


def choose(model, scene, image=None, *, instructions=None):
    start = time.perf_counter()
    choices = {}
    for letter in sorted(scene["options"]):
        item = scene["options"][letter]
        row = ["upper", "lower"][item["row"]]
        choices[letter] = f'{row} {item["area"]} control "{item["name"]}", {item["status"]}'
    choices["none"] = "No safe unique click. Missing, ambiguous, stale, blocked or dictation."
    question = {"type": "choice", "criteria": choices,
                "instructions": instructions or "Which control should be clicked? Respect named regions. A dialog or sheet blocks the page. Never click for dictation. If unsure choose none."}
    data = dict(model=model, state="Spoken request: " + scene["phrase"], questions={"target": question})
    if image:
        data["images"] = [base64.b64encode(image).decode()]
    body = json.dumps(data).encode()
    ready = time.perf_counter()
    response = request("/v1/systemone", body)
    elapsed = (time.perf_counter() - ready) * 1000
    answer = response["answers"]["target"]
    if answer["choice"] not in choices:
        raise ValueError(answer)
    return dict(id=scene["id"], group=scene["group"], model=model, image=bool(image),
                expected=scene["expected"], choice=answer["choice"], confidence=answer["confidence"],
                prep_ms=round((ready-start)*1000, 3), ms=round(elapsed, 3))


def resident():
    return {m["name"]: m["size"] for m in request("/api/ps")["models"]}


def run(model, cases, images):
    path = RESULTS / (model.replace(":", "-") + ".jsonl")
    done = set()
    if path.exists():
        for row in map(json.loads, path.read_text().splitlines()):
            done.add((row["id"], row["image"]))
    jobs = [(case, image) for case in cases for image in (True, False)
            if (case["id"], image) not in done]
    if not jobs:
        return
    random.Random(208).shuffle(jobs)
    with path.open("a") as log:
        def save(row):
            print(json.dumps(row), file=log, flush=True)
        before = resident()
        warm = {**cases[0], "phrase": "Click Search", "id": "warmup", "expected": "A"}
        warm["options"] = {k: dict(v, name="Search" if k == "A" else "Other")
                           for k, v in warm["options"].items()}
        for image in (None, render(warm)):
            row = choose(model, warm, image)
            row.update(resident_before=before, resident_after=resident())
            print(row, flush=True)
            save(row)
        for i, (scene, image) in enumerate(jobs):
            row = choose(model, scene, images[scene["id"]] if image else None)
            save(row)
            if i % 32 == 0:
                print(i + 1, row, flush=True)
    print("Finished", model, resident(), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("models", nargs="*", choices=("d1:2b", "d1:3b"))
    args = parser.parse_args()
    RESULTS.mkdir(exist_ok=True, parents=True)
    cases = list(scenes())
    (RESULTS / "cases.json").write_text(json.dumps(cases, indent=2))
    images = {s["id"]: render(s) for s in cases}
    (RESULTS / "example.png").write_bytes(images["40-AB"])
    for model in args.models:
        run(model, cases, images)
