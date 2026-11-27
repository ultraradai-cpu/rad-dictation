"""Development-only speech engine server. Not part of the product.

Loads one model, then answers one JSON request per line on stdin:
  {"id": 1, "path": "/tmp/x.wav", "prompt": "optional vocabulary hint"}
with one JSON line on stdout:
  {"id": 1, "text": "...", "seconds": 0.42}

Usage: engine_server.py parakeet <model_dir>
       engine_server.py whisper <model_name e.g. large-v3-turbo or small.en>
       engine_server.py medasr <model_dir>   (Google MedASR, sherpa-onnx export; see docs/medasr-licence-notes.md)
Needs: pip install sherpa-onnx faster-whisper soundfile numpy
"""
import json, re, sys, time
import soundfile as sf

kind, model = sys.argv[1], sys.argv[2]
if kind == "parakeet":
    import sherpa_onnx
    rec = sherpa_onnx.OfflineRecognizer.from_transducer(
        encoder=f"{model}/encoder.int8.onnx", decoder=f"{model}/decoder.int8.onnx", joiner=f"{model}/joiner.int8.onnx",
        tokens=f"{model}/tokens.txt", num_threads=4, model_type="nemo_transducer")
    def run(a, prompt):
        st = rec.create_stream(); st.accept_waveform(16000, a); rec.decode_stream(st)
        return st.result.text.strip()
elif kind == "whisper":
    from faster_whisper import WhisperModel
    m = WhisperModel(model, device="cpu", compute_type="int8", cpu_threads=4)
    def run(a, prompt):
        segs, _ = m.transcribe(a, language="en", beam_size=1, initial_prompt=prompt or None, condition_on_previous_text=False)
        return " ".join(s.text.strip() for s in segs)
elif kind == "medasr":
    import sherpa_onnx
    rec = sherpa_onnx.OfflineRecognizer.from_medasr_ctc(model=f"{model}/model.int8.onnx", tokens=f"{model}/tokens.txt", num_threads=4)
    def run(a, prompt):
        parts = []
        for i in range(0, len(a), 25 * 16000):      # the model is fed at most 25 s at a time
            st = rec.create_stream(); st.accept_waveform(16000, a[i:i + 25 * 16000]); rec.decode_stream(st)
            parts.append(st.result.text)
        text = " ".join(parts)
        # MedASR writes tags such as [FINDINGS] and [unintelligible]. They are dropped here; a later version
        # could use the section tags.
        text = re.sub(r"\[[^\]\s]*(?:\s[^\]\s]*){0,2}\]", " ", text)
        text = re.sub(r"\[\w*", " ", text)
        return re.sub(r"\s+", " ", text).strip()
else:
    sys.exit(f"unknown engine kind: {kind}")

print(json.dumps({"ready": True}), flush=True)
for line in sys.stdin:
    if not line.strip():
        continue
    req = json.loads(line)
    try:
        a, sr = sf.read(req["path"], dtype="float32")
        t = time.time(); text = run(a, req.get("prompt"))
        print(json.dumps({"id": req["id"], "text": text, "seconds": round(time.time() - t, 3)}), flush=True)
    except Exception as e:
        print(json.dumps({"id": req["id"], "error": repr(e)}), flush=True)
