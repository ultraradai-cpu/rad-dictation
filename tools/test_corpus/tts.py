"""Speech for each sentence: accent rotates (Indian 40%, US, UK, Australian 20% each);
a third get room noise, a third are sped up 20%."""
import json, os, subprocess, time, numpy as np, soundfile as sf
from concurrent.futures import ThreadPoolExecutor
from gtts import gTTS
D = "/tmp/claude-0/s/232121978780/scratchpad/big"
S = json.load(open(f"{D}/sentences.json")); os.makedirs(f"{D}/wav", exist_ok=True); os.makedirs(f"{D}/mp3", exist_ok=True)
ACC = ['co.in', 'co.in', 'com', 'co.uk', 'com.au']
def one(o):
    i = o['id']; wav = f"{D}/wav/{i:04d}.wav"
    if os.path.exists(wav): return
    acc = ACC[i % 5]; cond = ['clean', 'noise', 'fast'][(i // 5) % 3]
    mp3 = f"{D}/mp3/{i:04d}.mp3"
    for attempt in range(6):
        try: gTTS(o['spoken'], lang='en', tld=acc).save(mp3); break
        except Exception as e: time.sleep(5 * (attempt + 1))
    else: raise RuntimeError(f"tts failed {i}")
    flt = ["-filter:a", "atempo=1.2"] if cond == 'fast' else []
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", mp3, *flt, "-ar", "16000", "-ac", "1", wav], check=True)
    if cond == 'noise':
        a, sr = sf.read(wav, dtype='float32'); rng = np.random.default_rng(i)
        n = np.cumsum(rng.standard_normal(len(a))).astype(np.float32); n -= np.convolve(n, np.ones(400)/400, 'same'); n /= np.abs(n).max() + 1e-9
        n += 0.3*np.sin(2*np.pi*50*np.arange(len(a))/sr); n *= np.sqrt(np.mean(a**2)/(np.mean(n**2)*10**(12/10)))
        sf.write(wav, np.clip(a+n, -1, 1), sr, subtype='PCM_16')
    o['accent'] = acc; o['cond'] = cond
with ThreadPoolExecutor(6) as ex: list(ex.map(one, S))
for o in S: o['accent'] = ACC[o['id'] % 5]; o['cond'] = ['clean','noise','fast'][(o['id']//5) % 3]
json.dump(S, open(f"{D}/sentences.json", "w"), indent=0)
print(len(os.listdir(f"{D}/wav")), "wav files")
