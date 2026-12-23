"""One private JSON-lines channel with NEVA.exe. All model paths are local."""
import base64
import json
import os
from pathlib import Path
import sys
import traceback

channel = os.fdopen(os.dup(1), "wb")
os.dup2(2, 1)
import numpy as np

asr = llm = tts = speaker = None


def load():
    global asr, llm
    import sherpa_onnx
    if asr is None:
        asr = sherpa_onnx.OfflineRecognizer.from_nemo_ctc(
            model="gigaam/model.int8.onnx", tokens="gigaam/tokens.txt",
            sample_rate=16000, feature_dim=64, num_threads=3)
    if llm is None:
        from llama_cpp import Llama
        llm = Llama(model_path="sales.gguf", n_ctx=1536, n_batch=128,
                    n_threads=4, n_gpu_layers=0, verbose=False, chat_format="chatml")


def encode(samples):
    if not np.isfinite(samples).all():
        raise ValueError("Invalid signal")
    return (np.clip(samples, -1, 1) * 30000).astype("<i2").tobytes()


def speak(text, voice):
    global tts, speaker
    import sherpa_onnx as sh
    name = {"denis": "denis", "natasha": "irina"}.get(voice, "dmitri")
    if speaker != name:
        v = sh.OfflineTtsVitsModelConfig(model=f"{name}/model.onnx",
             tokens=f"{name}/tokens.txt", data_dir="espeak-ng-data")
        cfg = sh.OfflineTtsConfig(model=sh.OfflineTtsModelConfig(vits=v, num_threads=3))
        if not cfg.validate():
            raise ValueError("Piper")
        tts = sh.OfflineTts(cfg)
        speaker = name
    wave = tts.generate(text, sid=0, speed=1.0)
    return base64.b64encode(encode(np.asarray(wave.samples))).decode()


def answer(q):
    load()
    messages = [
        {"role":"system","content":"Ты голосовой помощник охранной компании Нева. Отвечай по-русски кратко и вежливо, до двух предложений. Помоги уточнить задачу охраны. Не придумывай цены, сроки, гарантии или факты. При нехватке данных предложи уточнить у специалиста."},
        {"role":"user","content":"Объект: "+q.get("object","")+". Вопрос: "+q["text"]}]
    out = llm.create_chat_completion(messages=messages, temperature=0.25, max_tokens=75)
    return out["choices"][0]["message"]["content"].strip()[:250]


def clone(directory):
    import onnxruntime as rt
    options = rt.SessionOptions()
    options.intra_op_num_threads = 3
    enc, conv = [rt.InferenceSession(name+".onnx", options, providers=["CPUExecutionProvider"])
                 for name in ("ref_encoder", "converter")]
    def spectrum(p, rate):
        x = np.fromfile(p, dtype="<i2").astype(np.float32)/32768
        if rate != 22050:
            x = np.interp(np.arange(0,len(x),rate/22050), np.arange(len(x)), x)
        frames = np.lib.stride_tricks.sliding_window_view(np.pad(x,384,mode="reflect"),1024)[::256]
        return np.sqrt(abs(np.fft.rfft(frames*np.hanning(1025)[:-1]))**2+1e-6).astype("f")[None]
    def emb(x):
        return enc.run(None, {"spec":x})[0].reshape(1,256,1)
    target = emb(spectrum(directory/"ref.raw",22050))
    rng = np.random.default_rng(42)
    for p in directory.glob("*.src"):
        x = spectrum(p,8000)
        data = {"spec":x.transpose(0,2,1),"src_se":emb(x),"tgt_se":target,
                "noise":rng.normal(0,.25,(1,192,x.shape[1])).astype("f")}
        y = conv.run(None,data)[0].ravel()
        p.with_suffix(".out").write_bytes(encode(y/max(.003,abs(y).max())))


def handle(q):
    op = q["op"]
    if op == "load":
        load()
    elif op == "listen":
        load()
        x = np.frombuffer(base64.b64decode(q["audio"]),dtype="<i2").astype("f")/32768
        stream = asr.create_stream()
        stream.accept_waveform(8000, x)
        asr.decode_stream(stream)
        return {"Text": stream.result.text.strip()}
    elif op in ("reply", "say"):
        text = answer(q) if op=="reply" else q["text"]
        return {"Text":text, "Audio":speak(text,q["voice"])}
    elif op == "clone":
        clone(Path(q["dir"]))
    else:
        raise ValueError(op)
    return {}


for line in sys.stdin.buffer:
    try:
        response = handle(json.loads(line))
    except Exception as e:
        traceback.print_exc()
        response = {"Error":"Ошибка локального ИИ: "+str(e)[:280]}
    channel.write(json.dumps(response).encode()+b"\n")
    channel.flush()
