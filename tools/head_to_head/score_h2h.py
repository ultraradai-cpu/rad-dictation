"""Scores several dictation outputs of the same script the same way.

usage: python3 score_h2h.py script.json NAME=output.txt [NAME=output.txt ...]

Each output file is the whole dictated text pasted as it came out (any line breaks).
Punctuation and capitals are ignored. Number words and digits, British and American spelling,
"mm" and "millimetres" count as the same. For each sentence of the script it checks the
key terms (sides, numbers, units, negations, look-alike words, medical terms) and any side,
number, negation or opposite look-alike word that was added.
"""
import json, re, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from norm import norm

LEX = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../apps/rad_dictation/assets/lexicon')
MEDICAL = set()
for f in ('medical.txt', 'medical_extra.txt'):
    p = os.path.join(LEX, f)
    if os.path.exists(p): MEDICAL |= {l.strip().lower() for l in open(p) if l.strip()}
SIDES = {'left', 'right', 'bilateral'}
NEG = {'no', 'not', 'without', 'non'}
UNITS = {'mm', 'cm', 'cc', 'ml'}
LOOK = {'hyperechoic': 'hypoechoic', 'hypoechoic': 'hyperechoic', 'isoechoic': 'hypoechoic', 'anechoic': 'hypoechoic',
        'hyperintense': 'hypointense', 'hypointense': 'hyperintense', 'ileum': 'ilium', 'medial': 'lateral', 'lateral': 'medial',
        'anterior': 'posterior', 'posterior': 'anterior', 'proximal': 'distal', 'distal': 'proximal', 'upper': 'lower', 'lower': 'upper',
        'traversing': 'exiting', 'exiting': 'traversing', 'increased': 'decreased', 'decreased': 'increased'}
ORD = {'first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth', 'eleventh', 'twelfth'}
COMMON = {'normal', 'measures', 'measuring', 'there', 'level', 'changes', 'seen', 'with', 'level', 'signal', 'well', 'defined', 'multiple', 'largest', 'suggestive', 'likely', 'impression'}

def is_number(w): return bool(re.fullmatch(r'\d+(\.\d+)?|[cltsd]\d+', w)) or w in ORD

def keys_of(ref):
    toks = norm(ref).split(); out = []
    for w in toks:
        if w in SIDES: out.append((w, 'side'))
        elif w in NEG: out.append((w, 'negation'))
        elif w in UNITS: out.append((w, 'unit'))
        elif is_number(w): out.append((w, 'number'))
        elif w in LOOK: out.append((w, 'look-alike'))
        elif len(w) >= 6 and w in MEDICAL and w not in COMMON: out.append((w, 'medical'))
    return out

def align(ref, hyp):
    """Edit-distance alignment; returns for each hyp token the index of the ref token it belongs to."""
    n, m = len(ref), len(hyp)
    d = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1): d[i][0] = i
    for j in range(m + 1): d[0][j] = j
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            d[i][j] = min(d[i-1][j-1] + (ref[i-1] != hyp[j-1]), d[i-1][j] + 1, d[i][j-1] + 1)
    owner = [0] * m; i, j = n, m
    while i > 0 or j > 0:
        if i > 0 and j > 0 and d[i][j] == d[i-1][j-1] + (ref[i-1] != hyp[j-1]): owner[j-1] = i - 1; i -= 1; j -= 1
        elif i > 0 and d[i][j] == d[i-1][j] + 1: i -= 1
        else: owner[j-1] = max(i - 1, 0); j -= 1
    return owner, d[n][m]

def score(sentences, text):
    ref_toks, sent_of = [], []
    for k, s in enumerate(sentences):
        t = norm(s).split(); ref_toks += t; sent_of += [k] * len(t)
    hyp = norm(text).split()
    owner, dist = align(ref_toks, hyp)
    per = [[] for _ in sentences]
    for j, w in enumerate(hyp): per[sent_of[owner[j]] if ref_toks else 0].append(w)
    res = []
    for k, s in enumerate(sentences):
        h = f" {' '.join(per[k])} "; r = norm(s); rt = set(r.split()); errs = []
        for w, cat in keys_of(s):
            if f" {w} " not in h: errs.append((cat, f'missing "{w}"'))
        for w in set(per[k]):
            if w not in rt:
                if w in SIDES: errs.append(('side', f'added "{w}"'))
                elif w in NEG: errs.append(('negation', f'added "{w}"'))
                elif is_number(w): errs.append(('number', f'added "{w}"'))
                elif w in LOOK and LOOK[w] in rt: errs.append(('look-alike', f'added "{w}"'))
        res.append((s, ' '.join(per[k]), errs))
    return 100 * dist / max(len(ref_toks), 1), res

def main():
    script = json.load(open(sys.argv[1]))
    sentences = [s for r in script['reports'] for s in r['sentences']]
    systems = [(a.split('=', 1)[0], open(a.split('=', 1)[1], encoding='utf-8').read()) for a in sys.argv[2:]]
    cats = ['side', 'number', 'unit', 'negation', 'look-alike', 'medical']
    totals = {c: sum(1 for s in sentences for _, cc in keys_of(s) if cc == c) for c in cats}
    print(f"Script: {len(sentences)} sentences; key terms: " + ', '.join(f"{c} {totals[c]}" for c in cats) + "\n")
    print(f"| System | Word errors per 100 words | Sentences with a meaning error | " + ' | '.join(f"{c} errors" for c in cats) + " |")
    print("|---|---|---|" + "---|" * len(cats))
    detail = {}
    for name, text in systems:
        wer, res = score(sentences, text); detail[name] = res
        meaning = sum(1 for _, _, e in res if any(c != 'medical' for c, _ in e))
        by = {c: sum(1 for _, _, e in res for cc, _ in e if cc == c) for c in cats}
        print(f"| {name} | {wer:.1f} | {meaning} of {len(sentences)} | " + ' | '.join(str(by[c]) for c in cats) + " |")
    print("\nSentence by sentence (only sentences where any system made an error):")
    for k, s in enumerate(sentences):
        if not any(detail[n][k][2] for n, _ in systems): continue
        print(f"\n{k+1}. {s}")
        for n, _ in systems:
            _, heard, errs = detail[n][k]
            print(f"   {n}: {', '.join(e for _, e in errs) or 'right'}\n      heard: {heard}")

if __name__ == '__main__':
    main()
