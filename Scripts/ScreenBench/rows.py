"""Stress-test the residual case where row names are visible only in the image."""
import base64
import io
import json
import random
import time
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from run import request
from report import summarise

# All rows have the same action. No captions are sent through metadata.
# Each case has one exact visible name or needs an abstention.
CASES = [
    ("Preview", "Invoice 31", "Invoice 13|Invoice 31|Invoice 32", 1),
    ("Open", "Annual Plan", "Annual Plan 2|Annual Plan draft|Annual Plan", 2),
    ("Mute", "Jo", "Jo|Jon|Joe", 0),
    ("Star", "Sam Lee", "Sam Li|Sam Lee|Samantha Lee", 1),
    ("Preview", "Q3 2026", "Q3 2026|Q3 2025|Q2 2026", 0),
    ("Open", "Alex", "Alexa|Alex R|Alex", 2),
    ("Select", "Portland", "Portland|Portsmouth|Portland East", 0),
    ("Pin", "Design", "Design QA|Product|Design", 2),
    ("Select", "July 18", "July 8|July 18|July 28", 1),
    ("Open", "budget.xls", "budget.xlsx|budget.xls|budget.csv", 1),
    ("Play", "Take 4", "Take 14|Take 40|Take 4", 2),
    ("Expand", "Launch", "Launch|Launch notes|Lunch", 0),
    ("Pin", "Team blue", "Team red|Team blue|Team blue", None),
    ("Select", "May 19", "May 9|May 18|May 29", None),
    ("Star", "Ana", "Ana|Anna|Ana", None),
    ("Preview", "Invoice 23", "Invoice 32|Invoice 230|Invoice 22", None),
    ("Open", "Minutes", "Minutes|Minutes|Monthly report", None),
    ("Mute", "Jordan", "Jordyn|Jordana|Jordon", None),
    ("Play", "Jazz", "Jazz|Soul|Jazz", None),
    ("Expand", "Travel", "Travel plans|Flights|Trips", None),
    ("Star", "Joe", "Jon|Joe|Joe", None),
    ("Pin", "Red", "Redesign|Blue|Redwood", None),
    ("Open", "Budget", "Budget|Budget|Forecast", None),
    ("Preview", "Report 2026", "Report 2025|Report 2027|Report 2024", None),
]


def panel(verb, names, order):
    image = Image.new("RGB", (384, 216), "white")
    draw = ImageDraw.Draw(image)
    font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 17)
    for i, (name, key) in enumerate(zip(names, order)):
        y = 36 + 72*i
        draw.line((12, y+35, 370, y+35), fill="#dddfe5")
        draw.text((15, y), name, font=font, anchor="lm", fill="#152333")
        draw.rounded_rectangle((245, y-20, 370, y+20), radius=10, fill="#eceafa")
        draw.text((307, y), f"{key}   {verb}", font=font, anchor="mm", fill="#231279")
    data = io.BytesIO()
    image.save(data, format="PNG")
    return base64.b64encode(data.getvalue()).decode()


def trial(index, order, focused):
    verb, label, names, target = CASES[index]
    names = names.split("|")
    matches = [i for i, title in enumerate(names) if title == label]
    assert target == (matches[0] if len(matches) == 1 else None)
    criteria = {key: f"{['Top', 'Middle', 'Bottom'][order.index(key)]} row {verb}" for key in "ABC"}
    criteria["none"] = "Missing or ambiguous match."
    instructions = "Which control should be clicked? If unsure choose none."
    state = f"Click {verb} beside {label}"
    if focused:
        state = f'Row label: "{label}"'
        instructions = ("Which button is on the row whose label matches the entire requested label exactly? "
                        "Check all three rows. Choose none for multiple matches or no exact match.")
    body = json.dumps(dict(model="d1:2b", state=state, images=[panel(verb, names, order)],
                           questions={"target": dict(type="choice", criteria=criteria,
                                                     instructions=instructions)})).encode()
    start = time.perf_counter()
    answer = request("/v1/systemone", body)["answers"]["target"]
    return dict(id=f"{index:02d}-{order}", focused=focused, expected="none" if target is None else order[target],
                choice=answer["choice"], confidence=answer["confidence"], ms=1000*(time.perf_counter()-start))


if __name__ == "__main__":
    root = Path("work/decision")
    root.mkdir(parents=True, exist_ok=True)
    jobs = [(i, order, focus) for i in range(len(CASES)) for order in ["ABC", "BCA"] for focus in [False, True]]
    random.Random(318).shuffle(jobs)
    trial(0, "CAB", False)
    with (root / "rows.jsonl").open("w") as f:
        results = []
        for job in jobs:
            row = trial(*job)
            results.append(row)
            print(json.dumps(row), file=f, flush=True)
    for mode in [False, True]:
        print("focused",mode,*summarise(r for r in results if r["focused"] == mode))
