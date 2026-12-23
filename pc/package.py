from pathlib import Path
import sys, subprocess, shutil, tarfile, zipfile, hashlib, concurrent.futures

dist=Path("build/NEVA")
cache=Path("build/cache")
cache.mkdir(exist_ok=True,parents=True)
assets={
"python.zip":"https://www.python.org/ftp/python/3.11.9/python-3.11.9-embed-amd64.zip",
"gigaam.tar.bz2":"https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-ctc-punct-giga-am-v3-russian-2025-12-16.tar.bz2",
"sales.gguf":"https://huggingface.co/Vikhrmodels/Vikhr-Qwen-2.5-0.5B-instruct-GGUF/resolve/main/Vikhr-Qwen-2.5-0.5B-instruct-Q4_K_M.gguf",
}
for name in ["dmitri","denis","irina"]:
    assets[name+".tar.bz2"]=f"https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-ru_RU-{name}-medium-int8.tar.bz2"
for name in ["converter","ref_encoder"]:
    assets[name+".onnx"]=f"https://huggingface.co/moonbox-dev/OpenVoiceV2-ONNX/resolve/main/int8/{name}.onnx"

def fetch(name):
    target=cache/name
    if not target.exists():
        tmp=cache/(name+".tmp")
        subprocess.run(["curl.exe","-fsSL","--retry","4","--retry-all-errors",assets[name],"-o",tmp],check=True)
        tmp.replace(target)
    print(name,target.stat().st_size,hashlib.sha256(target.read_bytes()).hexdigest(),flush=True)
with concurrent.futures.ThreadPoolExecutor(4) as pool:
    list(pool.map(fetch,assets))

rt=dist/"runtime"
with zipfile.ZipFile(cache/"python.zip") as z:
    z.extractall(rt)
(rt/"python311._pth").write_text("python311.zip\n.\nLib/site-packages\nimport site\n")
subprocess.run([sys.executable,"-m","pip","install","--disable-pip-version-check","--only-binary=:all:","--target",rt/"Lib/site-packages","numpy==1.26.4","onnxruntime==1.20.1","sherpa-onnx==1.12.40","https://github.com/abetlen/llama-cpp-python/releases/download/v0.3.19/llama_cpp_python-0.3.19-cp311-cp311-win_amd64.whl"],check=True)
for name in ["gigaam","dmitri","denis","irina"]:
    temp=cache/name
    with tarfile.open(cache/(name+".tar.bz2")) as arc:
        arc.extractall(temp,filter="data")
    dest=dist/name
    dest.mkdir(exist_ok=True)
    model="model.int8.onnx" if name=="gigaam" else "*.onnx"
    shutil.copy(next(temp.rglob(model)),dest/model.replace("*","model"))
    shutil.copy(next(temp.rglob("tokens.txt")),dest)
    if name=="dmitri":
        shutil.copytree(next(temp.rglob("espeak-ng-data")),dist/"espeak-ng-data",dirs_exist_ok=True)
for name in ["sales.gguf","converter.onnx","ref_encoder.onnx"]:
    shutil.copy(cache/name,dist)
shutil.copytree("Notices",dist/"Notices",dirs_exist_ok=True)
shutil.copy("pc/engine.py",dist)
shutil.copy("pc/README.txt",dist)
