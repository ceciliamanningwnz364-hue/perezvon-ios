"""One private JSON-lines channel with NEVA.exe. All model paths are local."""
import base64
import json
import os
from pathlib import Path
import sys
import traceback
# Embeddable Python on Windows excludes the script directory from sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))

channel = os.fdopen(os.dup(1), "wb")
os.dup2(2, 1)
import numpy as np
from tone import profile,convert,embedding,spectrum
from answers import match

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
    name = {"denis": "denis", "natasha": "natasha", "vera":"natasha"}.get(voice, "dmitri")
    if speaker != name:
        v = sh.OfflineTtsVitsModelConfig(model=f"{name}/model.onnx",
             tokens=f"{name}/tokens.txt", data_dir="espeak-ng-data", noise_scale=.55, noise_scale_w=.40)
        cfg = sh.OfflineTtsConfig(model=sh.OfflineTtsModelConfig(vits=v, num_threads=3))
        if not cfg.validate():
            raise ValueError("Piper")
        tts = sh.OfflineTts(cfg)
        speaker = name
    wave = tts.generate(text, sid=0, speed=1.0)
    return base64.b64encode(encode(profile(np.asarray(wave.samples),voice))).decode()


def topic(q):
    load()
    labels = ["slow","false_alarm","cost","devices","rent","dispatch","liability","obstacle","fire_service","compare","unknown"]
    choices = "1 задержка группы; 2 ложные тревоги; 3 дорого; 4 старые датчики; 5 аренда; 6 время приезда; 7 возмещение ущерба; 8 сомнения; 9 пожарная безопасность; 10 сравнение с подрядчиком; 11 другое или неясно"
    messages = [
        {"role":"system","content":"Определи тему ответа клиента. Верни только номер категории. " + choices},
        {"role":"user","content":f"Охрана: {q['provider']}. Услуга: {q['service']}. Менеджер: {q['previous']} Клиент: {q['text']}"}]
    out = llm.create_chat_completion(messages=messages, temperature=0, max_tokens=4)
    code=out["choices"][0]["message"]["content"].strip().rstrip(".")
    return labels[int(code)-1] if code in {str(n) for n in range(1,12)} else "unknown"


def answer(q):
    load()
    messages = [
        {"role":"system","content":"Ты голосовой помощник охранной компании Нева. Отвечай по-русски кратко и вежливо, до двух предложений. Помоги уточнить задачу охраны. Если есть сомнение, признай его и задай один открытый вопрос. Не спорь и не дави. Не обещай скидок. Не придумывай цены, сроки, гарантии или факты. При нехватке данных предложи уточнить у специалиста."},
        {"role":"user","content":"Объект: "+q.get("object","")+". Вопрос: "+q["text"]}]
    out = llm.create_chat_completion(messages=messages, temperature=0.25, max_tokens=75)
    return out["choices"][0]["message"]["content"].strip()[:250]


def clone(directory):
    def audio(path):
        return np.fromfile(path,dtype="<i2").astype("f")/32768
    target=embedding(spectrum(audio(directory/"ref.raw")))
    for p in directory.glob("*.src"):
        x=audio(p)
        samples=np.interp(np.arange(0,len(x),8000/22050),np.arange(len(x)),x)
        p.with_suffix(".out").write_bytes(encode(convert(samples,target)))


def handle(q):
    op = q["op"]
    if op == "topic":
        return {"Text":topic(q)}
    if op == "match":
        return {"Index":match(q["text"],q["questions"])}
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
