"""Normalises text so that only differences in meaning count: number words become digits,
units and spellings are unified, spinal levels are joined ("C 4" -> "c4")."""
import re
UNITS = {'millimetre':'mm','millimetres':'mm','millimeter':'mm','millimeters':'mm','mms':'mm','centimetre':'cm','centimetres':'cm','centimeter':'cm','centimeters':'cm','cms':'cm'}
SPELL = {'oedema':'edema','haemorrhagic':'hemorrhagic','caecum':'cecum','visualised':'visualized','gall':'gall','haemangioma':'hemangioma','ti':'ti','tyrads':'tirads','tirad':'tirads'}
ONES = {'zero':0,'oh':0,'one':1,'two':2,'three':3,'four':4,'five':5,'six':6,'seven':7,'eight':8,'nine':9,'ten':10,'eleven':11,'twelve':12,'thirteen':13,'fourteen':14,'fifteen':15,'sixteen':16,'seventeen':17,'eighteen':18,'nineteen':19}
TENS = {'twenty':20,'thirty':30,'forty':40,'fifty':50,'sixty':60,'seventy':70,'eighty':80,'ninety':90}
ORD = {'3rd':'third','4th':'fourth','5th':'fifth','6th':'sixth','7th':'seventh','8th':'eighth','9th':'ninth','10th':'tenth'}
ROMAN = {'i':'1','ii':'2','iii':'3','iv':'4','v':'5','vi':'6','vii':'7','viii':'8'}
def words_to_numbers(toks):
    out = []; i = 0
    def number_at(i):
        # returns (value_string, next_index) or None
        j = i; total = None; cur = 0; used = False
        while j < len(toks):
            t = toks[j]
            if t in ONES: cur += ONES[t]; used = True; j += 1
            elif t in TENS: cur += TENS[t]; used = True; j += 1
            elif t == 'hundred' and used: cur *= 100; j += 1
            elif t == 'and' and used and j + 1 < len(toks) and (toks[j+1] in ONES or toks[j+1] in TENS) and cur >= 100: j += 1
            elif re.fullmatch(r'\d+', t) and not used: cur = int(t); used = True; j += 1; break
            else: break
        if not used: return None
        s = str(cur)
        if j + 1 < len(toks) and toks[j] == 'point':
            dec = ''; k = j + 1
            while k < len(toks) and (toks[k] in ONES and ONES[toks[k]] < 10 or re.fullmatch(r'\d', toks[k])):
                dec += str(ONES.get(toks[k], toks[k])); k += 1
            if dec: s += '.' + dec; j = k
        return s, j
    while i < len(toks):
        r = number_at(i)
        if r: out.append(r[0]); i = r[1]
        else: out.append(toks[i]); i += 1
    return out
def norm(t):
    t = t.lower()
    t = re.sub(r'(\d)\.(\d)', r'\1qdotq\2', t)
    t = re.sub(r"[^a-z0-9 ]", ' ', t.replace('-', ' '))
    t = t.replace('qdotq', '.')
    t = re.sub(r'(\d)\s*x\s*(\d)', r'\1 x \2', t)
    t = re.sub(r'(\d)(mm|cm|cc)\b', r'\1 \2', t)
    t = re.sub(r'\b([a-z]\d+)([a-z]\d)', r'\1 \2', t)
    # letters spelled out one by one ("t i r a d s") are one word
    t = re.sub(r'\b(?:[a-z] ){2,}[a-z]\b', lambda m: m[0].replace(' ', ''), t)
    toks = []
    for w in t.split():
        w = UNITS.get(w, w); w = SPELL.get(w, w); w = ORD.get(w, w); toks.append(w)
    toks = words_to_numbers(toks)
    out = []
    for k, w in enumerate(toks):
        if out and out[-1] in ('segment', 'tirads', 'grade') and w in ROMAN: w = ROMAN[w]
        if out and out[-1] in ('c', 'l', 't', 's') and re.fullmatch(r'\d+', w) and (len(out) < 2 or out[-2] not in ('a',)):
            out[-1] = out[-1] + w; continue
        out.append(w)
    s = ' '.join(out)
    s = re.sub(r'(\d) by (\d)', r'\1 x \2', s)
    s = re.sub(r'\bnon (?=[a-z]{4})', 'non', s)  # "non obstructing" and "nonobstructing" are the same
    s = s.replace('t i r a d s', 'tirads').replace('ti rads', 'tirads').replace('gall bladder', 'gallbladder').replace('cubic centimetres', 'cc')
    s = s.replace('morrison', 'morison')
    s = s.replace('end plate', 'endplate').replace('well defined', 'well defined')
    return f" {s} "
if __name__ == '__main__':
    for x in ['Eleven point six millimetres', '193 cm per second', 'C four C five', 'C4-C5', 'segment VI', 'TIRADS three', 'ti-rads 3', '0.55', 'zero point five five', 'one hundred and ninety three', '7th rib', '18x14mm', 'L4 L5', 'a 4 mm']:
        print(x, '->', norm(x))
