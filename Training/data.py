"""Synthetic speech only. Separate evaluation phrases and request frames by split."""
from pathlib import Path
import re

LABELS = ['other','newTab','newWindow','nextTab','prevTab','refresh','down','up','find',
          'addressBar','pageBack','pageForward','zoomIn','zoomOut']
TOKENS = '0123456789ABCD'
assert len(LABELS) == len(TOKENS)
PROMPT = 'Sally browser request: {}\nRoute:'
def normalize(s):
    return ' '.join(re.findall("[a-z0-9']+", s.lower().replace('’',"'")))

def examples():
    test = [(normalize(s), LABELS.index(k)) for k,s in
            (row.split('\t') for row in Path(__file__).with_name('test.tsv').read_text().splitlines())]
    reserved = {s for s,_ in test}
    commands = [
        'open another tab|give me a new tab|make a fresh tab|start a blank browser tab|create a new tab|pop open an extra tab|add one more tab|bring up another tab|give me a clean tab|open a separate tab|have an extra tab|have a new browser tab',
        'open another window|give me a new window|make a fresh window|start a blank browser window|create a new window|pop open an extra window|add one more window|bring up another window|give me a clean window|open a separate window|have an extra window|have a new browser window',
        'switch to the next tab|take me to the following tab|switch to the tab to my right|jump one tab ahead|move forward one tab|advance a tab|show my next tab|move one tab right|go one tab forward|show the tab on the right|take me to my next tab|switch to the tab after this one',
        'switch to the previous tab|take me to the preceding tab|switch to the tab to my left|jump one tab back|move backwards one tab|go back one tab|show my previous tab|move one tab left|go one tab backward|show the tab on the left|take me to my prior tab|switch to the tab before this one',
        'reload this site|refresh the current page|reload the tab|give the page a refresh|refresh the website|refresh this tab|load this page again|reload this browser page|refresh it|reload this one|refresh here|reload my current tab',
        'scroll a little down|go down a bit|keep going down|move down a little|scroll down more|move down the page|go further down|show me more below|take me lower|scroll down a few lines|go a bit lower|take the page down',
        'scroll a little up|go up a bit|keep going up|move up a little|scroll up more|move up the page|go further up|show me more above|take me higher|scroll up a few lines|go a bit higher|take the page up',
        'show the find bar|find on this page|open the find tool|bring up find|show the find box|open the in page search box|open the find toolbar|bring up the find field|search within this page|get the find panel ready|open page search|let me find text on this page',
        'focus on the address bar|select the url bar|take me to the address bar|highlight the web address|open the browser address field|go to the url field|select the current url|focus the location bar|highlight the address bar|put me in the address bar|move to the url box|take me to my browser address bar',
        'go back one page|go to the previous page|take me to the previous site|go back in my browser|take me back a page|return to the previous page|move back one page|go back a page|go one page back|take me back to the last website|go to my previous website|move one page back',
        'go forward one page|go to the next page in history|take me to the following site in history|go forward in my browser|take me forward a page|go forward in history|move forward one page|go forward a page|go one page forward|take me forward in the browser|go ahead in my browser history|move one page forward',
        'zoom in on this page|zoom in a little|make the page bigger|increase the zoom|zoom the page in|zoom in here|make this site larger|increase browser zoom|zoom in one step|zoom in on the website|make the website bigger|increase the page zoom',
        'zoom out on this page|zoom out a little|make the page smaller|decrease the zoom|zoom the page out|zoom out here|make this site smaller|decrease browser zoom|zoom out one step|zoom out on the website|make the website smaller|reduce the page zoom'
    ]
    groups = [v.split('|') for v in commands]
    variants = [
        'launch a clean tab|make me a separate tab|give me one more tab|open up another fresh browser tab',
        'launch a clean window|make me a separate window|give me one more window|open up another fresh browser window',
        'move a browser tab ahead|show what is in the tab after this|go to the tab one to the right|move to my next browser tab',
        'move a browser tab back|show what is in the tab before this|go to the tab one to the left|move to my previous browser tab',
        'update this page|give the site another reload|load the current site again|refresh the active browser tab',
        'go a bit farther down|scroll this page downward|move down by a little bit|show a little more below',
        'go a bit farther up|scroll this page upward|move up by a little bit|show a little more above',
        'find text within the page|show me page search|open the find field|bring up search on this site',
        'focus on the url|select the current web address|jump to the location field|place the cursor in the address box',
        'go backwards in the browser|go one website back|navigate back in history|move back a single page',
        'go forwards in the browser|go one website forward|navigate forward in history|move forward a single page',
        'increase this site zoom|zoom a bit further in|enlarge this website|make this webpage larger',
        'reduce this site zoom|zoom a bit further out|shrink this website|make this webpage smaller'
    ]
    def generate(check):
        rows = {}
        def add(label,s):
            s=normalize(s)
            if s in reserved: return
            assert rows.setdefault(s,label)==label
        for label,group in enumerate(groups,1):
            for i,verb in enumerate(group):
                if (i>=10)!=check: continue
                frames = ['would you kindly {}','could we {} now','{} if you would'] if check else [
                    '{}','please {}','could you {}','can we {}','{} please','i want you to {}',
                    'would you {} for me','can you just {}','let us {}','{} now']
                for frame in frames: add(label,frame.format(verb))
                negatives=['never {}','did you {}','write down {}','{} and open my notes'] if check else [
                    "don't {}","do not {}","how do i {}","she said {}","type {}","dictate {}",
                    "{} then click the link","wait before you {}","{} actually cancel that"]
                for frame in negatives: add(0,frame.format(verb))
        if not check:
            for label, terms in enumerate(variants,1):
                for verb in terms.split('|'):
                    for frame in ['{}','please {}','{} for me','can we {} please','could you just {}',
                                  'would you mind {}','i would like to {}','let me {}','{} right now']:
                        add(label,frame.format(verb))
                    for frame in ['how can i {}','{} no wait','{} then open a tab','{} twice',
                                  'please type {}','why did you {}','{} and copy it','i never said {}']:
                        add(0,frame.format(verb))
        for label,terms in enumerate([
            'a fresh tab|another tab|one more browser tab|a new tab|a blank tab|an extra tab',
            'a fresh window|another window|one more browser window|a new window|a blank window|an extra window',
            'the tab on the right|my next tab|the following tab',
            'the tab on the left|my previous tab|the prior tab',
            'a page refresh|this tab reloaded|a reload',
            'a little further down|a bit lower|a little more below',
            'a little further up|a bit higher|a little more above',
            'the find bar|the find box|the page search toolbar',
            'the address bar|the url bar|the current url selected',
            'the previous page|to go back one page',
            'to go forward one page|to move forward in history',
            'to zoom in|the page bigger',
            'to zoom out|the page smaller'],1):
            for noun in terms.split('|'):
                for prefix in (['i could use'] if check else ['i need','can i get','i want','give me',"i'd like","let's have"]):
                    add(label,f'{prefix} {noun}')
                for prefix in (['is that'] if check else ['we have','you have','i saw',"i don't want",'is there','the email says']):
                    add(0,f'{prefix} {noun}')
        extra = ('read that page|which tab is open|undo my change|turn sound on|move the selected tab right|i meant a different action|not that tab' if check else
                 'copy this|highlight the first paragraph|pause the video|open chrome|select this link|move this tab right|move the tab to the left|reorder tabs|enter my username|move my current tab to the right|no need to scroll up|close this tab|close the next tab|scroll until you see pricing|type new tab|i said go down|stop|cancel|what is a tab|where is the find bar located|is the search box open|turn volume up|go to the top|go to the bottom|go back|go forward|go to the next page|copy the current url|zoom in on the map|zoom out twice|open the link in a new tab|write in the box|copy the headline|do nothing|press enter|go to example dot com')
        for s in extra.split('|'):add(0,s)
        return list(rows.items())
    train,valid=generate(False),generate(True)
    assert set(dict(train)).isdisjoint(dict(valid))
    seen = set(dict(train)) | set(dict(valid)) | reserved
    for name in ('challenge.tsv', 'navigation.tsv', 'holdout.tsv'):
        for row in Path(__file__).with_name(name).read_text().splitlines():
            key, text = row.split('\t')
            assert key in LABELS and normalize(text) not in seen, row
            seen.add(normalize(text))
    return train,valid,test

if __name__=='__main__':
    from collections import Counter
    for split in examples(): print(len(split),Counter(y for _,y in split))
