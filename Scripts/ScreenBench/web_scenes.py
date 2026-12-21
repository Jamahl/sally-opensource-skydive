"""Offline 1280x720 targets. No personal screenshots, remote assets or model-driven input."""
from html import escape
from pathlib import Path
import subprocess
import tempfile

ROOT = Path("work/webmodels")
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
STYLE = """<meta charset="utf-8"><style>
*{box-sizing:border-box}body{margin:0;background:#f6f7f9;font:20px Arial;color:#182439}
div{position:absolute;display:flex;align-items:center;white-space:nowrap}
.btn{background:#154dab;color:white;border-radius:24px;justify-content:center;font-size:18px}
.card{background:white;border:1px solid #d9dfe7;border-radius:14px}
.link{font-weight:bold;color:#153c75;font-size:23px}.sub{color:#57677f;font-size:16px}
</style>"""


class Page:
    def __init__(self, key, background="#f6f7f9"):
        self.key = key
        self.html = STYLE + f'<body style="background:{background}">'
        self.cases = []

    def put(self, rect, text="", kind="", style=""):
        x, y, w, h = rect
        self.html += (f'<div class="{kind}" style="left:{x}px;top:{y}px;width:{w}px;'
                      f'height:{h}px;{style}">{escape(text)}</div>')
        return [x, y, x+w, y+h]

    def ask(self, phrase, box=None):
        self.cases.append(dict(id=f"{self.key}-{len(self.cases)+1}", phrase=phrase, box=box,
                               group=self.key, image=self.key+".png"))


def pages():
    p = Page("news", "white")
    p.put((0,0,1280,128),style="background:#062e60")
    logo = p.put((820,12,394,91),"The Guardian",style="font:bold 62px Georgia;color:white;letter-spacing:-4px")
    p.put((76,15,400,45),"Support independent journalism",style="color:#ffd954")
    p.put((72,133,900,45),"News     /     World     /     Sport     /     Culture     /     Lifestyle","link")
    p.put((72,200,600,54),"Top stories",style="font:bold 38px Georgia")
    p.put((842,207,360,50),"Newest",style="font:bold 32px Georgia")
    p.put((810,204,1,430),style="background:#afbdcd")
    headlines=[]
    for i,(by,title,side) in enumerate([
        ("Alicia Park","Founders turn to smaller teams","Cloud prices drop in Europe"),
        ("Marc Lee","New routes for electric trains","New video tools arrive"),
        ("Satya Nadella","A different approach to computing","Artists open a new gallery")]):
        y=276+110*i
        p.put((72,y,570,23),by+"   ·   20 min ago","sub")
        headlines.append(p.put((72,y+24,676,50),title,"link","font:bold 31px Georgia"))
        box=p.put((842,y,366,50),side,"link")
        if i==0: newest=box
    p.put((74,637,290,38),"About the Guardian","sub")
    p.ask("Click on the Guardian logo",logo)
    p.ask("Click the second main article",headlines[1])
    p.ask("Click on the first article in the newest section",newest)
    p.ask("Click on that article by Satya",headlines[2])
    p.ask("Click the article by Maya")
    yield p

    p=Page("results","white")
    p.put((92,40,823,70),"    best decision models for a Mac","card","border-radius:38px")
    p.put((97,135,440,45),"All     Images     News     Videos")
    p.put((514,135,85,45),"More ▾")
    p.put((96,203,765,1),style="background:#cfd3da")
    p.put((96,239,300,48),"✦   AI Overview","link")
    p.put((96,309,756,45),"Local models can interpret screenshots and choose a target.")
    p.put((96,362,756,45),"Speed depends on image size, hardware, and response length.")
    p.put((96,428,756,45),"Top picks for on-device inference","link")
    expand=p.put((96,510,752,63),"Show more   ⌄","btn","background:#e3edff;color:#12396f")
    p.put((905,208,310,394),"","card")
    p.put((933,244,226,49),"Related videos","link")
    p.put((933,311,265,128),"▶    Watch now","btn","background:#28425b")
    p.ask("Click on Show more",expand)
    p.ask("Play the video", [933,311,1198,439])
    p.ask("Click on Leaderboards")
    yield p

    p=Page("feed")
    p.put((50,80,200,60),"Home","link")
    p.put((50,145,220,60),"Notifications")
    p.put((50,211,200,60),"Bookmarks")
    p.put((928,86,268,414),"","card")
    p.put((963,115,200,39),"Who to follow","link")
    p.put((965,185,190,40),"Marc Andreessen")
    for i,(author,tweet) in enumerate([("Alex Jones","Marc just announced a new project."),("Marc Andreessen","Small models are getting surprisingly capable."),("Dana Teo","A walk along the river this morning.")]):
        y=48+211*i
        p.put((288,y,600,192),"","card")
        p.put((324,y+14,450,48),author,"link")
        body=p.put((300,y+65,578,72),tweet,style="padding-left:24px")
        p.put((321,y+141,300,37),"Reply        Repost        Like","sub")
        if i==1: marc=body
    p.ask("Click on the tweet by Marc, not his profile",marc)
    p.ask("Click the post directly under Marc's post",body)
    p.ask("Click the tweet by Jordan")
    yield p

    p=Page("dialog")
    p.put((70,65,1020,70),"Your account","link")
    p.put((80,480,184,46),"Cancel","btn")
    p.put((0,0,1280,720),style="background:#1624376b")
    p.put((407,123,466,461),"","card","box-shadow:0 16px 50px #1116")
    p.put((446,175,380,53),"Devin","link")
    p.put((446,248,400,40),"An update is ready to install.")
    p.put((446,286,400,40),"A helper tool requires authorisation.")
    p.put((443,409,394,52),"Use Password…","btn")
    cancel=p.put((443,482,394,52),"Cancel","btn","background:#e4e8ef;color:#13253b")
    p.ask("Press Cancel on that notification",cancel)
    p.ask("Click the Cancel button on the page behind the dialog")
    yield p

    p=Page("library")
    p.put((80,37,465,58),"Music library",style="font:bold 36px Arial")
    p.put((80,114,1100,525),"","card")
    for i,(title,artist) in enumerate([("Summer","Alex"),("Jazz","Mika"),("Blue","Pat"),("Night","Mel")]):
        y=155+i*112
        play=p.put((140,y,58,58),"▶","btn","border-radius:50%")
        p.put((238,y,240,58),title,"link")
        p.put((570,y,200,58),artist)
        more=p.put((1060,y,64,58),"•••",style="justify-content:center;font-weight:bold")
        if i==1: jazz=play
        if i==2: blue=more
    p.ask("Play the Jazz track",jazz)
    p.ask("Open the three dot menu beside Blue",blue)
    p.ask("Play the last track",play)
    yield p

    p=Page("form","white")
    p.put((84,30,260,47),"Profile settings","link")
    p.put((846,31,362,48),"    Search all settings","card")
    for i,name in enumerate(["Full name","Username","Work email"]):
        y=142+140*i
        p.put((158,y,400,40),name)
        field=p.put((158,y+43,609,60),"","card")
        if i==1: username=field
    p.put((160,600,160,48),"Save","btn")
    p.ask("Click the username input box",username)
    p.ask("Focus the work email field",field)
    p.ask("Click the password field")
    yield p

    p=Page("banner","white")
    p.put((86,70,820,94),"The changing face of publishing",style="font:bold 46px Georgia")
    p.put((86,193,930,44),"The second edition went to press early this morning.")
    p.put((86,277,400,40),"Read more","link")
    p.put((0,420,1280,300),style="background:#082b51;color:white")
    p.put((100,450,820,70),"Support independent journalism",style="font:bold 40px Georgia;color:white")
    p.put((100,534,370,56),"Donate today","btn","background:#ffdb41;color:#102242")
    close=p.put((1180,442,58,58),"×","btn","font-size:40px;background:#fff;color:#102242")
    p.ask("Can you get rid of that donation banner?",close)
    yield p


def render():
    ROOT.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for page in pages():
            file=ROOT/(page.key+".html")
            file.write_text(page.html)
            subprocess.run([CHROME,"--headless","--disable-background-networking","--no-first-run",
                            "--disable-sync","--disable-component-update","--user-data-dir="+tmp,
                            "--window-size=1280,720","--force-device-scale-factor=1",
                            "--screenshot="+str(file.with_suffix(".png").resolve()), file.resolve().as_uri()],
                           check=True,timeout=35,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    render()
