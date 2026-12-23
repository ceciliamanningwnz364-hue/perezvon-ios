"""Add the metadata required by Sherpa to the original SOVA Piper graph."""
import onnx
from pathlib import Path
import hashlib
def prepare(source,dest):
    if hashlib.sha256(Path(source).read_bytes()).hexdigest()!="e8b6fda373e043e0e45d806c92eb782aec3b92e7c04633f44eecde6cd9538b7e":
        raise ValueError("Unexpected SOVA model")
    m=onnx.load(source)
    onnx.helper.set_model_props(m,dict(model_type="vits",comment="piper",language="Russian",voice="ru",has_espeak="1",n_speakers="1",sample_rate="22050"))
    onnx.save(m,dest)
