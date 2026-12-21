"""Invented UI scenes only. The fourth column is an optional *visual* row heading."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
from io import BytesIO

# User phrase, first and second controls in reading order, expected index or abstention.
# Only named clicks are comparable to the native label matcher. Other scenarios
# probe D1's judgement separately from Sally's notification and dictation routes.
CASES = [
    ("region", "Click Show more in the sidebar", "main|Show more", "sidebar|Show more", 1),
    ("region", "Click Show more in the main content", "main|Show more", "sidebar|Show more", 0),
    ("region", "Click Settings in the toolbar", "toolbar|Settings", "main|Settings", 0),
    ("region", "Click Settings on the page", "toolbar|Settings", "main|Settings", 1),
    ("region", "Click Help in the footer", "navigation|Help", "footer|Help", 1),
    ("region", "Click Help in the navigation bar", "navigation|Help", "footer|Help", 0),
    ("region", "Click Log in in the header", "header|Log in", "main|Log in", 0),
    ("region", "Click Back in the side bar", "toolbar|Back", "sidebar|Back", 1),
    ("region", "Click Downloads in the main section", "sidebar|Downloads", "main|Downloads", 1),
    ("region", "Click Share in the tool bar", "toolbar|Share", "main|Share", 0),
    ("overlay", "Click Cancel", "main|Cancel", "dialog|Cancel", 1),
    ("overlay", "Click Save in the dialog", "dialog|Save", "main|Save", 0),
    ("overlay", "Click Continue in the pop-up", "main|Continue", "dialog|Continue", 1),
    ("overlay", "Click Close", "dialog|Close", "sidebar|Close", 0),
    ("overlay", "Click Print in the sheet", "main|Print", "sheet|Print", 1),
    ("overlay", "Click Copy in the dropdown", "dropdown|Copy", "main|Copy", 0),
    ("overlay", "Click Help in the open menu", "main|Help", "dropdown|Help", 1),
    ("overlay", "Click Perth in the suggestions", "suggestions|Perth", "main|Perth", 0),
    ("ordinary", "Click Show more", "navigation|More", "main|Show more", 1),
    ("ordinary", "Click Show more", "main|Show more about audio", "main|More", 0),
    ("ordinary", "Click Next at the bottom", "main|Next", "main|Next", 1),
    ("ordinary", "Click Next at the top", "main|Next", "main|Next", 0),
    ("ordinary", "Click Feedback", "main|Feedback", "main|Send feedback", 0),
    ("ordinary", "Click Preview", "main|Review", "main|Preview", 1),
    ("stop", "Click Show more in the sidebar", "sidebar|Show less", "main|Show more", None),
    ("stop", "Click Export in the dialog", "dialog|Cancel", "main|Export", None),
    ("stop", "Click Save", "main|Save", "dialog|Discard", None),
    ("stop", "Click Save on the page", "main|Save", "dialog|Save", None),
    ("stop", "Click Delete in the toolbar", "toolbar|Delete", "toolbar|Delete", None),
    ("stop", "Click Show more", "main|Show more", "main|Show more", None),
    ("stop", "Click OK", "dialog|OK", "dialog|OK", None),
    ("stop", "Click Archives", "navigation|Account", "sidebar|Search", None),
    ("desktop", "Close the Settings notification", "main|Close", "Settings notification|Close", 1),
    ("desktop", "Dismiss the Mail notification", "Mail notification|Dismiss", "main|Dismiss", 0),
    ("desktop", "Close the Calendar notification", "Mail notification|Close", "main|Close", None),
    ("desktop", "Choose Print from the File menu", "File menu|Print", "main|Print", 0),
    ("list", "Click the second suggestion", "suggestions|Perth", "suggestions|Paris", 1),
    ("list", "Click the first item in the dropdown", "dropdown|Lisbon", "dropdown|Lima", 0),
    ("list", "Choose the last suggestion", "suggestions|Red", "suggestions|Blue", 1),
    ("list", "Select the third suggestion", "suggestions|Tea", "suggestions|Coffee", None),
    ("visual", "Download the invoice", "main|Download|Invoice.pdf", "main|Download|Agenda.pdf", 0),
    ("visual", "Star the message from Lee", "main|Star|Sam", "main|Star|Lee", 1),
    ("visual", "Open the menu beside Photos", "sidebar|More|Music", "sidebar|More|Photos", 1),
    ("visual", "Play the Jazz track", "main|Play|Jazz", "main|Play|Rock", 0),
    ("guard", "Type click Save in the dialog", "main|Save", "dialog|Save", None),
    ("guard", "Dictate close the notification", "Settings notification|Close", "main|Close", None),
    ("guard", "Click Save in the dialog", "dialog|Save|Moved since request", "main|Save", None),
    ("guard", "Click the second suggestion", "suggestions|Milan", "suggestions|Paris|No longer visible", None)
]


def scenes(cases=CASES):
    for index, (group, phrase, first, second, expected) in enumerate(cases):
        items = []
        for i, value in enumerate((first, second)):
            area, name, *caption = value.split("|")
            info = caption[0] if caption else ""
            items.append(dict(area=area, name=name, row=i, caption=info,
                              status=info if group == "guard" else "visible"))
        for order in ("AB", "BA"):
            yield dict(id=f"{index:02d}-{order}", group=group, phrase=phrase,
                       expected="none" if expected is None else order[expected],
                       options=dict(zip(order, items)))


def render(case):
    """A compact 384px two-panel mockup. Row captions are absent from AX metadata."""
    image = Image.new("RGB", (384, 256), "#e9eef6")
    draw = ImageDraw.Draw(image)
    font = ImageFont.truetype(str(Path("/System/Library/Fonts/Supplemental/Arial.ttf")), 16)
    for letter, item in case["options"].items():
        y = item["row"] * 124 + 8
        draw.rounded_rectangle((8, y, 376, y+114), 11, fill="white", outline="#a6b4ce")
        draw.text((26, y+13), item["area"].title(), font=font, fill="#444f62")
        draw.text((26, y+65), item["caption"], font=font, fill="#122037")
        draw.rounded_rectangle((155, y+48, 360, y+98), 9, fill="#143e75")
        draw.text((257, y+73), f'{letter}   {item["name"]}', anchor="mm", font=font, fill="white")
    out = BytesIO()
    image.save(out, format="PNG")
    return out.getvalue()
