import sys, time, glob, re, json
import soundfile as sf, sherpa_onnx
M, D = sys.argv[1], sys.argv[2]
p = f"{M}/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8"; q = f"{M}/sherpa-onnx-medasr-ctc-en-int8-2025-12-25"
eng = {"medasr": sherpa_onnx.OfflineRecognizer.from_medasr_ctc(model=f"{q}/model.int8.onnx", tokens=f"{q}/tokens.txt", num_threads=4),
       "parakeet": sherpa_onnx.OfflineRecognizer.from_transducer(encoder=f"{p}/encoder.int8.onnx", decoder=f"{p}/decoder.int8.onnx", joiner=f"{p}/joiner.int8.onnx", tokens=f"{p}/tokens.txt", model_type="nemo_transducer", num_threads=4)}
files = sorted(glob.glob(f"{D}/wav/*.wav"))
for name, r in eng.items():
    audio = spent = 0
    with open(f"{D}/{name}.tsv", "w") as out:
        for f in files:
            a, sr = sf.read(f, dtype="float32"); t = time.time()
            s = r.create_stream(); s.accept_waveform(sr, a); r.decode_stream(s); spent += time.time() - t; audio += len(a)/sr
            out.write(f"{f.split('/')[-1][:4]}\t{' '.join(re.sub(r'\[[^\]]*\]', ' ', s.result.text).split())}\n")
    print(f"{name}: {audio:.0f} s audio in {spent:.0f} s", flush=True)
