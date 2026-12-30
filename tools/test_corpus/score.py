"""Scores engines and the merged final text on the 1,200 sentences.
A meaning error is a missing key side/number/unit/negation/look-alike term, or an extra
side, number, negation or opposite look-alike word that is not in the true sentence."""
import sys, json, re, jiwer
from collections import defaultdict
sys.path.insert(0, "/tmp/claude-0/s/232121978780/scratchpad/big")
from norm import norm
D = "/tmp/claude-0/s/232121978780/scratchpad/big"
S = json.load(open(f"{D}/sentences.json"))
def tsv(name): return {l.split('\t')[0]: (l.split('\t')[1] if '\t' in l else '') for l in open(f"{D}/{name}.tsv").read().splitlines()}
CRIT = {'side', 'number', 'unit', 'negation', 'lookalike'}
SIDES = {'left', 'right', 'bilateral'}; NEG = {'no', 'not', 'without'}
PAIRS = {'hyperechoic':'hypoechoic','hypoechoic':'hyperechoic','hyperintense':'hypointense','hypointense':'hyperintense','ileum':'ilium',
         'medial':'lateral','lateral':'medial','anterior':'posterior','posterior':'anterior','proximal':'distal','distal':'proximal',
         'hepatopetal':'hepatofugal','hepatofugal':'hepatopetal','direct':'indirect','indirect':'direct','isoechoic':'hypoechoic'}
def errors(o, hyp):
    h = norm(hyp); r = norm(o['ref']); out = []
    for k in o['keys']:
        kk = norm(k['k'])
        if kk not in h: out.append((k['cat'], 'missing', k['k']))
    ht, rt = h.split(), r.split()
    for w in set(ht):
        if w in SIDES and w not in rt: out.append(('side', 'extra', w))
        if w in NEG and w not in rt: out.append(('negation', 'extra', w))
        if re.fullmatch(r'\d+(\.\d+)?', w) and w not in rt: out.append(('number', 'extra', w))
        if w in PAIRS and w not in rt and PAIRS[w] in rt: out.append(('lookalike', 'extra', w))
    return out
def meaning(errs): return [e for e in errs if e[0] in CRIT]
def report(name, texts, flags=None, critflags=None):
    ids = [f"{o['id']:04d}" for o in S]
    wer = jiwer.wer([norm(o['ref']) for o in S], [norm(texts.get(i, '')) for i in ids]) * 100
    sent_meaning = 0; by_cat = defaultdict(int); keys_by_cat = defaultdict(int); unflagged = []; flagged = 0; false_alarm = 0
    by_group = defaultdict(lambda: [0, 0])
    for o, i in zip(S, ids):
        e = errors(o, texts.get(i, '')); m = meaning(e)
        for k in o['keys']: keys_by_cat[k['cat']] += 1
        for c, kind, w in e: by_cat[c] += 1
        if m: sent_meaning += 1
        f = flags[i] if flags else 0
        if f: flagged += 1
        if f and not e: false_alarm += 1
        if m and not f: unflagged.append((i, o['ref'], texts.get(i, ''), m))
        g = f"{o['accent']}/{o['cond']}"; by_group[g][0] += 1; by_group[g][1] += bool(m)
    print(f"\n== {name}")
    print(f"errors per 100 words {wer:.1f}; sentences with a meaning error {sent_meaning} of {len(S)} ({100*sent_meaning/len(S):.1f}%)")
    print("errors by kind (missing or extra): " + ", ".join(f"{c} {by_cat[c]}/{keys_by_cat[c]}" for c in ['side','number','unit','negation','lookalike','medical']))
    if flags is not None:
        print(f"sentences flagged {flagged} ({100*flagged/len(S):.1f}%); flagged with nothing wrong {false_alarm}; MEANING ERROR WITH NO FLAG {len(unflagged)} ({100*len(unflagged)/len(S):.2f}%)")
    return unflagged, by_group
med, par = tsv('medasr'), tsv('parakeet')
report('Parakeet alone', par); _, gm = report('MedASR alone', med)
merged = {f"{json.loads(l)['id']}": json.loads(l) for l in open(f"{D}/merged.jsonl")} if len(sys.argv) < 2 else {}
mt = {i: m['text'] for i, m in merged.items()}; mf = {i: m['flags'] for i, m in merged.items()}
un, g = report('FINAL (MedASR + Parakeet merged, as in the app)', mt, mf)
print("\nby accent/condition: sentences with a meaning error in the final text")
for k in sorted(g): print(f"  {k:16} {g[k][1]:3d} of {g[k][0]}")
print("\nmeaning errors with no flag:")
for i, ref, hyp, m in un: print(f"  {i} {m}\n     true:  {ref}\n     final: {hyp}")
