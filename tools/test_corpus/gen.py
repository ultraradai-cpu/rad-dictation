"""Generates fresh radiology sentences with a spoken form (for speech synthesis), a canonical
reference, and the key terms that matter. None of the 20 tuning sentences are used."""
import json, random, itertools
R = random.Random(2026)
W = {0:'zero',1:'one',2:'two',3:'three',4:'four',5:'five',6:'six',7:'seven',8:'eight',9:'nine',10:'ten',11:'eleven',12:'twelve',13:'thirteen',14:'fourteen',15:'fifteen',16:'sixteen',17:'seventeen',18:'eighteen',19:'nineteen',20:'twenty',30:'thirty',40:'forty',50:'fifty',60:'sixty',70:'seventy',80:'eighty',90:'ninety'}
def say_int(n):
    if n >= 100:
        h, r = divmod(n, 100)
        return W[h] + ' hundred' + ('' if r == 0 else ' and ' + say_int(r))
    if n in W: return W[n]
    return W[n//10*10]+' '+W[n%10]
def num(lo, hi, dec=False):
    if dec and R.random() < 0.5:
        v = round(R.uniform(lo, hi), 1)
        if v == int(v): v += 0.1
        a, b = str(v).split('.')
        return str(v), f"{say_int(int(a))} point {say_int(int(b))}"
    v = R.randint(lo, hi); return str(v), say_int(v)
SIDES = ['left', 'right']
def side(): return R.choice(SIDES)
def opt_neg():  # (spoken/ref word, key) present or absent
    return R.choice([('with', None), ('without', 'without')])
T = []
def t(f): T.append(f); return f

@t
def kidney():
    s = side(); a, sa = num(8, 12, True); b, sb = num(4, 6, True); w, k = opt_neg()
    return (f"The {s} kidney measures {sa} by {sb} centimetres {w} hydronephrosis.",
            f"The {s} kidney measures {a} x {b} cm {w} hydronephrosis.",
            [(s,'side'),(a,'number'),(b,'number'),('cm','unit'),('hydronephrosis','medical')] + ([(k,'negation')] if k else []))
@t
def liver_lesion():
    echo = R.choice(['hyperechoic','hypoechoic','isoechoic','anechoic']); a, sa = num(5, 40); b, sb = num(5, 40); seg = R.randint(2, 8)
    return (f"A {echo} lesion measuring {sa} by {sb} millimetres is seen in segment {say_int(seg)} of the liver.",
            f"A {echo} lesion measuring {a} x {b} mm is seen in segment {seg} of the liver.",
            [(echo,'lookalike'),(a,'number'),(b,'number'),('mm','unit'),(str(seg),'number'),('liver','medical')])
@t
def free_fluid():
    neg = R.random() < 0.7; sp = R.choice(['pelvis','Morison pouch','right paracolic gutter','left paracolic gutter','abdomen'])
    keys = [('fluid','medical')] + ([('no','negation')] if neg else []) + ([(w,'side') for w in sp.split() if w in SIDES])
    if neg: return (f"No free fluid is seen in the {sp}.", f"No free fluid is seen in the {sp}.", keys)
    q = R.choice(['minimal','mild','moderate'])
    return (f"There is {q} free fluid in the {sp}.", f"There is {q} free fluid in the {sp}.", keys + [(q,'medical')])
@t
def cbd():
    a, sa = num(3, 12, True); dil = 'dilated' if float(a) > 7 else 'not dilated'
    keys = [('common bile duct','medical'),(a,'number'),('mm','unit')] + ([('not','negation')] if dil.startswith('not') else [])
    return (f"The common bile duct measures {sa} millimetres and is {dil}.", f"The common bile duct measures {a} mm and is {dil}.", keys)
@t
def ureteric_calculus():
    s = side(); part = R.choice(['proximal','mid','distal']); a, sa = num(3, 15); w, k = opt_neg()
    return (f"There is a {sa} millimetre calculus in the {s} {part} ureter {w} proximal hydroureteronephrosis.",
            f"There is a {a} mm calculus in the {s} {part} ureter {w} proximal hydroureteronephrosis.",
            [(a,'number'),('mm','unit'),(s,'side'),(part,'lookalike'),('ureter','medical'),('hydroureteronephrosis','medical')] + ([(k,'negation')] if k else []))
@t
def thyroid():
    s = side(); echo = R.choice(['hypoechoic','hyperechoic','isoechoic']); a, sa = num(4, 30); tr = R.randint(1, 5)
    return (f"A {echo} nodule measuring {sa} millimetres is seen in the {s} lobe of the thyroid, TIRADS {say_int(tr)}.",
            f"A {echo} nodule measuring {a} mm is seen in the {s} lobe of the thyroid, TIRADS {tr}.",
            [(echo,'lookalike'),(a,'number'),('mm','unit'),(s,'side'),('thyroid','medical'),('tirads','medical'),(str(tr),'number')])
@t
def ovary():
    s = side(); a, sa = num(2, 9, True); b, sb = num(2, 9, True); kind = R.choice(['simple cyst','haemorrhagic cyst','dermoid cyst','endometrioma'])
    return (f"The {s} ovary shows a {kind} measuring {sa} by {sb} centimetres.", f"The {s} ovary shows a {kind} measuring {a} x {b} cm.",
            [(s,'side'),('ovary','medical'),(a,'number'),(b,'number'),('cm','unit')] + [(w,'medical') for w in kind.split() if w not in ('simple',)])
@t
def endometrium():
    a, sa = num(3, 18); return (f"The endometrial thickness is {sa} millimetres.", f"The endometrial thickness is {a} mm.", [('endometrial','medical'),(a,'number'),('mm','unit')])
@t
def spleen():
    a, sa = num(8, 18, True); state = 'splenomegaly' if float(a) > 13 else 'normal size'
    return (f"The spleen measures {sa} centimetres, suggestive of {state}.", f"The spleen measures {a} cm, suggestive of {state}.", [('spleen','medical'),(a,'number'),('cm','unit')])
@t
def prostate():
    a, sa = num(15, 90); return (f"The prostate is enlarged with a volume of {sa} cc.", f"The prostate is enlarged with a volume of {a} cc.", [('prostate','medical'),(a,'number'),('cc','unit')])
@t
def lung_nodule():
    s = side(); lobe = R.choice(['upper','middle','lower']) if s == 'right' else R.choice(['upper','lower'])
    dens = R.choice(['solid','ground glass','part solid','calcified']); a, sa = num(3, 25)
    return (f"There is a {sa} millimetre {dens} nodule in the {s} {lobe} lobe.", f"There is a {a} mm {dens} nodule in the {s} {lobe} lobe.",
            [(a,'number'),('mm','unit'),(s,'side'),(lobe,'medical'),('nodule','medical')])
@t
def pe():
    neg = R.random() < 0.6
    if neg: return ("There is no evidence of pulmonary embolism.", "There is no evidence of pulmonary embolism.", [('no','negation'),('pulmonary embolism','medical')])
    s = R.choice(SIDES + ['bilateral']); where = R.choice(['segmental','subsegmental','lobar'])
    return (f"Filling defects are seen in the {s} {where} pulmonary arteries, consistent with pulmonary embolism.",
            f"Filling defects are seen in the {s} {where} pulmonary arteries, consistent with pulmonary embolism.",
            [(s,'side'),(where,'medical'),('pulmonary','medical'),('embolism','medical')])
ORD = ['third','fourth','fifth','sixth','seventh','eighth','ninth','tenth']
@t
def rib():
    s = side(); o = R.choice(ORD); kind = R.choice(['undisplaced','displaced'])
    return (f"There is an {kind} fracture of the {s} {o} rib." if kind[0] in 'u' else f"There is a {kind} fracture of the {s} {o} rib.",
            f"There is an {kind} fracture of the {s} {o} rib." if kind[0] in 'u' else f"There is a {kind} fracture of the {s} {o} rib.",
            [(s,'side'),(o,'number'),(kind,'medical'),('fracture','medical')])
LEVELS = [('C',3,7),('L',1,5)]
@t
def disc():
    L, lo, hi = R.choice(LEVELS); n = R.randint(lo, hi - 1) if L == 'C' else R.randint(lo, hi - 1)
    nxt = f"{L}{n+1}"; sev = R.choice(['mild','moderate','severe']); s = R.choice(SIDES + ['bilateral'])
    return (f"Disc bulge at {L} {say_int(n)} {L} {say_int(n+1)} causing {sev} {s} neural foraminal narrowing.",
            f"Disc bulge at {L}{n}-{nxt} causing {sev} {s} neural foraminal narrowing.",
            [(f"{L.lower()}{n}",'number'),(nxt.lower(),'number'),(sev,'medical'),(s,'side'),('foraminal','medical')])
@t
def brain():
    s = side(); lobe = R.choice(['frontal','parietal','temporal','occipital']); sig = R.choice(['hyperintense','hypointense']); seq = R.choice(['T2','FLAIR','T1'])
    a, sa = num(4, 35)
    spoken_seq = {'T2':'T two','T1':'T one','FLAIR':'FLAIR'}[seq]
    return (f"A {sa} millimetre lesion in the {s} {lobe} lobe is {sig} on {spoken_seq} images.",
            f"A {a} mm lesion in the {s} {lobe} lobe is {sig} on {seq} images.",
            [(a,'number'),('mm','unit'),(s,'side'),(lobe,'medical'),(sig,'lookalike')])
@t
def knee():
    s = side(); horn = R.choice(['anterior','posterior']); m = R.choice(['medial','lateral'])
    return (f"There is a tear of the {horn} horn of the {s} {m} meniscus.", f"There is a tear of the {horn} horn of the {s} {m} meniscus.",
            [(horn,'lookalike'),(s,'side'),(m,'lookalike'),('meniscus','medical')])
@t
def marrow():
    neg = R.random() < 0.6; b = R.choice(['medial femoral condyle','lateral tibial plateau','talar dome','lunate'])
    if neg: return (f"There is no marrow oedema in the {b}.", f"There is no marrow oedema in the {b}.", [('no','negation'),('marrow','medical'),('oedema','medical')] + [(w,'lookalike') for w in b.split() if w in ('medial','lateral')])
    return (f"Marrow oedema is seen in the {b}.", f"Marrow oedema is seen in the {b}.", [('marrow','medical'),('oedema','medical')] + [(w,'lookalike') for w in b.split() if w in ('medial','lateral')])
@t
def cxr():
    s = side(); z = R.choice(['upper','mid','lower']); w, k = opt_neg()
    return (f"There is a {s} {z} zone opacity {w} blunting of the costophrenic angle.", f"There is a {s} {z} zone opacity {w} blunting of the costophrenic angle.",
            [(s,'side'),(z,'medical'),('opacity','medical'),('costophrenic','medical')] + ([(k,'negation')] if k else []))
@t
def ctr():
    a = R.choice(['0.45','0.48','0.52','0.55','0.58','0.62']); x, y = a.split('.')
    return (f"The cardiothoracic ratio is zero point {' '.join(say_int(int(c)) for c in y)}.", f"The cardiothoracic ratio is {a}.", [('cardiothoracic','medical'),(a,'number')])
@t
def bowel():
    seg = R.choice(['terminal ileum','caecum','ascending colon','sigmoid colon','jejunum']); a, sa = num(4, 15); w, k = opt_neg()
    return (f"There is mural thickening of the {seg} measuring {sa} millimetres {w} surrounding fat stranding.",
            f"There is mural thickening of the {seg} measuring {a} mm {w} surrounding fat stranding.",
            [(a,'number'),('mm','unit'),('mural','medical')] + [(x,'lookalike' if x=='ileum' else 'medical') for x in seg.split() if x not in ('terminal','ascending')] + ([(k,'negation')] if k else []))
@t
def doppler():
    s = side(); v = R.choice(['internal carotid','common carotid','vertebral']); p, sp = num(40, 250)
    return (f"Peak systolic velocity in the {s} {v} artery is {sp} centimetres per second.", f"Peak systolic velocity in the {s} {v} artery is {p} cm per second.",
            [(s,'side'),(p,'number'),('systolic','medical'),('carotid' if 'carotid' in v else 'vertebral','medical')])
@t
def hernia():
    s = side(); kind = R.choice(['direct','indirect']); cont = R.choice(['omentum','bowel loops','fat'])
    return (f"A {s} {kind} inguinal hernia is seen containing {cont}.", f"A {s} {kind} inguinal hernia is seen containing {cont}.", [(s,'side'),(kind,'lookalike'),('inguinal','medical'),('hernia','medical')])
@t
def appendix():
    neg = R.random() < 0.5; a, sa = num(5, 12)
    if neg: return ("The appendix is not visualised and there is no periappendiceal collection.", "The appendix is not visualised and there is no periappendiceal collection.", [('appendix','medical'),('not','negation'),('no','negation'),('periappendiceal','medical')])
    return (f"The appendix is dilated to {sa} millimetres with periappendiceal fat stranding.", f"The appendix is dilated to {a} mm with periappendiceal fat stranding.", [('appendix','medical'),(a,'number'),('mm','unit'),('periappendiceal','medical')])
@t
def gallbladder():
    st = R.choice([('is well distended with no calculi', [('no','negation'),('calculi','medical')]),
                   ('contains multiple calculi with wall thickening', [('calculi','medical'),('thickening','medical')]),
                   ('shows a polyp measuring {}', None)])
    if st[1] is None:
        a, sa = num(3, 12); return (f"The gallbladder shows a polyp measuring {sa} millimetres.", f"The gallbladder shows a polyp measuring {a} mm.", [('gallbladder','medical'),('polyp','medical'),(a,'number'),('mm','unit')])
    return (f"The gallbladder {st[0]}.", f"The gallbladder {st[0]}.", [('gallbladder','medical')] + st[1])
@t
def portal():
    a, sa = num(8, 16, True); dirn = R.choice(['hepatopetal','hepatofugal'])
    return (f"The portal vein measures {sa} millimetres with {dirn} flow.", f"The portal vein measures {a} mm with {dirn} flow.", [('portal','medical'),(a,'number'),('mm','unit'),(dirn,'lookalike')])
@t
def pleural():
    s = R.choice(SIDES + ['bilateral']); q = R.choice(['small','moderate','large'])
    return (f"There is a {q} {s} pleural effusion." if s != 'bilateral' else f"There are {q} bilateral pleural effusions.",
            f"There is a {q} {s} pleural effusion." if s != 'bilateral' else f"There are {q} bilateral pleural effusions.",
            [(s,'side'),('pleural','medical'),('effusion','medical')])

seen = set(); out = []
tries = 0
while len(out) < 1200 and tries < 100000:
    tries += 1
    f = R.choice(T); spoken, ref, keys = f()
    if ref in seen: continue
    seen.add(ref)
    out.append({'id': len(out), 'kind': f.__name__, 'spoken': spoken, 'ref': ref, 'keys': [{'k': k.lower(), 'cat': c} for k, c in keys]})
json.dump(out, open('/tmp/claude-0/s/232121978780/scratchpad/big/sentences.json', 'w'), indent=0)
from collections import Counter
print(len(out), 'sentences;', len(T), 'templates'); print(Counter(o['kind'] for o in out).most_common())
print(Counter(k['cat'] for o in out for k in o['keys']))
for o in out[:4]: print(o['spoken'], '|', o['ref'])
