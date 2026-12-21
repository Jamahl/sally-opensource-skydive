"""Exercise only local next-token prediction on mock text, never send app events."""
from data import LABELS, PROMPT, TOKENS, examples, normalize
from pathlib import Path
import http.client, json, time, statistics, sys

name = 'sally-router:candidate' if '--candidate' in sys.argv else (
    'sally-router:v1' if '--v1' in sys.argv else 'sally-router:v2.1')
client = http.client.HTTPConnection('127.0.0.1',11437,timeout=25)
def post(path,**params):
    client.request('POST','/api/'+path,json.dumps(dict(model=name,**params)),{'Content-Type':'application/json'})
    r = client.getresponse()
    assert r.status == 200, r.status
    return json.loads(r.read())
info = post('show')
assert info['details']['family']=='gemma3' and not info.get('remote_host') and not info.get('remote_model')
def run(text):
    t=time.perf_counter()
    d=post('generate',prompt=PROMPT.format(text),stream=False,raw=True,
           options={'num_predict':1,'temperature':0,'num_ctx':512},keep_alive='15m')
    return d['response'],(time.perf_counter()-t)*1000
print('warmup',run('open another tab'),flush=True)
examples()  # Check held-out split integrity before scoring.
for suite in ('test.tsv', 'challenge.tsv', 'navigation.tsv', 'holdout.tsv'):
    elapsed = []
    correct = outside = wrong = 0
    for row in Path(__file__).with_name(suite).read_text().splitlines():
        key,text = row.split('\t')
        label = TOKENS[LABELS.index(key)]
        s,t = run(normalize(text))
        elapsed.append(t)
        correct += s == label
        outside += s != '0' and label == '0'
        wrong += label != '0' and s not in ('0', label)
        print(json.dumps(dict(utterance=text,expected=label,token=s,ms=round(t,2))),flush=True)
    print(suite, 'correct', correct, '/', len(elapsed), 'outside proposals', outside, 'wrong', wrong,
          'median', statistics.median(elapsed), 'p95', sorted(elapsed)[int(.95*len(elapsed))])
