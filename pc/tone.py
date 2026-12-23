"""OpenVoice V2 conversion for local recordings and blended CC0 timbres."""
from pathlib import Path
import numpy as np
from functools import lru_cache

@lru_cache(maxsize=3)
def model(name):
    import onnxruntime as rt
    options = rt.SessionOptions()
    options.intra_op_num_threads = 2
    return rt.InferenceSession(name+".onnx", options, providers=["CPUExecutionProvider"])

def spectrum(x):
    frames = np.lib.stride_tricks.sliding_window_view(np.pad(x,384,mode="reflect"),1024)[::256]
    return np.sqrt(abs(np.fft.rfft(frames*np.hanning(1025)[:-1]))**2+1e-6).astype("f")[None]

def embedding(x):
    return model("ref_encoder").run(None, {"spec":x})[0].reshape(1,256,1)

def convert(samples,target):
    x=spectrum(samples)
    data = {"spec":x.transpose(0,2,1),"src_se":embedding(x),"tgt_se":target,
            "noise":np.random.default_rng(42).normal(0,.22,(1,192,x.shape[1])).astype("f")}
    y = model("converter").run(None,data)[0].ravel()
    return y/max(.003,abs(y).max())

def profile(samples,name):
    if name not in ("roman","vera"):
        return samples
    target=np.fromfile(Path("timbres")/(name+".bin"),dtype="<f4").reshape(1,256,1)
    return convert(samples,target)
