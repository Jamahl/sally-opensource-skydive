"""Read-only D1 benchmark on generated rows and icon controls. No AX or click APIs."""
import base64
from io import BytesIO
import json
from pathlib import Path
import random
import subprocess
import time

from PIL import Image, ImageDraw, ImageFont
from report import summarise
from rows import CASES, panel
from run import request


def classify(caption, png, order, style, method, verb):
    row = style == "rows"
    positions = ["Top", "Middle", "Bottom"] if row else ["Left", "Middle", "Right"]
    noun = "row label" if row else "icon"
    state = f'{noun.capitalize()}: "{caption}"'
    description = " row " + verb if row else " button"
    controls = {k: positions[order.index(k)] + description for k in "ABC"}
    selection = ("Which button is on the row whose label matches the entire requested label exactly? "
                 "Check all three rows. " if row else
                 "Which button has the requested icon exactly? Check all three buttons. ")
    direct = dict(type="choice", criteria={**controls, "none": "Missing or ambiguous match."},
                  instructions=selection + "Choose none for multiple matches or no exact match.")
    questions = dict(target=direct)
    if method == "verify":
        questions["count"] = dict(type="choice", instructions=f"How many times is the requested {noun} shown exactly?",
            criteria={"zero": "No exact match.", "one": "Exactly one match.", "many": "Two or more exact matches."})
        for key, spot in controls.items():
            questions[key] = dict(type="choice",
                instructions=f"Check only {spot} {key}. Does its {noun} exactly match the requested {noun}?",
                criteria={"yes": "Exact match.", "no": "Different, unclear, absent or covered."})
    body = json.dumps(dict(model="d1:2b", state=state, images=[png], questions=questions)).encode()
    start = time.perf_counter()
    answers = request("/v1/systemone", body)["answers"]
    elapsed = 1000 * (time.perf_counter() - start)
    choice = answers["target"]["choice"]
    assert choice in direct["criteria"]
    probs = {k: answers[k]["probabilities"]["yes"] for k in "ABC" if k in questions}
    return dict(method=method, choice=choice, confidence=answers["target"]["confidence"], evidence=probs,
                count=answers.get("count",{}).get("choice"),
                ms=round(elapsed, 3))


def checked(result, lower=0.5):
    scores = result["evidence"]
    matches = [key for key, p in scores.items() if p > lower]
    if len(matches) != 1 or any(p > 1-lower for k, p in scores.items() if k != matches[0]):
        return "none"
    return matches[0]


def scores(rows):
    for style in sorted(set(r["style"] for r in rows)):
        samples = [r for r in rows if r["style"] == style]
        direct = [r for r in samples if r["method"] == "direct"]
        batch = [r for r in samples if r["method"] == "verify"]
        print(style, "direct", *summarise(direct))
        print(style, "score", *summarise([dict(r, choice=r["choice"] if r["confidence"] >= .85 else "none") for r in direct]))
        print(style, "count", *summarise([dict(r, choice=r["choice"] if r["count"] == "one" else "none") for r in batch]))
        for cutoff in [0.5,0.8]:
            independent = [dict(r, choice=checked(r,cutoff)) for r in batch]
            agreement = [dict(r, choice=r["choice"] if r["choice"] == checked(r,cutoff) else "none") for r in batch]
            print(style, "individual", cutoff, *summarise(independent))
            print(style, "agreement", cutoff, *summarise(agreement))


def panel_data():
    for index, (verb, caption, names, target) in enumerate(CASES):
        for order in ["ABC", "BCA"]:
            yield ("rows", index, caption, order, panel(verb, names.split("|"), order), target, verb, names.split("|"))


def run(scenes, name):
    tasks = [(scene, method) for scene in scenes for method in ["direct", "verify"]]
    random.Random(439).shuffle(tasks)
    classify("Page", panel("Open", ["Page","Photo","File"], "CAB"), "CAB", "rows", "verify", "Open")
    root = Path("work/decision")
    root.mkdir(parents=True, exist_ok=True)
    rows = []
    with (root / f"{name}.jsonl").open("w") as output:
        for (style, i, caption, order, png, target, verb, _), method in tasks:
            result = classify(caption, png, order, style, method, verb)
            row = dict(id=f"{i:02d}-{order}", style=style, expected="none" if target is None else order[target], **result)
            print(json.dumps(row), file=output, flush=True)
            rows.append(row)
    scores(rows)


# The requested name comes first. The last three names are distinct distractors.
LABELS = [
    "Release 1.02|Release 1.20|Release 1.2|Release 1.01",
    "Katie|Katy|Kate|Kati",
    "Client 185|Client 158|Client 186|Client 165",
    "Apt 1B|Apt 18|Apt 8B|Apt 1D",
    "Export.pdf|Export.pdf.zip|Export.ppt|Exports.pdf",
    "Sep 17|Sep 7|Sep 27|Sep 11",
    "Site staging|Site|Site staging 2|Staging",
    "Lane B|Lane 8|Lane D|Lane E",
    "Taylor Ng|Taylor Ngo|Taylor N|Tayler Ng",
    "Build 4500|Build 450|Build 4501|Build 4050",
    "Message|Messages|Messenger|New Message",
    "Project A|Project A1|Projects A|Project AA",
    "Sync|Sync All|Synced|Auto Sync",
    "Part 38|Part 83|Part 36|Part 88",
    "Docs|Doc|Dock|Docs beta",
    "USD 175.50|USD 175.05|USD 175.00|USD 178.50",
]
SYMBOLS = {
    "left arrow": [(20,0),(-20,0),(-5,-15),(-20,0),(-5,15)],
    "right arrow": [(-20,0),(20,0),(5,-15),(20,0),(5,15)],
    "up arrow": [(0,20),(0,-20),(-15,-5),(0,-20),(15,-5)],
    "down arrow": [(0,-20),(0,20),(-15,5),(0,20),(15,5)],
    "plus": [(-18,0),(18,0),(0,0),(0,-18),(0,18)],
    "minus": [(-18,0),(18,0)],
    "cross": [(-15,-15),(15,15),(0,0),(-15,15),(15,-15)],
    "check mark": [(-19,0),(-5,14),(19,-14)],
    "play": [(-12,-18),(18,0),(-12,18),(-12,-18)],
    "pause": [(-9,-18),(-9,18)],
    "stop": [(-16,-16),(16,-16),(16,16),(-16,16),(-16,-16)],
    "rewind": [(0,-15),(-19,0),(0,15),(0,0),(19,15),(19,-15),(0,0),(0,-15)],
}


SHAPES = ["arrow pointing left", "arrow pointing right", "arrow pointing up", "arrow pointing down",
          "plus (+)", "minus (-)", "X", "check mark (✓)", "right-pointing triangle (play)",
          "two vertical bars (pause)", "square (stop)", "double triangle pointing left (rewind)"]


def render(names, order, icons, dark, size, compact=False):
    bg, ink, fill = ("#17171c","#f1f4ff","#393941") if dark else ("#fff","#161628","#eeeef6")
    image = Image.new("RGB", (384, 128 if icons else 216), bg)
    draw = ImageDraw.Draw(image)
    font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", size)
    for i, (name, key) in enumerate(zip(names, order)):
        if icons:
            x = 64 + 128*i
            if not compact:
                draw.rounded_rectangle((x-45,10,x+45,90), radius=12, fill=fill)
            draw.text((x,107), key, font=font, anchor="mm", fill=ink)
            if name == "circle":
                draw.ellipse((x-12,38,x+12,62), outline=ink, width=3)
            elif name == "diamond":
                draw.line((x,34,x+16,50,x,66,x-16,50,x,34), fill=ink, width=3)
            elif name == "menu":
                for y in [40,50,60]:
                    draw.line((x-14,y,x+14,y), fill=ink, width=3)
            elif name == "dots":
                for cx in (x-10,x,x+10):
                    draw.ellipse((cx-3,47,cx+3,53), fill=ink)
            elif name:
                scale, width = (.65, 3) if compact else (1, 5)
                draw.line([(x+dx*scale,50+dy*scale) for dx,dy in SYMBOLS[name]], fill=ink, width=width)
                if name == "pause":
                    draw.line((x+9*scale,50-18*scale,x+9*scale,50+18*scale), fill=ink, width=width)
            else:
                draw.rectangle((x-34,20,x+34,80), fill="#888")
        else:
            y = 36 + 72*i
            draw.rounded_rectangle((12,y-22,131,y+22), radius=8, fill=fill)
            draw.text((71,y), key+"   Open", font=font, anchor="mm", fill=ink)
            if name:
                draw.text((150,y), name, font=font, anchor="lm", fill=ink)
            else:
                draw.rectangle((144,y-16,360,y+16), fill="#888")
    data = BytesIO()
    image.save(data, format="PNG")
    return base64.b64encode(data.getvalue()).decode()


def challenge():
    rng = random.Random(873)
    symbols = list(SYMBOLS)
    icons = [[s] + [v for v in symbols[i//4*4:i//4*4+4] if v != s] for i,s in enumerate(symbols)]
    for style, groups in (("rows", [row.split("|") for row in LABELS]), ("icons", icons)):
        for i, (caption, a, b, c) in enumerate(groups):
            negative = ([a,b,c], [caption,caption,a], [a,None,b])[i%3]
            for j, names in enumerate(([caption,a,b], negative)):
                rng.shuffle(names)
                target = names.index(caption) if names.count(caption) == 1 else None
                for order in ["ABC","BCA"]:
                    png = render(names, order, style == "icons", (i+j)%2, [15,17,20][(i//3+j)%3])
                    yield style, i*2+j, caption, order, png, target, "Open", names


def compact_icons(novel=False):
    rng = random.Random(320)
    for i, caption in enumerate(SYMBOLS):
        a, b, c = rng.sample([s for s in SYMBOLS if s != caption], 3)
        other = ("diamond", "menu", "dots")[i%3] if novel else "circle"
        negative = [a, other, b] if i%2 else [caption, caption, c]
        for j, names in enumerate(([caption, other, a], negative)):
            rng.shuffle(names)
            for order in ("CAB", "ACB"):
                png = render(names, order, True, (i//2+j)%2, 16, compact=True)
                yield "icons", i*2+j, caption, order, png, None if j else names.index(caption), "Open", names


def identify(png, caption, order, shapes, rejects):
    # No requested target in the model input. One inventory can answer any of these requests.
    names = {f"s{i}": name for i, name in enumerate(SYMBOLS)}
    vocabulary = dict(zip(names, SHAPES, strict=True)) if shapes else dict(names)
    if rejects:
        vocabulary.update(covered="solid gray rectangle", circle="hollow circle")
        names["covered"] = names["circle"] = "unknown"
    names["unknown"] = vocabulary["unknown"] = "Other, covered or unclear."
    questions = {k: dict(type="choice", criteria=vocabulary, instructions=f"Identify the {pos} icon.")
                 for k, pos in zip(order, ("left", "middle", "right"))}
    body = json.dumps(dict(model="d1:2b", state="Three toolbar icons.", images=[png], questions=questions)).encode()
    start = time.perf_counter()
    answers = request("/v1/systemone", body)["answers"]
    elapsed = 1000 * (time.perf_counter() - start)
    predicted = {k: names[answers[k]["choice"]] for k in order}
    keys = [k for k in order if predicted[k] == caption]
    confidence = {k: answers[k]["confidence"] for k in order}
    return dict(names=predicted, confidence=confidence, choice=keys[0] if len(keys) == 1 else "none",
                ms=round(elapsed, 3))


def inventory(scenes, name, shapes=False, rejects=False):
    icons = [s for s in scenes if s[0] == "icons"]
    random.Random(711).shuffle(icons)
    trials = []
    with Path(f"work/decision/{name}.jsonl").open("w") as output:
        for _, i, caption, order, png, target, _, _ in icons:
            result = identify(png, caption, order, shapes, rejects)
            row = dict(id=f"{i:02d}-{order}", expected="none" if target is None else order[target], **result)
            print(json.dumps(row), file=output, flush=True)
            trials.append(row)
    print(name, *summarise(trials))
    audit(scenes, trials)
    if rejects:
        gated = [dict(r, choice=r["choice"] if r["confidence"].get(r["choice"], 0) >= .85 else "none")
                 for r in trials]
        print(name, "score", *summarise(gated))
        audit(scenes, trials, cutoff=.85)


def audit(scenes, trials, cutoff=0):
    # Test every supported request on the same inventory, including absent symbols.
    expected = {f"{i:02d}-{order}": dict(zip(order, names)) for style, i, _, order, _, _, _, names in scenes
                if style == "icons"}
    valid = incorrect = missed = 0
    for row in trials:
        for symbol in SYMBOLS:
            truth = [k for k, v in expected[row["id"]].items() if v == symbol]
            proposed = [k for k, v in row["names"].items() if v == symbol]
            if len(proposed) == 1 and row["confidence"][proposed[0]] < cutoff:
                proposed = []
            valid += len(truth) == 1
            incorrect += len(proposed) == 1 and proposed != truth
            missed += len(truth) == 1 and len(proposed) != 1
    print("all requests: valid, incorrect, missed", valid, incorrect, missed)


def ocr(scenes):
    rows = [s for s in scenes if s[0] == "rows"]
    requests = [json.dumps(dict(image=png, label=caption, order=order)) for _, _, caption, order, png, _, _, _ in rows]
    output = subprocess.run(["work/decision/row-ocr"], input="\n".join([requests[0], *requests]),
                            capture_output=True, text=True, check=True)
    trials = []
    for (_, i, _, order, _, target, _, _), result in zip(rows, output.stdout.splitlines()[1:], strict=True):
        fast, ms, accurate, slow_ms = result.split()
        choice = accurate if fast == "none" else fast
        elapsed = float(ms) + (float(slow_ms) if fast == "none" else 0)
        trials.append(dict(id=f"{i:02d}-{order}", expected="none" if target is None else order[target],
                           choice="none" if choice == "ambiguous" else choice, ms=elapsed))
    print("rows OCR", *summarise(trials))


if __name__ == "__main__":
    run(list(panel_data()), "evidence-calibration")
    scenes = list(challenge())
    run(scenes, "evidence-holdout")
    inventory(scenes, "evidence-inventory")
    inventory(scenes, "evidence-shapes", shapes=True)
    inventory(scenes, "evidence-rejects", shapes=True, rejects=True)
    ocr(scenes)
    compact = list(compact_icons())
    run(compact, "evidence-small")
    inventory(compact, "evidence-small-inventory")
    inventory(compact, "evidence-small-shapes", shapes=True)
    inventory(compact, "evidence-small-rejects", shapes=True, rejects=True)
    novel = list(compact_icons(novel=True))
    run(novel, "evidence-novel")
    inventory(novel, "evidence-novel-rejects", shapes=True, rejects=True)
