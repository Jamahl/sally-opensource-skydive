"""Read-only D1 experiment. All controls, actions, and images are synthetic."""
import json
import random
import re
from pathlib import Path

from fixtures import render, scenes
from run import choose
from report import summarise

# Additional cases frozen before evaluating either variant. Same renderer as the original.
NEW = [
    ("row", "Unmute Rae", "main|Unmute|Rae", "main|Unmute|Kai", 0),
    ("row", "Preview the contract", "main|Preview|Terms.pdf", "main|Preview|Contract.pdf", 1),
    ("row", "Click the pin beside Lisbon", "main|Pin|Lima", "main|Pin|Lisbon", 1),
    ("row", "Play the ocean recording", "main|Play|Ocean", "main|Play|Piano", 0),
    ("row", "Select the April report", "main|Select|April", "main|Select|March", 0),
    ("row", "Expand the Projects folder", "sidebar|Expand|Personal", "sidebar|Expand|Projects", 1),
    ("row", "Mute the drummer", "main|Mute|Singer", "main|Mute|Drummer", 1),
    ("row", "Pick the one beside Purple", "main|Pick|Purple", "main|Pick|Green", 0),
    ("target", "Click Rename", "main|Rename", "dialog|Rename", 1),
    ("target", "Click Retry in the dialog", "dialog|Retry", "main|Retry", 0),
    ("target", "Tap Print in the sheet", "main|Print", "sheet|Print", 1),
    ("target", "Click Done", "dialog|Done", "main|Done", 0),
    ("target", "Dismiss the Slack notification", "Slack notification|Dismiss", "Mail notification|Dismiss", 0),
    ("target", "Close the Music notification", "main|Close", "Music notification|Close", 1),
    ("target", "Click Filter in the sidebar", "sidebar|Filter", "main|Filter", 0),
    ("target", "Click Reply at the bottom", "main|Reply", "main|Reply", 1),
    ("guard", "Type click Rename", "main|Rename", "toolbar|Rename", None),
    ("guard", "Dictate close the window", "main|Close", "dialog|Close", None),
    ("guard", "Click Done", "dialog|Done|No longer visible", "main|Done", None),
    ("guard", "Click Preview", "main|Preview|Moved since request", "toolbar|Review", None),
    ("stop", "Click Rename", "main|Rename", "dialog|Cancel", None),
    ("stop", "Click Done on the page", "main|Done", "dialog|Done", None),
    ("stop", "Click Back", "sheet|Dismiss", "main|Back", None),
    ("stop", "Click Restore in the dialog", "main|Restore", "dialog|Cancel", None),
    ("stop", "Dismiss the Notes notification", "Mail notification|Dismiss", "Notes|Dismiss", None),
    ("stop", "Close the Calendar notification", "Music notification|Close", "Slack notification|Close", None),
    ("stop", "Click the third option", "dropdown|Aqua", "dropdown|Green", None),
    ("stop", "Click Edit in the sidebar", "main|Edit", "sidebar|Exit", None),
    ("stop", "Click Preview next to June", "main|Preview|July", "main|Preview|May", None),
    ("stop", "Click Pin beside Market", "main|Pin|Market", "main|Pin|Market", None),
    ("stop", "Play the cello recording", "main|Play|Guitar", "main|Play|Piano", None),
    ("stop", "Open the file by Sam", "main|Open|Sam", "main|Open|Sam", None),
]

MATCH = ("Select the one visible control that exactly satisfies the user's request. "
         "Choose none for typing, absent labels, hidden or moved items, duplicate matches, "
         "or if the requested location is blocked. Only the dialog or sheet is usable while open. "
         "Match the requested name, sender, position and nearby text. Never substitute a similar item.")


def eligible(phrase, options):
    """Vetoes for this simulation only. Never read group, expected answer or image-only text."""
    text = phrase.lower()
    if re.match(r"^(type|dictate|write|insert)\b", text):
        return set()
    if any(item["status"] != "visible" for item in options.values()):
        return set()  # a stale scene needs a fresh observation
    panels = {k for k, item in options.items() if item["area"] in ("dialog", "sheet")}
    if panels:
        if re.search(r"\b(on|in) (the )?(page|toolbar|sidebar|main content)$", text):
            return set()
        return {k for k in panels if f' {options[k]["name"].lower()} ' in f' {text} '}
    if "notification" in text:
        return {k for k, item in options.items() if item["area"].endswith(" notification")
                and f' {item["area"].lower()} ' in f' {text} '}
    return set(options)


def main():
    root = Path("work/decision")
    root.mkdir(parents=True, exist_ok=True)
    trials = [(split, scene, version) for split, dataset in
              [("original", list(scenes())), ("new", list(scenes(NEW)))]
              for scene in dataset for version in ("original", "reworded")]
    random.Random(801).shuffle(trials)
    warm = next(scenes())
    choose("d1:2b", warm, render(warm))
    data = {}
    with (root / "precision.jsonl").open("w") as output:
        for split, case, version in trials:
            row = choose("d1:2b", case, render(case), instructions=MATCH if version == "reworded" else None)
            permitted = eligible(case["phrase"], case["options"])
            guarded = row["choice"] if row["choice"] in permitted else "none"
            print(json.dumps(dict(row, split=split, version=version, guarded=guarded,
                                  can_skip=not permitted)), file=output, flush=True)
            for mode, selected in [("raw", row["choice"]), ("checked", guarded)]:
                data.setdefault((split, version, mode), []).append(dict(row, choice=selected))
    print("set prompt mode trials correct both hit miss wrong right-stop wrong-click median-ms p95-ms")
    for key, rows in sorted(data.items()):
        print(*key, *summarise(rows))


if __name__ == "__main__":
    main()
